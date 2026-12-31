package dev.cronista.app

import android.Manifest
import android.content.pm.PackageManager
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.KeyEvent
import android.view.View
import android.webkit.WebView
import androidx.activity.enableEdgeToEdge
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat

class MainActivity : TauriActivity() {
    private var audioBridge: CronistaAudioBridge? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)

        // Ensure the WebView never renders underneath the Android status bar, camera cutout, or gesture bar
        val contentRoot = findViewById<View>(android.R.id.content)
        contentRoot.setBackgroundColor(Color.parseColor("#F8F5EE"))
        ViewCompat.setOnApplyWindowInsetsListener(contentRoot) { view, insets ->
            val bars = insets.getInsets(
                WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout()
            )
            view.setPadding(bars.left, bars.top, bars.right, bars.bottom)
            insets
        }
        applySystemBarsTheme("#F8F5EE", isDark = false)
        requestNotificationPermissionIfNeeded()
    }

    override fun onWebViewCreate(webView: WebView) {
        super.onWebViewCreate(webView)
        // Allow audio playback inside the WebView without requiring a fresh user gesture per sentence
        webView.settings.mediaPlaybackRequiresUserGesture = false
        CronistaAudioBridge.attachWebView(webView)
        val bridge = CronistaAudioBridge(applicationContext) { bgHex, isDark ->
            applySystemBarsTheme(bgHex, isDark)
        }
        audioBridge = bridge
        webView.addJavascriptInterface(bridge, "CronistaAndroidAudio")
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (CronistaAudioBridge.volumeKeyPagingEnabled && !CronistaMediaService.isRunning) {
            when (event.keyCode) {
                KeyEvent.KEYCODE_VOLUME_UP -> {
                    if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                        CronistaAudioBridge.dispatchVolumePage("prev")
                    }
                    return true
                }
                KeyEvent.KEYCODE_VOLUME_DOWN -> {
                    if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) {
                        CronistaAudioBridge.dispatchVolumePage("next")
                    }
                    return true
                }
            }
        }
        return super.dispatchKeyEvent(event)
    }

    private fun applySystemBarsTheme(bgHex: String, isDark: Boolean) {
        val colorInt = try {
            Color.parseColor(bgHex)
        } catch (_: Throwable) {
            if (isDark) Color.parseColor("#121519") else Color.parseColor("#F8F5EE")
        }
        findViewById<View>(android.R.id.content)?.setBackgroundColor(colorInt)
        @Suppress("DEPRECATION")
        window.statusBarColor = colorInt
        @Suppress("DEPRECATION")
        window.navigationBarColor = colorInt

        val controller = WindowInsetsControllerCompat(window, window.decorView)
        controller.isAppearanceLightStatusBars = !isDark
        controller.isAppearanceLightNavigationBars = !isDark
    }

    override fun onDestroy() {
        CronistaAudioBridge.volumeKeyPagingEnabled = false
        audioBridge?.shutdown()
        audioBridge = null
        super.onDestroy()
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
            if (!granted) {
                ActivityCompat.requestPermissions(
                    this,
                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                    1001
                )
            }
        }
    }
}
