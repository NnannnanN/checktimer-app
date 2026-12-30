package com.nnannnann.checktimer_app

import android.content.Context
import android.content.SharedPreferences

enum class SoundMode(val wireValue: String) {
    CHIME_ONLY("chimeOnly"),
    SPEECH_ONLY("speechOnly"),
    CHIME_AND_SPEECH("chimeAndSpeech");

    companion object {
        fun fromWire(value: String?): SoundMode {
            return entries.firstOrNull { it.wireValue == value } ?: CHIME_AND_SPEECH
        }
    }
}

enum class ChimePreset(val wireValue: String) {
    TIME_SIGNAL("timeSignal"),
    SOFT_BELL("softBell"),
    TWO_TONE("twoTone");

    companion object {
        fun fromWire(value: String?): ChimePreset {
            return entries.firstOrNull { it.wireValue == value } ?: TIME_SIGNAL
        }
    }
}

data class ChimeConfig(
    val intervalMinutes: Int = 15,
    val soundMode: SoundMode = SoundMode.CHIME_AND_SPEECH,
    val chimePreset: ChimePreset = ChimePreset.TIME_SIGNAL,
    val volume: Double = 0.85,
    val duckAudio: Boolean = true,
    val quietHoursEnabled: Boolean = false,
    val quietStartMinute: Int = 23 * 60,
    val quietEndMinute: Int = 7 * 60,
) {
    fun normalized(): ChimeConfig {
        return copy(
            intervalMinutes = intervalMinutes.coerceIn(1, 180),
            volume = volume.coerceIn(0.1, 1.0),
            quietStartMinute = quietStartMinute.coerceIn(0, 1439),
            quietEndMinute = quietEndMinute.coerceIn(0, 1439),
        )
    }

    fun toMap(): Map<String, Any> {
        return mapOf(
            "intervalMinutes" to intervalMinutes,
            "soundMode" to soundMode.wireValue,
            "chimePreset" to chimePreset.wireValue,
            "volume" to volume,
            "duckAudio" to duckAudio,
            "quietHoursEnabled" to quietHoursEnabled,
            "quietStartMinute" to quietStartMinute,
            "quietEndMinute" to quietEndMinute,
        )
    }

    companion object {
        fun fromMap(map: Map<*, *>?, fallback: ChimeConfig = ChimeConfig()): ChimeConfig {
            if (map == null) return fallback.normalized()
            val interval = (map["intervalMinutes"] as? Number)?.toInt() ?: fallback.intervalMinutes
            val soundMode = SoundMode.fromWire(map["soundMode"] as? String ?: fallback.soundMode.wireValue)
            val chimePreset = ChimePreset.fromWire(map["chimePreset"] as? String ?: fallback.chimePreset.wireValue)
            val volume = (map["volume"] as? Number)?.toDouble() ?: fallback.volume
            val duckAudio = map["duckAudio"] as? Boolean ?: fallback.duckAudio
            val quietEnabled = map["quietHoursEnabled"] as? Boolean ?: fallback.quietHoursEnabled
            val quietStart = (map["quietStartMinute"] as? Number)?.toInt() ?: fallback.quietStartMinute
            val quietEnd = (map["quietEndMinute"] as? Number)?.toInt() ?: fallback.quietEndMinute

            return ChimeConfig(
                intervalMinutes = interval,
                soundMode = soundMode,
                chimePreset = chimePreset,
                volume = volume,
                duckAudio = duckAudio,
                quietHoursEnabled = quietEnabled,
                quietStartMinute = quietStart,
                quietEndMinute = quietEnd,
            ).normalized()
        }
    }
}

class ChimePreferences(context: Context) {
    private val prefs: SharedPreferences =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun loadConfig(): ChimeConfig {
        return ChimeConfig(
            intervalMinutes = prefs.getInt(KEY_INTERVAL_MINUTES, 15),
            soundMode = SoundMode.fromWire(prefs.getString(KEY_SOUND_MODE, SoundMode.CHIME_AND_SPEECH.wireValue)),
            chimePreset = ChimePreset.fromWire(prefs.getString(KEY_CHIME_PRESET, ChimePreset.TIME_SIGNAL.wireValue)),
            volume = prefs.getFloat(KEY_VOLUME, 0.85f).toDouble(),
            duckAudio = prefs.getBoolean(KEY_DUCK_AUDIO, true),
            quietHoursEnabled = prefs.getBoolean(KEY_QUIET_ENABLED, false),
            quietStartMinute = prefs.getInt(KEY_QUIET_START, 23 * 60),
            quietEndMinute = prefs.getInt(KEY_QUIET_END, 7 * 60),
        ).normalized()
    }

    fun saveConfig(config: ChimeConfig) {
        val safe = config.normalized()
        prefs.edit()
            .putInt(KEY_INTERVAL_MINUTES, safe.intervalMinutes)
            .putString(KEY_SOUND_MODE, safe.soundMode.wireValue)
            .putString(KEY_CHIME_PRESET, safe.chimePreset.wireValue)
            .putFloat(KEY_VOLUME, safe.volume.toFloat())
            .putBoolean(KEY_DUCK_AUDIO, safe.duckAudio)
            .putBoolean(KEY_QUIET_ENABLED, safe.quietHoursEnabled)
            .putInt(KEY_QUIET_START, safe.quietStartMinute)
            .putInt(KEY_QUIET_END, safe.quietEndMinute)
            .apply()
    }

    var isRunning: Boolean
        get() = prefs.getBoolean(KEY_IS_RUNNING, false)
        set(value) {
            prefs.edit().putBoolean(KEY_IS_RUNNING, value).apply()
        }

    var nextFireEpochMs: Long?
        get() = if (prefs.contains(KEY_NEXT_FIRE_MS)) prefs.getLong(KEY_NEXT_FIRE_MS, 0L) else null
        set(value) {
            prefs.edit().apply {
                if (value == null) remove(KEY_NEXT_FIRE_MS) else putLong(KEY_NEXT_FIRE_MS, value)
            }.apply()
        }

    var lastFiredEpochMs: Long?
        get() = if (prefs.contains(KEY_LAST_FIRED_MS)) prefs.getLong(KEY_LAST_FIRED_MS, 0L) else null
        set(value) {
            prefs.edit().apply {
                if (value == null) remove(KEY_LAST_FIRED_MS) else putLong(KEY_LAST_FIRED_MS, value)
            }.apply()
        }

    var lastProcessedTargetMs: Long
        get() = prefs.getLong(KEY_LAST_PROCESSED_TARGET_MS, -1L)
        set(value) {
            prefs.edit().putLong(KEY_LAST_PROCESSED_TARGET_MS, value).apply()
        }

    companion object {
        private const val PREFS_NAME = "checktimer_prefs"
        private const val KEY_INTERVAL_MINUTES = "interval_minutes"
        private const val KEY_SOUND_MODE = "sound_mode"
        private const val KEY_CHIME_PRESET = "chime_preset"
        private const val KEY_VOLUME = "volume"
        private const val KEY_DUCK_AUDIO = "duck_audio"
        private const val KEY_QUIET_ENABLED = "quiet_enabled"
        private const val KEY_QUIET_START = "quiet_start_minute"
        private const val KEY_QUIET_END = "quiet_end_minute"
        private const val KEY_IS_RUNNING = "is_running"
        private const val KEY_NEXT_FIRE_MS = "next_fire_epoch_ms"
        private const val KEY_LAST_FIRED_MS = "last_fired_epoch_ms"
        private const val KEY_LAST_PROCESSED_TARGET_MS = "last_processed_target_ms"
    }
}
