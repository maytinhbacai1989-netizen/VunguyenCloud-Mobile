package vn.vustudio.vunguyencloud

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.support.v4.media.MediaMetadataCompat
import android.support.v4.media.session.MediaSessionCompat
import android.support.v4.media.session.PlaybackStateCompat
import androidx.core.app.NotificationCompat
import androidx.media.app.NotificationCompat.MediaStyle

class AudioPlaybackService : Service() {

    companion object {
        const val CHANNEL_ID = "vunguyencloud_audio"
        const val NOTIF_ID = 4201
        const val ACT_PLAY = "PLAY"
        const val ACT_PAUSE = "PAUSE"
        const val ACT_RESUME = "RESUME"
        const val ACT_SEEK = "SEEK"
        const val ACT_STOP = "STOP"
        const val ACT_NEXT = "NEXT"
        const val ACT_PREV = "PREV"

        var onStateCallback: ((Boolean, Double, Double) -> Unit)? = null
        var onCommandCallback: ((String) -> Unit)? = null
    }

    private var player: MediaPlayer? = null
    private lateinit var mediaSession: MediaSessionCompat
    private var curTitle = "VunguyenCloud Music"
    private var curArtist = "VunguyenCloud Lossless"
    private val handler = Handler(Looper.getMainLooper())

    private val progressTicker = object : Runnable {
        override fun run() {
            val p = player
            if (p != null) {
                try {
                    val playing = p.isPlaying
                    val cur = p.currentPosition / 1000.0
                    val dur = if (p.duration > 0) p.duration / 1000.0 else 0.0
                    onStateCallback?.invoke(playing, cur, dur)
                } catch (_: Exception) {}
            }
            handler.postDelayed(this, 600)
        }
    }

    override fun onCreate() {
        super.onCreate()
        createChannel()
        mediaSession = MediaSessionCompat(this, "VunguyenCloudAudio").apply {
            setCallback(object : MediaSessionCompat.Callback() {
                override fun onPlay() { resumePlayback(); onCommandCallback?.invoke("play") }
                override fun onPause() { pausePlayback(); onCommandCallback?.invoke("pause") }
                override fun onSkipToNext() { onCommandCallback?.invoke("next") }
                override fun onSkipToPrevious() { onCommandCallback?.invoke("prev") }
                override fun onSeekTo(pos: Long) { player?.seekTo(pos.toInt()) }
            })
            isActive = true
        }
        handler.post(progressTicker)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACT_PLAY -> {
                val url = intent.getStringExtra("url") ?: return START_NOT_STICKY
                curTitle = intent.getStringExtra("title") ?: "VunguyenCloud Music"
                curArtist = intent.getStringExtra("artist") ?: "VunguyenCloud"
                val seekSec = intent.getDoubleExtra("seekSec", 0.0)
                playUrl(url, seekSec)
            }
            ACT_PAUSE -> { pausePlayback(); onCommandCallback?.invoke("pause") }
            ACT_RESUME -> { resumePlayback(); onCommandCallback?.invoke("play") }
            ACT_SEEK -> {
                val sec = intent.getDoubleExtra("sec", 0.0)
                try { player?.seekTo((sec * 1000).toInt()) } catch (_: Exception) {}
            }
            ACT_NEXT -> onCommandCallback?.invoke("next")
            ACT_PREV -> onCommandCallback?.invoke("prev")
            ACT_STOP -> {
                stopPlayback()
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
            }
        }
        return START_STICKY
    }

    private fun playUrl(url: String, seekSec: Double) {
        stopPlayback()
        startForeground(NOTIF_ID, buildNotification(true))
        try {
            player = MediaPlayer().apply {
                setWakeMode(applicationContext, PowerManager.PARTIAL_WAKE_LOCK)
                setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                        .build()
                )
                setDataSource(url)
                setOnPreparedListener { mp ->
                    if (seekSec > 1.0 && mp.duration > seekSec * 1000) {
                        mp.seekTo((seekSec * 1000).toInt())
                    }
                    mp.start()
                    updateSession(true, mp.duration.toLong())
                    updateNotification(true)
                }
                setOnCompletionListener {
                    updateSession(false, 0)
                    onCommandCallback?.invoke("ended")
                }
                prepareAsync()
            }
        } catch (_: Exception) {}
    }

    private fun pausePlayback() {
        try {
            player?.pause()
            updateSession(false, (player?.duration ?: 0).toLong())
            updateNotification(false)
        } catch (_: Exception) {}
    }

    private fun resumePlayback() {
        try {
            player?.start()
            updateSession(true, (player?.duration ?: 0).toLong())
            updateNotification(true)
        } catch (_: Exception) {}
    }

    private fun stopPlayback() {
        try {
            player?.stop()
            player?.release()
        } catch (_: Exception) {}
        player = null
    }

    private fun updateSession(playing: Boolean, durMs: Long) {
        mediaSession.setMetadata(
            MediaMetadataCompat.Builder()
                .putString(MediaMetadataCompat.METADATA_KEY_TITLE, curTitle)
                .putString(MediaMetadataCompat.METADATA_KEY_ARTIST, curArtist)
                .putLong(MediaMetadataCompat.METADATA_KEY_DURATION, durMs)
                .build()
        )
        val pos = try { (player?.currentPosition ?: 0).toLong() } catch (_: Exception) { 0L }
        val state = if (playing) PlaybackStateCompat.STATE_PLAYING else PlaybackStateCompat.STATE_PAUSED
        mediaSession.setPlaybackState(
            PlaybackStateCompat.Builder()
                .setActions(
                    PlaybackStateCompat.ACTION_PLAY or PlaybackStateCompat.ACTION_PAUSE or
                    PlaybackStateCompat.ACTION_SKIP_TO_NEXT or PlaybackStateCompat.ACTION_SKIP_TO_PREVIOUS or
                    PlaybackStateCompat.ACTION_SEEK_TO
                )
                .setState(state, pos, if (playing) 1f else 0f)
                .build()
        )
    }

    private fun servicePending(action: String, code: Int): PendingIntent {
        val i = Intent(this, AudioPlaybackService::class.java).apply { this.action = action }
        return PendingIntent.getService(this, code, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    private fun buildNotification(playing: Boolean): Notification {
        val openIntent = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val playPauseAction = if (playing) {
            NotificationCompat.Action(android.R.drawable.ic_media_pause, "Tạm dừng", servicePending(ACT_PAUSE, 2))
        } else {
            NotificationCompat.Action(android.R.drawable.ic_media_play, "Phát", servicePending(ACT_RESUME, 3))
        }
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(curTitle)
            .setContentText(curArtist)
            .setContentIntent(openIntent)
            .setOngoing(playing)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .addAction(android.R.drawable.ic_media_previous, "Trước", servicePending(ACT_PREV, 1))
            .addAction(playPauseAction)
            .addAction(android.R.drawable.ic_media_next, "Tiếp", servicePending(ACT_NEXT, 4))
            .setStyle(MediaStyle().setMediaSession(mediaSession.sessionToken).setShowActionsInCompactView(0, 1, 2))
            .build()
    }

    private fun updateNotification(playing: Boolean) {
        val nm = getSystemService(NotificationManager::class.java)
        nm?.notify(NOTIF_ID, buildNotification(playing))
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = NotificationChannel(CHANNEL_ID, "VunguyenCloud Music", NotificationManager.IMPORTANCE_LOW).apply {
                description = "Phát nhạc Lossless tắt màn hình VunguyenCloud"
            }
            getSystemService(NotificationManager::class.java)?.createNotificationChannel(ch)
        }
    }

    override fun onDestroy() {
        handler.removeCallbacks(progressTicker)
        stopPlayback()
        mediaSession.release()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
