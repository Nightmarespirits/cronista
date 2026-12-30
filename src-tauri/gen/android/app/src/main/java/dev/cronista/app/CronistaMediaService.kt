package dev.cronista.app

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
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.support.v4.media.MediaMetadataCompat
import android.support.v4.media.session.MediaSessionCompat
import android.support.v4.media.session.PlaybackStateCompat
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.media.app.NotificationCompat.MediaStyle

/**
 * Foreground Service powering Cronista's lock-screen audiobook controls, Bluetooth media keys,
 * Android AudioFocus management, headphone-unplug auto-pause, and screen-off WakeLock.
 */
class CronistaMediaService : Service() {

    companion object {
        private const val TAG = "CronistaMediaService"
        const val CHANNEL_ID = "cronista_audiobook_channel"
        const val NOTIFICATION_ID = 4108

        const val ACTION_UPDATE = "dev.cronista.app.action.UPDATE"
        const val ACTION_PLAY_PAUSE = "dev.cronista.app.action.PLAY_PAUSE"
        const val ACTION_NEXT = "dev.cronista.app.action.NEXT"
        const val ACTION_PREVIOUS = "dev.cronista.app.action.PREVIOUS"
        const val ACTION_STOP = "dev.cronista.app.action.STOP"

        const val EXTRA_TITLE = "title"
        const val EXTRA_CHAPTER = "chapter"
        const val EXTRA_AUTHOR = "author"
        const val EXTRA_IS_PLAYING = "isPlaying"
        const val EXTRA_SPEED = "speed"
        const val EXTRA_POSITION_MS = "positionMs"
        const val EXTRA_DURATION_MS = "durationMs"

        @Volatile
        var isRunning: Boolean = false
    }

    private var mediaSession: MediaSessionCompat? = null
    private var audioManager: AudioManager? = null
    private var audioFocusRequest: AudioFocusRequest? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var noisyReceiverRegistered = false

    private var currentTitle: String = "Cronista"
    private var currentChapter: String = "Narración en curso"
    private var currentAuthor: String = "Audiolibro"
    private var isPlaying: Boolean = false
    private var playbackSpeed: Float = 1.0f
    private var positionMs: Long = 0L
    private var durationMs: Long = 0L

    private val becomingNoisyReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY && isPlaying) {
                CronistaAudioBridge.dispatchActionToWeb("pause")
            }
        }
    }

    private val audioFocusListener = AudioManager.OnAudioFocusChangeListener { focusChange ->
        when (focusChange) {
            AudioManager.AUDIOFOCUS_LOSS,
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                if (isPlaying) {
                    CronistaAudioBridge.dispatchActionToWeb("pause")
                }
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        isRunning = true
        try {
            audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            createNotificationChannel()

            val powerManager = getSystemService(Context.POWER_SERVICE) as? PowerManager
            wakeLock = powerManager?.newWakeLock(
                PowerManager.PARTIAL_WAKE_LOCK,
                "dev.cronista.app:audiobook_playback"
            )?.apply {
                setReferenceCounted(false)
            }

            mediaSession = MediaSessionCompat(this, "CronistaMediaSession").apply {
                setCallback(object : MediaSessionCompat.Callback() {
                    override fun onPlay() {
                        CronistaAudioBridge.dispatchActionToWeb("play")
                    }

                    override fun onPause() {
                        CronistaAudioBridge.dispatchActionToWeb("pause")
                    }

                    override fun onSkipToNext() {
                        CronistaAudioBridge.dispatchActionToWeb("next")
                    }

                    override fun onSkipToPrevious() {
                        CronistaAudioBridge.dispatchActionToWeb("previous")
                    }

                    override fun onStop() {
                        CronistaAudioBridge.dispatchActionToWeb("stop")
                        stopPlaybackService()
                    }
                })
                isActive = true
            }
        } catch (t: Throwable) {
            Log.e(TAG, "Error initializing CronistaMediaService", t)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            when (intent?.action) {
                ACTION_UPDATE -> {
                    currentTitle = intent.getStringExtra(EXTRA_TITLE)?.ifBlank { "Cronista" } ?: currentTitle
                    currentChapter = intent.getStringExtra(EXTRA_CHAPTER)?.ifBlank { "Audiolibro" } ?: currentChapter
                    currentAuthor = intent.getStringExtra(EXTRA_AUTHOR)?.ifBlank { "Cronista" } ?: currentAuthor
                    isPlaying = intent.getBooleanExtra(EXTRA_IS_PLAYING, false)
                    playbackSpeed = intent.getFloatExtra(EXTRA_SPEED, 1.0f).coerceIn(0.5f, 2.5f)
                    positionMs = intent.getLongExtra(EXTRA_POSITION_MS, 0L).coerceAtLeast(0L)
                    durationMs = intent.getLongExtra(EXTRA_DURATION_MS, 0L).coerceAtLeast(0L)

                    // Always promote to foreground promptly after startForegroundService
                    updateMediaSessionState()
                    promoteToForeground()

                    if (isPlaying) {
                        requestAudioFocus()
                        acquireWakeLock()
                        registerNoisyReceiver()
                    } else {
                        releaseWakeLock()
                        unregisterNoisyReceiver()
                    }
                }
                ACTION_PLAY_PAUSE -> {
                    CronistaAudioBridge.dispatchActionToWeb(if (isPlaying) "pause" else "play")
                }
                ACTION_NEXT -> {
                    CronistaAudioBridge.dispatchActionToWeb("next")
                }
                ACTION_PREVIOUS -> {
                    CronistaAudioBridge.dispatchActionToWeb("previous")
                }
                ACTION_STOP -> {
                    CronistaAudioBridge.dispatchActionToWeb("stop")
                    stopPlaybackService()
                }
                else -> {
                    promoteToForeground()
                }
            }
        } catch (t: Throwable) {
            Log.e(TAG, "Error in onStartCommand", t)
            stopSelf()
        }
        return START_NOT_STICKY
    }

    private fun updateMediaSessionState() {
        val session = mediaSession ?: return
        val metadata = MediaMetadataCompat.Builder()
            .putString(MediaMetadataCompat.METADATA_KEY_TITLE, currentTitle)
            .putString(MediaMetadataCompat.METADATA_KEY_ARTIST, currentAuthor)
            .putString(MediaMetadataCompat.METADATA_KEY_ALBUM, currentChapter)
            .putLong(MediaMetadataCompat.METADATA_KEY_DURATION, durationMs)
            .build()
        session.setMetadata(metadata)

        val stateCode = if (isPlaying) {
            PlaybackStateCompat.STATE_PLAYING
        } else {
            PlaybackStateCompat.STATE_PAUSED
        }

        val actions = PlaybackStateCompat.ACTION_PLAY or
            PlaybackStateCompat.ACTION_PAUSE or
            PlaybackStateCompat.ACTION_PLAY_PAUSE or
            PlaybackStateCompat.ACTION_SKIP_TO_NEXT or
            PlaybackStateCompat.ACTION_SKIP_TO_PREVIOUS or
            PlaybackStateCompat.ACTION_STOP

        val playbackState = PlaybackStateCompat.Builder()
            .setActions(actions)
            .setState(stateCode, positionMs, if (isPlaying) playbackSpeed else 0f)
            .build()
        session.setPlaybackState(playbackState)
    }

    private fun promoteToForeground() {
        try {
            val notification = buildNotification()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (t: Throwable) {
            Log.e(TAG, "Could not promote CronistaMediaService to foreground", t)
        }
    }

    private fun buildNotification(): Notification {
        val openAppIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentPendingIntent = PendingIntent.getActivity(
            this,
            0,
            openAppIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val prevPending = serviceActionIntent(ACTION_PREVIOUS, 1)
        val playPausePending = serviceActionIntent(ACTION_PLAY_PAUSE, 2)
        val nextPending = serviceActionIntent(ACTION_NEXT, 3)
        val stopPending = serviceActionIntent(ACTION_STOP, 4)

        val playPauseIcon = if (isPlaying) {
            android.R.drawable.ic_media_pause
        } else {
            android.R.drawable.ic_media_play
        }
        val playPauseLabel = if (isPlaying) "Pausar" else "Reproducir"

        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_cronista_audio)
            .setContentTitle(currentTitle)
            .setContentText(currentChapter)
            .setSubText(currentAuthor)
            .setContentIntent(contentPendingIntent)
            .setDeleteIntent(stopPending)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(isPlaying)
            .setOnlyAlertOnce(true)
            .addAction(android.R.drawable.ic_media_previous, "Anterior", prevPending)
            .addAction(playPauseIcon, playPauseLabel, playPausePending)
            .addAction(android.R.drawable.ic_media_next, "Siguiente", nextPending)

        mediaSession?.sessionToken?.let { token ->
            builder.setStyle(
                MediaStyle()
                    .setMediaSession(token)
                    .setShowActionsInCompactView(0, 1, 2)
            )
        }
        return builder.build()
    }

    private fun serviceActionIntent(action: String, requestCode: Int): PendingIntent {
        val intent = Intent(this, CronistaMediaService::class.java).apply {
            this.action = action
        }
        return PendingIntent.getService(
            this,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Narración de audiolibros",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Controles en pantalla de bloqueo y reproducción en segundo plano de Cronista"
                setShowBadge(false)
            }
            val nm = getSystemService(NotificationManager::class.java)
            nm?.createNotificationChannel(channel)
        }
    }

    private fun requestAudioFocus() {
        val am = audioManager ?: return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                            .build()
                    )
                    .setOnAudioFocusChangeListener(audioFocusListener)
                    .build()
                audioFocusRequest = req
                am.requestAudioFocus(req)
            } else {
                @Suppress("DEPRECATION")
                am.requestAudioFocus(
                    audioFocusListener,
                    AudioManager.STREAM_MUSIC,
                    AudioManager.AUDIOFOCUS_GAIN
                )
            }
        } catch (t: Throwable) {
            Log.w(TAG, "requestAudioFocus failed", t)
        }
    }

    private fun abandonAudioFocus() {
        val am = audioManager ?: return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                audioFocusRequest?.let { am.abandonAudioFocusRequest(it) }
                audioFocusRequest = null
            } else {
                @Suppress("DEPRECATION")
                am.abandonAudioFocus(audioFocusListener)
            }
        } catch (t: Throwable) {
            Log.w(TAG, "abandonAudioFocus failed", t)
        }
    }

    private fun acquireWakeLock() {
        try {
            val wl = wakeLock ?: return
            if (!wl.isHeld) {
                wl.acquire(4 * 60 * 60 * 1000L)
            }
        } catch (t: Throwable) {
            Log.w(TAG, "acquireWakeLock failed", t)
        }
    }

    private fun releaseWakeLock() {
        try {
            val wl = wakeLock ?: return
            if (wl.isHeld) {
                wl.release()
            }
        } catch (t: Throwable) {
            Log.w(TAG, "releaseWakeLock failed", t)
        }
    }

    private fun registerNoisyReceiver() {
        if (!noisyReceiverRegistered) {
            try {
                ContextCompat.registerReceiver(
                    this,
                    becomingNoisyReceiver,
                    IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY),
                    ContextCompat.RECEIVER_NOT_EXPORTED
                )
                noisyReceiverRegistered = true
            } catch (t: Throwable) {
                Log.w(TAG, "registerNoisyReceiver failed", t)
            }
        }
    }

    private fun unregisterNoisyReceiver() {
        if (noisyReceiverRegistered) {
            try {
                unregisterReceiver(becomingNoisyReceiver)
            } catch (_: Throwable) {
            }
            noisyReceiverRegistered = false
        }
    }

    private fun stopPlaybackService() {
        isPlaying = false
        releaseWakeLock()
        unregisterNoisyReceiver()
        abandonAudioFocus()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Throwable) {
        }
        stopSelf()
    }

    override fun onDestroy() {
        isRunning = false
        releaseWakeLock()
        unregisterNoisyReceiver()
        abandonAudioFocus()
        try {
            mediaSession?.isActive = false
            mediaSession?.release()
        } catch (_: Throwable) {
        }
        mediaSession = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
