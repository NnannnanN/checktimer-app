package com.nnannnann.checktimer_app

import android.Manifest
import android.app.AlarmManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat

object ChimeStateHub {
    private val mainHandler = Handler(Looper.getMainLooper())
    @Volatile
    private var listener: ((Map<String, Any?>) -> Unit)? = null

    fun setListener(callback: ((Map<String, Any?>) -> Unit)?) {
        listener = callback
    }

    fun buildPermissionsMap(context: Context): Map<String, Boolean> {
        val notificationsGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }

        val exactAlarmGranted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            alarmManager?.canScheduleExactAlarms() ?: false
        } else {
            true
        }

        return mapOf(
            "notificationsGranted" to notificationsGranted,
            "exactAlarmGranted" to exactAlarmGranted,
        )
    }

    fun buildStateMap(context: Context): Map<String, Any?> {
        val prefs = ChimePreferences(context)
        val config = prefs.loadConfig()
        val isRunning = prefs.isRunning
        return mapOf(
            "isRunning" to isRunning,
            "nextFireEpochMs" to if (isRunning) prefs.nextFireEpochMs else null,
            "lastFiredEpochMs" to prefs.lastFiredEpochMs,
            "settings" to config.toMap(),
            "permissions" to buildPermissionsMap(context),
        )
    }

    fun emitCurrentState(context: Context) {
        val appContext = context.applicationContext
        val snapshot = buildStateMap(appContext)
        mainHandler.post {
            listener?.invoke(snapshot)
        }
    }
}
