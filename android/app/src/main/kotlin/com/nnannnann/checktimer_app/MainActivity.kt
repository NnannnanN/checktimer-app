package com.nnannnann.checktimer_app

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private lateinit var prefs: ChimePreferences
    private lateinit var previewAudioPlayer: ChimeAudioPlayer
    private var eventSink: EventChannel.EventSink? = null
    private var pendingPermissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        prefs = ChimePreferences(this)
        previewAudioPlayer = ChimeAudioPlayer(this)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            METHOD_CHANNEL,
        ).setMethodCallHandler(::handleMethodCall)

        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            EVENT_CHANNEL,
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                eventSink = events
                ChimeStateHub.setListener { state ->
                    eventSink?.success(state)
                }
                events?.success(ChimeStateHub.buildStateMap(this@MainActivity))
            }

            override fun onCancel(arguments: Any?) {
                ChimeStateHub.setListener(null)
                eventSink = null
            }
        })
    }

    override fun onDestroy() {
        ChimeStateHub.setListener(null)
        if (::previewAudioPlayer.isInitialized) {
            previewAudioPlayer.release()
        }
        super.onDestroy()
    }

    private fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getState" -> {
                result.success(ChimeStateHub.buildStateMap(this))
            }

            "start" -> {
                val settingsMap = call.arguments as? Map<*, *>
                val config = ChimeConfig.fromMap(settingsMap, fallback = prefs.loadConfig())
                prefs.saveConfig(config)
                prefs.isRunning = true
                val nextFireMs = ChimeScheduleCalculator.nextFireTimeMillis(
                    nowEpochMs = System.currentTimeMillis(),
                    intervalMinutes = config.intervalMinutes,
                )
                prefs.nextFireEpochMs = nextFireMs
                val intent = Intent(this, ChimeForegroundService::class.java).apply {
                    action = ChimeForegroundService.ACTION_START
                }
                ContextCompat.startForegroundService(this, intent)
                result.success(ChimeStateHub.buildStateMap(this))
            }

            "stop" -> {
                prefs.isRunning = false
                prefs.nextFireEpochMs = null
                previewAudioPlayer.stopAndReleaseFocus()
                val intent = Intent(this, ChimeForegroundService::class.java).apply {
                    action = ChimeForegroundService.ACTION_STOP
                }
                try {
                    startService(intent)
                } catch (_: Throwable) {
                }
                ChimeStateHub.emitCurrentState(this)
                result.success(ChimeStateHub.buildStateMap(this))
            }

            "updateSettings" -> {
                val settingsMap = call.arguments as? Map<*, *>
                val config = ChimeConfig.fromMap(settingsMap, fallback = prefs.loadConfig())
                prefs.saveConfig(config)
                if (prefs.isRunning) {
                    val nextFireMs = ChimeScheduleCalculator.nextFireTimeMillis(
                        nowEpochMs = System.currentTimeMillis(),
                        intervalMinutes = config.intervalMinutes,
                    )
                    prefs.nextFireEpochMs = nextFireMs
                    val intent = Intent(this, ChimeForegroundService::class.java).apply {
                        action = ChimeForegroundService.ACTION_UPDATE
                    }
                    ContextCompat.startForegroundService(this, intent)
                }
                ChimeStateHub.emitCurrentState(this)
                result.success(ChimeStateHub.buildStateMap(this))
            }

            "playTestChime" -> {
                val settingsMap = call.arguments as? Map<*, *>
                val config = ChimeConfig.fromMap(settingsMap, fallback = prefs.loadConfig())
                previewAudioPlayer.play(
                    config = config,
                    targetEpochMs = System.currentTimeMillis(),
                )
                result.success(true)
            }

            "requestNotificationPermission" -> {
                handleRequestNotificationPermission(result)
            }

            "openExactAlarmSettings" -> {
                result.success(openExactAlarmSettings())
            }

            else -> result.notImplemented()
        }
    }

    private fun handleRequestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(true)
            return
        }
        val granted = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.POST_NOTIFICATIONS,
        ) == PackageManager.PERMISSION_GRANTED
        if (granted) {
            result.success(true)
            return
        }
        pendingPermissionResult?.success(false)
        pendingPermissionResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            REQUEST_NOTIFICATIONS_CODE,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_NOTIFICATIONS_CODE) {
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingPermissionResult?.success(granted)
            pendingPermissionResult = null
            ChimeStateHub.emitCurrentState(this)
        }
    }

    private fun openExactAlarmSettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            return true
        }
        return try {
            val intent = Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM).apply {
                data = Uri.parse("package:$packageName")
            }
            startActivity(intent)
            true
        } catch (_: Throwable) {
            try {
                val fallback = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                    data = Uri.parse("package:$packageName")
                }
                startActivity(fallback)
                true
            } catch (_: Throwable) {
                false
            }
        }
    }

    companion object {
        private const val METHOD_CHANNEL = "com.nnannnann.checktimer/methods"
        private const val EVENT_CHANNEL = "com.nnannnann.checktimer/events"
        private const val REQUEST_NOTIFICATIONS_CODE = 3001
    }
}
