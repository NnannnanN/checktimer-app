package com.nnannnann.checktimer_app

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat

class ChimeForegroundService : Service() {
    private val mainHandler = Handler(Looper.getMainLooper())
    private lateinit var prefs: ChimePreferences
    private lateinit var alarmManager: AlarmManager
    private lateinit var notificationManager: NotificationManager
    private lateinit var audioPlayer: ChimeAudioPlayer

    private var scheduledTargetEpochMs: Long? = null
    private var timeReceiverRegistered: Boolean = false
    private val handlerFireRunnable = Runnable {
        val target = scheduledTargetEpochMs ?: return@Runnable
        handleScheduledFire(target)
    }

    private val timeChangeReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (!prefs.isRunning) return
            val action = intent?.action ?: return
            if (action == Intent.ACTION_TIME_CHANGED || action == Intent.ACTION_TIMEZONE_CHANGED) {
                Log.i(TAG, "System time changed ($action); rescheduling next chime.")
                scheduleNextSlot(baseEpochMs = System.currentTimeMillis())
                updateForegroundNotification()
                ChimeStateHub.emitCurrentState(this@ChimeForegroundService)
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        prefs = ChimePreferences(this)
        alarmManager = getSystemService(Context.ALARM_SERVICE) as AlarmManager
        notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        audioPlayer = ChimeAudioPlayer(this)
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val action = intent?.action ?: if (prefs.isRunning) ACTION_START else ACTION_STOP

        when (action) {
            ACTION_START -> {
                ensureForeground()
                registerTimeReceiverIfNeeded()
                prefs.isRunning = true
                scheduleNextSlot(baseEpochMs = System.currentTimeMillis())
                updateForegroundNotification()
                ChimeStateHub.emitCurrentState(this)
            }

            ACTION_UPDATE -> {
                if (prefs.isRunning) {
                    ensureForeground()
                    registerTimeReceiverIfNeeded()
                    scheduleNextSlot(baseEpochMs = System.currentTimeMillis())
                    updateForegroundNotification()
                    ChimeStateHub.emitCurrentState(this)
                } else {
                    stopSelfSafely()
                }
            }

            ACTION_ALARM_FIRED -> {
                if (!prefs.isRunning) {
                    stopSelfSafely()
                    return START_NOT_STICKY
                }
                ensureForeground()
                registerTimeReceiverIfNeeded()
                val targetFromIntent = if (intent?.hasExtra(EXTRA_SCHEDULED_TARGET_MS) == true) {
                    intent.getLongExtra(EXTRA_SCHEDULED_TARGET_MS, -1L).takeIf { it > 0L }
                } else {
                    null
                }
                val target = targetFromIntent ?: scheduledTargetEpochMs ?: prefs.nextFireEpochMs
                if (target != null) {
                    handleScheduledFire(target)
                } else {
                    scheduleNextSlot(baseEpochMs = System.currentTimeMillis())
                    updateForegroundNotification()
                    ChimeStateHub.emitCurrentState(this)
                }
            }

            ACTION_STOP -> {
                stopServiceCompletely()
            }
        }

        return START_STICKY
    }

    override fun onDestroy() {
        unregisterTimeReceiverIfNeeded()
        cancelScheduledAlarms()
        audioPlayer.release()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun handleScheduledFire(targetEpochMs: Long) {
        val nowMs = System.currentTimeMillis()
        // Guard against early wake-up before the scheduled slot.
        if (nowMs < targetEpochMs - EARLY_TOLERANCE_MS) {
            Log.d(TAG, "Early wake-up (${targetEpochMs - nowMs}ms early); re-scheduling same slot.")
            scheduleExactSlot(targetEpochMs)
            updateForegroundNotification()
            ChimeStateHub.emitCurrentState(this)
            return
        }

        // Guard against stale alarm firing well after device sleep.
        if (nowMs > targetEpochMs + STALE_TOLERANCE_MS) {
            Log.i(TAG, "Stale alarm skipped (${nowMs - targetEpochMs}ms late); scheduling fresh slot.")
            scheduleNextSlot(baseEpochMs = nowMs)
            updateForegroundNotification()
            ChimeStateHub.emitCurrentState(this)
            return
        }

        // Prevent duplicate playback for the same clock slot (AlarmManager + Handler backup).
        if (prefs.lastProcessedTargetMs == targetEpochMs) {
            Log.d(TAG, "Duplicate trigger ignored for slot=$targetEpochMs")
            return
        }
        prefs.lastProcessedTargetMs = targetEpochMs

        val config = prefs.loadConfig()
        val inQuietHours = ChimeScheduleCalculator.isInQuietHours(
            targetEpochMs = targetEpochMs,
            enabled = config.quietHoursEnabled,
            startMinute = config.quietStartMinute,
            endMinute = config.quietEndMinute,
        )

        // Schedule the next slot immediately so announcements never drift.
        val nextBaseMs = maxOf(nowMs, targetEpochMs) + 1_000L
        scheduleNextSlot(baseEpochMs = nextBaseMs)

        if (!inQuietHours) {
            prefs.lastFiredEpochMs = targetEpochMs
            audioPlayer.play(config = config, targetEpochMs = targetEpochMs)
        } else {
            Log.d(TAG, "Slot $targetEpochMs skipped due to quiet hours.")
        }

        updateForegroundNotification()
        ChimeStateHub.emitCurrentState(this)
    }

    private fun scheduleNextSlot(baseEpochMs: Long) {
        val config = prefs.loadConfig()
        val nextTargetMs = ChimeScheduleCalculator.nextFireTimeMillis(
            nowEpochMs = baseEpochMs,
            intervalMinutes = config.intervalMinutes,
        )
        scheduleExactSlot(nextTargetMs)
    }

    private fun scheduleExactSlot(targetEpochMs: Long) {
        cancelScheduledAlarms()
        scheduledTargetEpochMs = targetEpochMs
        prefs.nextFireEpochMs = targetEpochMs

        val pendingIntent = buildAlarmPendingIntent(targetEpochMs)
        val canExact = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            alarmManager.canScheduleExactAlarms()
        } else {
            true
        }

        try {
            if (canExact) {
                alarmManager.setExactAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    targetEpochMs,
                    pendingIntent,
                )
            } else {
                alarmManager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    targetEpochMs,
                    pendingIntent,
                )
            }
        } catch (se: SecurityException) {
            Log.w(TAG, "Exact alarm permission revoked; falling back to inexact alarm.", se)
            alarmManager.setAndAllowWhileIdle(
                AlarmManager.RTC_WAKEUP,
                targetEpochMs,
                pendingIntent,
            )
        }

        val delayMs = (targetEpochMs - System.currentTimeMillis()).coerceAtLeast(0L)
        mainHandler.postDelayed(handlerFireRunnable, delayMs)
    }

    private fun cancelScheduledAlarms() {
        mainHandler.removeCallbacks(handlerFireRunnable)
        val pendingIntent = buildAlarmPendingIntent(scheduledTargetEpochMs ?: 0L)
        alarmManager.cancel(pendingIntent)
        pendingIntent.cancel()
        scheduledTargetEpochMs = null
    }

    private fun buildAlarmPendingIntent(targetEpochMs: Long): PendingIntent {
        val intent = Intent(this, ChimeAlarmReceiver::class.java).apply {
            action = ACTION_ALARM_FIRED
            putExtra(EXTRA_SCHEDULED_TARGET_MS, targetEpochMs)
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        return PendingIntent.getBroadcast(this, ALARM_REQUEST_CODE, intent, flags)
    }

    private fun stopServiceCompletely() {
        prefs.isRunning = false
        prefs.nextFireEpochMs = null
        cancelScheduledAlarms()
        unregisterTimeReceiverIfNeeded()
        audioPlayer.stopAndReleaseFocus()
        ChimeStateHub.emitCurrentState(this)
        stopSelfSafely()
    }

    private fun stopSelfSafely() {
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun ensureForeground() {
        val notification = buildNotification()
        val fgsType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
        } else {
            0
        }
        ServiceCompat.startForeground(this, NOTIFICATION_ID, notification, fgsType)
    }

    private fun updateForegroundNotification() {
        notificationManager.notify(NOTIFICATION_ID, buildNotification())
    }

    private fun buildNotification(): Notification {
        val config = prefs.loadConfig()
        val nextMs = prefs.nextFireEpochMs
        val nextLabel = if (nextMs != null) {
            "次の時報: ${ChimeScheduleCalculator.formatClockTime(nextMs)}"
        } else {
            "スケジュールを計算中..."
        }

        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val launchPendingIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val stopIntent = Intent(this, ChimeForegroundService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPendingIntent = PendingIntent.getService(
            this,
            STOP_REQUEST_CODE,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentTitle("時報がオンです（${config.intervalMinutes}分おき）")
            .setContentText(nextLabel)
            .setOngoing(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setContentIntent(launchPendingIntent)
            .addAction(0, "停止", stopPendingIntent)
            .build()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "時報バックグラウンド通知",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "時報がオンの間、次の鳴動時刻と停止ボタンを表示します。"
                setSound(null, null)
                enableVibration(false)
                setShowBadge(false)
            }
            notificationManager.createNotificationChannel(channel)
        }
    }

    private fun registerTimeReceiverIfNeeded() {
        if (timeReceiverRegistered) return
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_TIME_CHANGED)
            addAction(Intent.ACTION_TIMEZONE_CHANGED)
        }
        ContextCompat.registerReceiver(
            this,
            timeChangeReceiver,
            filter,
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
        timeReceiverRegistered = true
    }

    private fun unregisterTimeReceiverIfNeeded() {
        if (!timeReceiverRegistered) return
        try {
            unregisterReceiver(timeChangeReceiver)
        } catch (_: Throwable) {
        }
        timeReceiverRegistered = false
    }

    companion object {
        private const val TAG = "ChimeForegroundService"
        private const val CHANNEL_ID = "checktimer_service"
        private const val NOTIFICATION_ID = 1001
        private const val ALARM_REQUEST_CODE = 2001
        private const val STOP_REQUEST_CODE = 2002

        private const val EARLY_TOLERANCE_MS = 1_500L
        private const val STALE_TOLERANCE_MS = 60_000L

        const val ACTION_START = "com.nnannnann.checktimer.ACTION_START"
        const val ACTION_UPDATE = "com.nnannnann.checktimer.ACTION_UPDATE"
        const val ACTION_STOP = "com.nnannnann.checktimer.ACTION_STOP"
        const val ACTION_ALARM_FIRED = "com.nnannnann.checktimer.ACTION_ALARM_FIRED"
        const val EXTRA_SCHEDULED_TARGET_MS = "extra_scheduled_target_ms"
    }
}
