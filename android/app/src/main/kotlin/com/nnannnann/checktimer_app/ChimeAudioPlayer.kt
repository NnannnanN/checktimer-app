package com.nnannnann.checktimer_app

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.Log
import java.util.Locale
import java.util.UUID

class ChimeAudioPlayer(context: Context) {
    private val appContext = context.applicationContext
    private val audioManager = appContext.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val powerManager = appContext.getSystemService(Context.POWER_SERVICE) as PowerManager
    private val mainHandler = Handler(Looper.getMainLooper())

    private val audioAttributes: AudioAttributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
        .build()

    private val focusChangeListener = AudioManager.OnAudioFocusChangeListener { _ -> }

    private var focusRequest: AudioFocusRequest? = null
    private var hasAudioFocus: Boolean = false
    private var mediaPlayer: MediaPlayer? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var tts: TextToSpeech? = null
    private var ttsReady: Boolean = false
    private var ttsInitializing: Boolean = false
    private var activeSessionId: Int = 0
    private var safetyTimeoutRunnable: Runnable? = null
    private var pendingTtsCallback: ((Boolean) -> Unit)? = null
    private var pendingTtsSessionId: Int = -1
    private var currentUtteranceId: String? = null
    private var activeCompletion: (() -> Unit)? = null
    private var released: Boolean = false

    fun play(
        config: ChimeConfig,
        targetEpochMs: Long,
        onComplete: (() -> Unit)? = null,
    ) {
        mainHandler.post {
            if (released) {
                onComplete?.invoke()
                return@post
            }
            cancelCurrentPlayback(abandonFocus = true)
            val sessionId = ++activeSessionId
            activeCompletion = onComplete
            acquireWakeLock()

            val timeoutRunnable = Runnable {
                if (sessionId == activeSessionId) {
                    Log.w(TAG, "Playback safety timeout reached; releasing audio focus.")
                    finishPlayback(sessionId, duckAudio = config.duckAudio, delayAbandonMs = 0L)
                }
            }
            safetyTimeoutRunnable = timeoutRunnable
            mainHandler.postDelayed(timeoutRunnable, SAFETY_TIMEOUT_MS)

            val safeConfig = config.normalized()
            val startDelayMs = if (safeConfig.duckAudio) {
                requestDuckingFocus()
                DUCK_LEAD_IN_MS
            } else {
                0L
            }

            val announcement = ChimeScheduleCalculator.formatAnnouncementJa(targetEpochMs)
            mainHandler.postDelayed({
                if (sessionId != activeSessionId) return@postDelayed
                when (safeConfig.soundMode) {
                    SoundMode.CHIME_ONLY -> {
                        playChimeSound(sessionId, safeConfig) {
                            finishPlayback(sessionId, safeConfig.duckAudio)
                        }
                    }

                    SoundMode.SPEECH_ONLY -> {
                        speakAnnouncement(sessionId, safeConfig, announcement) {
                            finishPlayback(sessionId, safeConfig.duckAudio)
                        }
                    }

                    SoundMode.CHIME_AND_SPEECH -> {
                        playChimeSound(sessionId, safeConfig) {
                            if (sessionId != activeSessionId) return@playChimeSound
                            mainHandler.postDelayed({
                                if (sessionId != activeSessionId) return@postDelayed
                                speakAnnouncement(sessionId, safeConfig, announcement) {
                                    finishPlayback(sessionId, safeConfig.duckAudio)
                                }
                            }, BETWEEN_CHIME_AND_SPEECH_MS)
                        }
                    }
                }
            }, startDelayMs)
        }
    }

    fun stopAndReleaseFocus() {
        mainHandler.post {
            cancelCurrentPlayback(abandonFocus = true)
        }
    }

    fun release() {
        mainHandler.post {
            released = true
            cancelCurrentPlayback(abandonFocus = true)
            try {
                tts?.stop()
                tts?.shutdown()
            } catch (t: Throwable) {
                Log.w(TAG, "Error shutting down TTS", t)
            }
            tts = null
            ttsReady = false
            ttsInitializing = false
        }
    }

    private fun playChimeSound(
        sessionId: Int,
        config: ChimeConfig,
        onDone: () -> Unit,
    ) {
        val rawResId = when (config.chimePreset) {
            ChimePreset.TIME_SIGNAL -> R.raw.chime_time_signal
            ChimePreset.SOFT_BELL -> R.raw.chime_soft_bell
            ChimePreset.TWO_TONE -> R.raw.chime_two_tone
        }

        val afd = appContext.resources.openRawResourceFd(rawResId)
        if (afd == null) {
            Log.w(TAG, "Raw resource not found for preset ${config.chimePreset}")
            onDone()
            return
        }

        try {
            val player = MediaPlayer()
            mediaPlayer = player
            player.setAudioAttributes(audioAttributes)
            player.setDataSource(afd.fileDescriptor, afd.startOffset, afd.length)
            afd.close()
            val volume = config.volume.toFloat().coerceIn(0.1f, 1.0f)
            player.setVolume(volume, volume)
            player.setOnCompletionListener {
                if (sessionId == activeSessionId) {
                    releaseMediaPlayer()
                    onDone()
                }
            }
            player.setOnErrorListener { _, what, extra ->
                Log.w(TAG, "MediaPlayer error what=$what extra=$extra")
                if (sessionId == activeSessionId) {
                    releaseMediaPlayer()
                    onDone()
                }
                true
            }
            player.prepare()
            player.start()
        } catch (t: Throwable) {
            Log.w(TAG, "Failed to play chime sound", t)
            try {
                afd.close()
            } catch (_: Throwable) {
            }
            releaseMediaPlayer()
            onDone()
        }
    }

    private fun speakAnnouncement(
        sessionId: Int,
        config: ChimeConfig,
        text: String,
        onDone: () -> Unit,
    ) {
        ensureTtsInitialized(sessionId) { ready ->
            if (sessionId != activeSessionId) return@ensureTtsInitialized
            val engine = tts
            if (!ready || engine == null) {
                Log.w(TAG, "TTS unavailable; skipping announcement.")
                onDone()
                return@ensureTtsInitialized
            }

            try {
                val utteranceId = UUID.randomUUID().toString()
                currentUtteranceId = utteranceId
                engine.setAudioAttributes(audioAttributes)
                val localeResult = engine.setLanguage(Locale.JAPAN)
                if (localeResult == TextToSpeech.LANG_MISSING_DATA ||
                    localeResult == TextToSpeech.LANG_NOT_SUPPORTED
                ) {
                    Log.w(TAG, "Japanese TTS locale unavailable (result=$localeResult); using default.")
                }
                engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                    override fun onStart(id: String?) {}

                    override fun onDone(id: String?) {
                        mainHandler.post {
                            if (sessionId == activeSessionId && id == currentUtteranceId) {
                                currentUtteranceId = null
                                onDone()
                            }
                        }
                    }

                    @Deprecated("Deprecated in Java")
                    override fun onError(id: String?) {
                        mainHandler.post {
                            if (sessionId == activeSessionId && id == currentUtteranceId) {
                                currentUtteranceId = null
                                onDone()
                            }
                        }
                    }

                    override fun onError(id: String?, errorCode: Int) {
                        Log.w(TAG, "TTS error code=$errorCode")
                        mainHandler.post {
                            if (sessionId == activeSessionId && id == currentUtteranceId) {
                                currentUtteranceId = null
                                onDone()
                            }
                        }
                    }
                })

                val params = Bundle().apply {
                    putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, config.volume.toFloat().coerceIn(0.1f, 1.0f))
                }
                val result = engine.speak(text, TextToSpeech.QUEUE_FLUSH, params, utteranceId)
                if (result != TextToSpeech.SUCCESS) {
                    Log.w(TAG, "TTS speak returned error=$result")
                    currentUtteranceId = null
                    onDone()
                }
            } catch (t: Throwable) {
                Log.w(TAG, "Exception during TTS speak", t)
                currentUtteranceId = null
                onDone()
            }
        }
    }

    private fun ensureTtsInitialized(
        sessionId: Int,
        onReady: (Boolean) -> Unit,
    ) {
        if (ttsReady && tts != null) {
            onReady(true)
            return
        }
        pendingTtsCallback = onReady
        pendingTtsSessionId = sessionId
        if (ttsInitializing) {
            return
        }
        ttsInitializing = true
        try {
            tts = TextToSpeech(appContext) { status ->
                mainHandler.post {
                    ttsInitializing = false
                    ttsReady = status == TextToSpeech.SUCCESS
                    val callback = pendingTtsCallback
                    val callbackSessionId = pendingTtsSessionId
                    pendingTtsCallback = null
                    pendingTtsSessionId = -1
                    if (callbackSessionId == activeSessionId && callback != null) {
                        callback(ttsReady)
                    } else if (!ttsReady) {
                        Log.w(TAG, "TTS initialization failed with status=$status")
                    }
                }
            }
        } catch (t: Throwable) {
            Log.w(TAG, "Failed to construct TextToSpeech", t)
            ttsInitializing = false
            ttsReady = false
            val callback = pendingTtsCallback
            pendingTtsCallback = null
            pendingTtsSessionId = -1
            callback?.invoke(false)
        }
    }

    private fun finishPlayback(
        sessionId: Int,
        duckAudio: Boolean,
        delayAbandonMs: Long = DUCK_TAIL_MS,
    ) {
        if (sessionId != activeSessionId) return
        safetyTimeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        safetyTimeoutRunnable = null
        releaseMediaPlayer()
        currentUtteranceId = null
        pendingTtsCallback = null
        pendingTtsSessionId = -1

        val finalize = {
            if (sessionId == activeSessionId) {
                abandonDuckingFocus()
                releaseWakeLock()
                val done = activeCompletion
                activeCompletion = null
                done?.invoke()
            }
        }

        if (duckAudio && hasAudioFocus && delayAbandonMs > 0L) {
            mainHandler.postDelayed(finalize, delayAbandonMs)
        } else {
            finalize()
        }
    }

    private fun cancelCurrentPlayback(abandonFocus: Boolean) {
        activeSessionId++
        safetyTimeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        safetyTimeoutRunnable = null
        pendingTtsCallback = null
        pendingTtsSessionId = -1
        currentUtteranceId = null
        releaseMediaPlayer()
        try {
            tts?.stop()
        } catch (_: Throwable) {
        }
        if (abandonFocus) {
            abandonDuckingFocus()
        }
        releaseWakeLock()
        activeCompletion = null
    }

    private fun releaseMediaPlayer() {
        val player = mediaPlayer
        mediaPlayer = null
        if (player != null) {
            try {
                if (player.isPlaying) {
                    player.stop()
                }
            } catch (_: Throwable) {
            }
            try {
                player.release()
            } catch (_: Throwable) {
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun requestDuckingFocus() {
        if (hasAudioFocus) return
        val result = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                .setAudioAttributes(audioAttributes)
                .setWillPauseWhenDucked(false)
                .setOnAudioFocusChangeListener(focusChangeListener, mainHandler)
                .build()
            focusRequest = request
            audioManager.requestAudioFocus(request)
        } else {
            audioManager.requestAudioFocus(
                focusChangeListener,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK,
            )
        }
        hasAudioFocus = result == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
    }

    @Suppress("DEPRECATION")
    private fun abandonDuckingFocus() {
        if (!hasAudioFocus && focusRequest == null) return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                focusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
                focusRequest = null
            } else {
                audioManager.abandonAudioFocus(focusChangeListener)
            }
        } catch (t: Throwable) {
            Log.w(TAG, "Failed to abandon audio focus", t)
        } finally {
            hasAudioFocus = false
        }
    }

    private fun acquireWakeLock() {
        try {
            if (wakeLock == null) {
                wakeLock = powerManager.newWakeLock(
                    PowerManager.PARTIAL_WAKE_LOCK,
                    "CheckTimer:ChimePlayback",
                ).apply {
                    setReferenceCounted(false)
                }
            }
            wakeLock?.acquire(SAFETY_TIMEOUT_MS + 2_000L)
        } catch (t: Throwable) {
            Log.w(TAG, "Failed to acquire wake lock", t)
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) {
                wakeLock?.release()
            }
        } catch (t: Throwable) {
            Log.w(TAG, "Failed to release wake lock", t)
        }
    }

    companion object {
        private const val TAG = "ChimeAudioPlayer"
        private const val DUCK_LEAD_IN_MS = 90L
        private const val BETWEEN_CHIME_AND_SPEECH_MS = 180L
        private const val DUCK_TAIL_MS = 120L
        private const val SAFETY_TIMEOUT_MS = 12_000L
    }
}
