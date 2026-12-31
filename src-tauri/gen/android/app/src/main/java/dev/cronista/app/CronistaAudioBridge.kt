package dev.cronista.app

import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.util.Log
import android.webkit.JavascriptInterface
import android.webkit.WebView
import androidx.core.content.ContextCompat
import org.json.JSONArray
import org.json.JSONObject
import java.lang.ref.WeakReference
import java.util.Locale

/**
 * Bidirectional JS <-> Kotlin bridge attached to Tauri's Android WebView as `window.CronistaAndroidAudio`.
 * - Drives native Android `TextToSpeech` (with word-level karaoke via `onRangeStart`) because Android WebView
 *   does not implement `window.speechSynthesis`.
 * - Drives `CronistaMediaService` (MediaSessionCompat + lockscreen controls + WakeLock) safely on Android 12-16.
 * - Syncs Android status/navigation bar colors with Cronista's active editorial theme.
 */
class CronistaAudioBridge(
    private val context: Context,
    private val onThemeChange: (bgHex: String, isDark: Boolean) -> Unit
) {

    companion object {
        private const val TAG = "CronistaAudioBridge"
        private val mainHandler = Handler(Looper.getMainLooper())
        @Volatile
        private var webViewRef: WeakReference<WebView>? = null
        @Volatile
        var volumeKeyPagingEnabled: Boolean = false

        fun attachWebView(webView: WebView) {
            webViewRef = WeakReference(webView)
        }

        fun dispatchActionToWeb(action: String) {
            val payload = JSONObject().put("action", action).toString()
            evalJs("window.dispatchEvent(new CustomEvent('cronista-media-action', { detail: $payload }));")
        }

        fun dispatchVolumePage(direction: String) {
            val payload = JSONObject().put("direction", direction).toString()
            evalJs("window.dispatchEvent(new CustomEvent('cronista-volume-page', { detail: $payload }));")
        }

        fun dispatchTtsEvent(type: String, id: String, start: Int = -1, end: Int = -1, message: String = "") {
            val payload = JSONObject()
                .put("type", type)
                .put("id", id)
                .put("start", start)
                .put("end", end)
                .put("message", message)
                .toString()
            evalJs("window.dispatchEvent(new CustomEvent('cronista-tts-event', { detail: $payload }));")
        }

        private fun evalJs(script: String) {
            mainHandler.post {
                try {
                    webViewRef?.get()?.evaluateJavascript(script, null)
                } catch (t: Throwable) {
                    Log.w(TAG, "evaluateJavascript failed", t)
                }
            }
        }
    }

    @Volatile
    private var tts: TextToSpeech? = null
    @Volatile
    private var ttsReady: Boolean = false
    private val ttsLock = Any()

    init {
        initNativeTts()
    }

    private fun initNativeTts() {
        mainHandler.post {
            synchronized(ttsLock) {
                if (tts != null) return@post
                try {
                    tts = TextToSpeech(context.applicationContext) { status ->
                        if (status == TextToSpeech.SUCCESS) {
                            ttsReady = true
                            attachTtsListener()
                            dispatchTtsEvent("ready", "init")
                        } else {
                            ttsReady = false
                            Log.w(TAG, "Android TextToSpeech init failed with status=$status")
                        }
                    }
                } catch (t: Throwable) {
                    ttsReady = false
                    Log.e(TAG, "Exception initializing Android TextToSpeech", t)
                }
            }
        }
    }

    private fun attachTtsListener() {
        tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(utteranceId: String?) {
                if (utteranceId != null) {
                    dispatchTtsEvent("start", utteranceId)
                }
            }

            override fun onDone(utteranceId: String?) {
                if (utteranceId != null) {
                    dispatchTtsEvent("done", utteranceId)
                }
            }

            @Deprecated("Deprecated in Android API 21")
            override fun onError(utteranceId: String?) {
                if (utteranceId != null) {
                    dispatchTtsEvent("error", utteranceId, message = "Error en el motor de voz de Android.")
                }
            }

            override fun onError(utteranceId: String?, errorCode: Int) {
                if (utteranceId != null) {
                    dispatchTtsEvent("error", utteranceId, message = "Error TTS Android (código $errorCode).")
                }
            }

            override fun onRangeStart(utteranceId: String?, start: Int, end: Int, frame: Int) {
                if (utteranceId != null && end > start) {
                    dispatchTtsEvent("boundary", utteranceId, start = start, end = end)
                }
            }
        })
    }

    fun shutdown() {
        synchronized(ttsLock) {
            try {
                tts?.stop()
                tts?.shutdown()
            } catch (_: Throwable) {
            }
            tts = null
            ttsReady = false
        }
    }

    @JavascriptInterface
    fun isAvailable(): Boolean = true

    @JavascriptInterface
    fun hasNativeTts(): Boolean = true

    @JavascriptInterface
    fun getNativeTtsVoices(): String {
        val result = JSONArray()
        val engine = tts
        if (engine == null || !ttsReady) {
            return result.toString()
        }
        try {
            val voices = engine.voices ?: return result.toString()
            voices
                .filter { v ->
                    val lang = v.locale?.language?.lowercase(Locale.ROOT) ?: ""
                    (lang == "es" || lang == "en") && !v.isNetworkConnectionRequired
                }
                .sortedWith(compareBy({ it.locale.toLanguageTag() }, { it.name }))
                .forEach { v ->
                    val obj = JSONObject()
                        .put("name", v.name)
                        .put("lang", v.locale.toLanguageTag())
                    result.put(obj)
                }
        } catch (t: Throwable) {
            Log.w(TAG, "getNativeTtsVoices failed", t)
        }
        return result.toString()
    }

    @JavascriptInterface
    fun speakNativeTts(
        text: String,
        language: String,
        voiceName: String,
        rate: Float,
        utteranceId: String
    ): Boolean {
        val engine = tts
        if (engine == null || !ttsReady) {
            initNativeTts()
            dispatchTtsEvent(
                "error",
                utteranceId,
                message = "El motor de voz del sistema Android se está iniciando. Intenta de nuevo en un segundo."
            )
            return false
        }

        return try {
            val targetLocale = if (language.lowercase(Locale.ROOT).startsWith("en")) {
                Locale.US
            } else {
                Locale("es", "ES")
            }

            if (voiceName.isNotBlank()) {
                val chosen = engine.voices?.firstOrNull { it.name == voiceName }
                if (chosen != null) {
                    engine.voice = chosen
                } else {
                    engine.language = targetLocale
                }
            } else {
                engine.language = targetLocale
            }

            engine.setSpeechRate(rate.coerceIn(0.5f, 2.5f))
            val params = Bundle().apply {
                putString(TextToSpeech.Engine.KEY_PARAM_UTTERANCE_ID, utteranceId)
            }
            val rc = engine.speak(text, TextToSpeech.QUEUE_FLUSH, params, utteranceId)
            if (rc != TextToSpeech.SUCCESS) {
                dispatchTtsEvent(
                    "error",
                    utteranceId,
                    message = "No se pudo iniciar la Voz del Sistema Android. Verifica que tengas síntesis de voz instalada en Ajustes."
                )
                false
            } else {
                true
            }
        } catch (t: Throwable) {
            Log.e(TAG, "speakNativeTts failed", t)
            dispatchTtsEvent("error", utteranceId, message = "Error TTS Android: ${t.message ?: "desconocido"}")
            false
        }
    }

    @JavascriptInterface
    fun stopNativeTts() {
        try {
            tts?.stop()
        } catch (_: Throwable) {
        }
    }

    @JavascriptInterface
    fun setSystemBarsTheme(bgHex: String, isDark: Boolean) {
        mainHandler.post {
            try {
                onThemeChange(bgHex, isDark)
            } catch (t: Throwable) {
                Log.w(TAG, "setSystemBarsTheme failed", t)
            }
        }
    }

    @JavascriptInterface
    fun setVolumeKeyPaging(enabled: Boolean) {
        volumeKeyPagingEnabled = enabled
    }

    @JavascriptInterface
    fun updateSession(
        title: String,
        chapter: String,
        author: String,
        isPlaying: Boolean,
        speed: Float,
        positionMs: Long,
        durationMs: Long
    ) {
        // Never start a foreground service while idle on app launch (prevents Android 12-16 FGS crashes)
        if (!isPlaying && !CronistaMediaService.isRunning) {
            return
        }
        try {
            val intent = Intent(context, CronistaMediaService::class.java).apply {
                action = CronistaMediaService.ACTION_UPDATE
                putExtra(CronistaMediaService.EXTRA_TITLE, title)
                putExtra(CronistaMediaService.EXTRA_CHAPTER, chapter)
                putExtra(CronistaMediaService.EXTRA_AUTHOR, author)
                putExtra(CronistaMediaService.EXTRA_IS_PLAYING, isPlaying)
                putExtra(CronistaMediaService.EXTRA_SPEED, speed)
                putExtra(CronistaMediaService.EXTRA_POSITION_MS, positionMs)
                putExtra(CronistaMediaService.EXTRA_DURATION_MS, durationMs)
            }
            if (isPlaying) {
                ContextCompat.startForegroundService(context, intent)
            } else if (CronistaMediaService.isRunning) {
                context.startService(intent)
            }
        } catch (t: Throwable) {
            Log.w(TAG, "updateSession ignored due to OS restriction: ${t.message}")
        }
    }

    @JavascriptInterface
    fun stopSession() {
        if (!CronistaMediaService.isRunning) return
        try {
            context.stopService(Intent(context, CronistaMediaService::class.java))
        } catch (t: Throwable) {
            Log.w(TAG, "stopSession failed", t)
        }
    }
}
