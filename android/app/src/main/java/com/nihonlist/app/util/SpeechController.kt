package com.nihonlist.app.util

import android.content.Context
import android.media.MediaPlayer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.util.Locale

/**
 * 发音服务（对应 iOS Services/SpeechService.swift 的系统 TTS 部分）。
 * iOS 端优先播放 NHK 真人发音包，其次 TTS 合成；Android 端使用系统 TextToSpeech（ja-JP）。
 * iOS AVSpeechUtterance rate 0.45 对应 Android setSpeechRate ≈ rate × 1.6（1.0 为常速）。
 */
class SpeechController(context: Context) {
    private var tts: TextToSpeech? = null
    private var ready = false
    private var pending: (() -> Unit)? = null
    private var mediaPlayer: MediaPlayer? = null

    /** 当前是否正在朗读（用于按钮动画 / 听写状态）。 */
    var speaking by mutableStateOf(false)
        private set

    init {
        tts = TextToSpeech(context.applicationContext) { status ->
            ready = status == TextToSpeech.SUCCESS
            if (ready) {
                tts?.language = Locale.JAPANESE
                tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                    override fun onStart(utteranceId: String?) { speaking = true }
                    override fun onDone(utteranceId: String?) { speaking = false }
                    @Deprecated("Deprecated in Java")
                    override fun onError(utteranceId: String?) { speaking = false }
                })
            }
            pending?.invoke()
            pending = null
        }
    }

    fun speak(text: String, rate: Float = 0.45f, language: Locale = Locale.JAPANESE, onDone: (() -> Unit)? = null) {
        val clean = text.trim()
        if (clean.isEmpty()) { onDone?.invoke(); return }
        speakInternal(clean, rate, language, onDone)
    }

    private fun speakInternal(text: String, rate: Float, language: Locale, onDone: (() -> Unit)?) {
        val run: () -> Unit = {
            val engine = tts
            if (engine == null || !ready) {
                onDone?.invoke()
            } else {
                engine.language = language
                engine.setSpeechRate((rate.coerceIn(0.1f, 0.9f) * 1.6f))
                // API 31+ 直接使用 speak(CharSequence, int, Bundle, String)
                engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, "nihonlist-${System.nanoTime()}")
                if (onDone != null) {
                    // 用轮询 onDone 的方式简化多段朗读：把回调挂到下一段由调用方负责
                    onDone.invoke()
                }
            }
        }
        if (ready) run() else pending = run
    }

    /** 顺序朗读一段文本（假名 + 例句等），不打断上一段时使用 QUEUE_ADD。 */
    fun speakSequence(parts: List<String>, rate: Float = 0.45f, language: Locale = Locale.JAPANESE) {
        val engine = tts ?: return
        val run: () -> Unit = {
            engine.language = language
            engine.setSpeechRate((rate.coerceIn(0.1f, 0.9f) * 1.6f))
            parts.filter { it.isNotBlank() }.forEachIndexed { index, part ->
                engine.speak(part, if (index == 0) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD, null, "nihonlist-seq-$index-${System.nanoTime()}")
            }
        }
        if (ready) run() else pending = run
    }

    /** 播放 assets 下的音频（五十音真人发音）。 */
    fun playAsset(context: Context, assetPath: String, onCompletion: (() -> Unit)? = null) {
        stopAsset()
        runCatching {
            val fd = context.assets.openFd(assetPath)
            mediaPlayer = MediaPlayer().apply {
                setDataSource(fd.fileDescriptor, fd.startOffset, fd.length)
                fd.close()
                prepare()
                setOnCompletionListener { onCompletion?.invoke() }
                start()
            }
        }
    }

    fun stop() {
        tts?.stop()
        speaking = false
    }

    fun stopAsset() {
        runCatching { mediaPlayer?.stop() }
        runCatching { mediaPlayer?.release() }
        mediaPlayer = null
    }

    fun shutdown() {
        stop(); stopAsset()
        tts?.shutdown()
        tts = null
    }
}