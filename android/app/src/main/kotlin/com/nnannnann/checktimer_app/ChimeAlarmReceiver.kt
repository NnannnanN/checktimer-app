package com.nnannnann.checktimer_app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import androidx.core.content.ContextCompat

class ChimeAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != ChimeForegroundService.ACTION_ALARM_FIRED) return
        val prefs = ChimePreferences(context)
        if (!prefs.isRunning) return

        val serviceIntent = Intent(context, ChimeForegroundService::class.java).apply {
            action = ChimeForegroundService.ACTION_ALARM_FIRED
            if (intent.hasExtra(ChimeForegroundService.EXTRA_SCHEDULED_TARGET_MS)) {
                putExtra(
                    ChimeForegroundService.EXTRA_SCHEDULED_TARGET_MS,
                    intent.getLongExtra(ChimeForegroundService.EXTRA_SCHEDULED_TARGET_MS, -1L),
                )
            }
        }

        try {
            ContextCompat.startForegroundService(context, serviceIntent)
        } catch (t: Throwable) {
            Log.w(TAG, "Unable to start ChimeForegroundService from alarm receiver.", t)
        }
    }

    companion object {
        private const val TAG = "ChimeAlarmReceiver"
    }
}
