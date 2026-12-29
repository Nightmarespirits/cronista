package dev.cronista.app

import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.webkit.JavascriptInterface
import android.webkit.WebView
import androidx.core.content.ContextCompat
import java.lang.ref.WeakReference

/**
 * Bidirectional JS <-> Kotlin bridge attached to Tauri's Android WebView as `window.CronistaAndroidAudio`.
 * - Frontend calls `updateSession(...)` / `stopSession()` to drive lockscreen MediaSession & WakeLock.
 * - Lockscreen / Bluetooth media buttons call `dispatchActionToWeb(...)` to trigger CustomEvent `cronista-media-action`.
 */
class CronistaAudioBridge(private val context: Context) {

    companion object {
        private val mainHandler = Handler(Looper.getMainLooper())
        @Volatile
        private var webViewRef: WeakReference<WebView>? = null

        fun attachWebView(webView: WebView) {
            webViewRef = WeakReference(webView)
        }

        fun dispatchActionToWeb(action: String) {
            val safeAction = action.replace("'", "")
            val js = """
                window.dispatchEvent(new CustomEvent('cronista-media-action', {
                    detail: { action: '$safeAction' }
                }));
            """.trimIndent()
            mainHandler.post {
                webViewRef?.get()?.evaluateJavascript(js, null)
            }
        }
    }

    @JavascriptInterface
    fun isAvailable(): Boolean = true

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
        ContextCompat.startForegroundService(context, intent)
    }

    @JavascriptInterface
    fun stopSession() {
        val intent = Intent(context, CronistaMediaService::class.java).apply {
            action = CronistaMediaService.ACTION_STOP
        }
        context.startService(intent)
    }
}
