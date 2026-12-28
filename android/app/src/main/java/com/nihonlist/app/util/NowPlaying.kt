package com.nihonlist.app.util

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import com.nihonlist.app.MainActivity
import kotlinx.coroutines.flow.MutableStateFlow

data class PlayItem(
    val uri: Uri,
    val title: String = "",
    val subtitle: String? = null,
    val artUri: Uri? = null,
)

/** 连续播放条目：听写队列 / 真题听力（对应 iOS NowPlayingCenter 的后台会话）。 */
object NowPlaying {
    @Volatile
    private var player: ExoPlayer? = null

    @Volatile
    private var session: MediaSession? = null

    @Volatile
    private var lastContext: Context? = null

    val isActive = MutableStateFlow(false)
    val isPlaying = MutableStateFlow(false)

    @Synchronized
    fun player(context: Context): ExoPlayer {
        val app = context.applicationContext
        lastContext = app
        player?.let { return it }
        val attrs = AudioAttributes.Builder()
            .setUsage(C.USAGE_MEDIA)
            .setContentType(C.AUDIO_CONTENT_TYPE_SPEECH)
            .build()
        val p = ExoPlayer.Builder(app).setAudioAttributes(attrs, true).build()
        p.addListener(object : Player.Listener {
            override fun onIsPlayingChanged(playing: Boolean) {
                isPlaying.value = playing
            }

            override fun onPlaybackStateChanged(state: Int) {
                isActive.value = state != Player.STATE_IDLE && p.mediaItemCount > 0
            }

            override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
                if (!playWhenReady && p.playbackState == Player.STATE_IDLE) isActive.value = false
            }
        })
        player = p
        return p
    }

    @Synchronized
    internal fun attachSession(s: MediaSession) {
        session = s
    }

    @Synchronized
    internal fun detachSession() {
        session = null
    }

    private fun startService(context: Context) {
        val intent = Intent(context.applicationContext, PlaybackService::class.java)
        runCatching { context.applicationContext.startService(intent) }
    }

    private fun mediaItem(item: PlayItem): MediaItem {
        val md = MediaMetadata.Builder()
            .setTitle(item.title)
            .setArtist(item.subtitle ?: "")
            .apply { item.artUri?.let { setArtworkUri(it) } }
            .build()
        return MediaItem.Builder().setUri(item.uri).setMediaMetadata(md).build()
    }

    fun playList(context: Context, items: List<PlayItem>, startIndex: Int = 0, startPositionMs: Long = 0) {
        if (items.isEmpty()) return
        val p = player(context)
        startService(context)
        p.setMediaItems(items.map { mediaItem(it) }, startIndex.coerceIn(0, items.size - 1), startPositionMs.coerceAtLeast(0))
        p.prepare()
        p.playWhenReady = true
        isActive.value = true
    }

    fun playSingle(context: Context, item: PlayItem, startPositionMs: Long = 0) {
        playList(context, listOf(item), 0, startPositionMs)
    }

    fun pause() {
        player?.pause()
    }

    fun resume() {
        lastContext?.let { startService(it) }
        player?.play()
    }

    fun toggle() {
        val p = player ?: return
        if (p.isPlaying) p.pause() else {
            lastContext?.let { startService(it) }
            p.play()
        }
    }

    fun seekTo(positionMs: Long) {
        player?.seekTo(positionMs.coerceAtLeast(0))
    }

    fun seekTo(index: Int, positionMs: Long = 0) {
        player?.seekTo(index.coerceAtLeast(0), positionMs.coerceAtLeast(0))
    }

    fun skip(deltaMs: Long) {
        val p = player ?: return
        val target = (p.currentPosition + deltaMs).coerceAtLeast(0)
        val dur = p.duration
        p.seekTo(if (dur > 0) target.coerceAtMost(dur) else target)
    }

    fun next() {
        player?.let { if (it.hasNextMediaItem()) it.seekToNextMediaItem() }
    }

    fun previous() {
        player?.let { if (it.hasPreviousMediaItem()) it.seekToPreviousMediaItem() }
    }

    fun stop() {
        isActive.value = false
        isPlaying.value = false
        runCatching { player?.stop() }
        runCatching { player?.clearMediaItems() }
    }

    fun release() {
        runCatching { session?.release() }
        session = null
        runCatching { player?.release() }
        player = null
    }
}

/** 后台播放服务：Media3 MediaSessionService 提供锁屏 / 通知栏播放控制。 */
class PlaybackService : MediaSessionService() {
    private var mediaSession: MediaSession? = null
    private var player: ExoPlayer? = null

    @OptIn(UnstableApi::class)
    override fun onCreate() {
        super.onCreate()
        val p = NowPlaying.player(this)
        player = p
        val sessionActivity = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        mediaSession = MediaSession.Builder(this, p)
            .setSessionActivity(sessionActivity)
            .build()
        NowPlaying.attachSession(mediaSession!!)
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? = mediaSession

    override fun onTaskRemoved(rootIntent: Intent?) {
        val p = mediaSession?.player
        if (p == null || !p.playWhenReady) {
            stopSelf()
        }
    }

    override fun onDestroy() {
        NowPlaying.detachSession()
        mediaSession?.run {
            player.release()
            release()
        }
        mediaSession = null
        super.onDestroy()
    }
}