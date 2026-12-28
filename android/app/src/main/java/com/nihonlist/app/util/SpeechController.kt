package com.nihonlist.app.util

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.PowerManager
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.nihonlist.app.data.VocabLibrary
import com.nihonlist.app.data.VocabWord
import java.io.File
import java.util.Locale

/**
 * 发音服务（对应 iOS Services/SpeechService.swift）。
 * 优先级与 iOS 一致：词库配音（标准词库 NHK 真人 / 扩展词库 TTS 合成）→ 回退系统日语 TTS；
 * 五十音优先播随包附带的真人录音；例句 / 句型先按音频映射表命中真实音频，再回退 TTS。
 */
class SpeechController(
    private val context: Context,
    val wordAudio: WordAudioCache,
    val exampleAudio: ExampleAudioCache,
) {
    private val app = context.applicationContext
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var pending: (() -> Unit)? = null
    private var mediaPlayer: MediaPlayer? = null
    private var focusRequest: AudioFocusRequest? = null
    private var finishHandler: (() -> Unit)? = null
    private var playGeneration = 0
    private var currentUtteranceId: String? = null

    /** 当前是否正在朗读 / 播放（对应 iOS isSpeaking）。 */
    var speaking by mutableStateOf(false)
        private set

    init {
        tts = TextToSpeech(app) { status ->
            ttsReady = status == TextToSpeech.SUCCESS
            if (ttsReady) {
                tts?.language = Locale.JAPANESE
                tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                    override fun onStart(utteranceId: String?) {
                        speaking = true
                    }

                    override fun onDone(utteranceId: String?) {
                        if (utteranceId != null && utteranceId == currentUtteranceId) {
                            finishPlayback()
                        }
                    }

                    @Deprecated("Deprecated in Java")
                    override fun onError(utteranceId: String?) {
                        if (utteranceId == null || utteranceId == currentUtteranceId) {
                            finishPlayback()
                        }
                    }
                })
            }
            pending?.invoke()
            pending = null
        }
    }

    /** 系统是否提供日语 TTS 语音。 */
    fun japaneseTtsAvailable(): Boolean {
        val engine = tts ?: return false
        return runCatching { engine.isLanguageAvailable(Locale.JAPANESE) >= TextToSpeech.LANG_AVAILABLE }.getOrDefault(false)
    }

    private fun nextGeneration(): Int {
        playGeneration += 1
        return playGeneration
    }

    // MARK: - 单词发音（优先已下载词库配音）

    fun speakWord(word: VocabWord, library: VocabLibrary, rate: Float = 0.45f, background: Boolean = false, completion: (() -> Unit)? = null) {
        stop()
        val gen = nextGeneration()
        wordAudio.request(word.id, library) { file ->
            if (gen != playGeneration) return@request
            if (file != null && playFile(file, background, completion)) return@request
            speak(word.k.ifEmpty { word.w }, rate = rate, background = background, completion = completion)
        }
    }

    // MARK: - 假名发音（优先随包真人录音 kana-<clip>.mp3）

    fun speakKana(clip: String, text: String, rate: Float = 0.45f): Boolean {
        stop()
        nextGeneration()
        if (playAssetInternal("kana/kana-$clip.mp3", null)) return true
        speak(text, rate = rate)
        return false
    }

    // MARK: - 例句 / 句型发音（映射表命中真实音频，未命中回退 TTS）

    fun speakExample(rawText: String, fallbackSpeech: String?, kind: ExampleKind, rate: Float = 0.45f, completion: (() -> Unit)? = null) {
        stop()
        val gen = nextGeneration()
        exampleAudio.request(rawText, kind) { file ->
            if (gen != playGeneration) return@request
            if (file != null && playFile(file, false, completion)) return@request
            if (fallbackSpeech == null) {
                completion?.invoke()
                return@request
            }
            speak(fallbackSpeech, rate = rate, completion = completion)
        }
    }

    // MARK: - 通用 TTS

    fun speak(
        text: String,
        rate: Float = 0.45f,
        language: Locale = Locale.JAPANESE,
        background: Boolean = false,
        completion: (() -> Unit)? = null,
    ) {
        stop()
        val trimmed = text.trim()
        if (trimmed.isEmpty()) {
            completion?.invoke()
            return
        }
        finishHandler = completion
        val run: () -> Unit = {
            val engine = tts
            if (engine == null || !ttsReady) {
                finishHandler = null
                completion?.invoke()
            } else {
                val avail = runCatching { engine.isLanguageAvailable(language) >= TextToSpeech.LANG_AVAILABLE }.getOrDefault(false)
                if (!avail) {
                    finishHandler = null
                    completion?.invoke()
                } else {
                    engine.language = language
                    engine.setSpeechRate((rate.coerceIn(0.1f, 0.9f) * 1.6f))
                    val id = "nihonlist-${System.nanoTime()}"
                    currentUtteranceId = id
                    speaking = true
                    engine.speak(trimmed, TextToSpeech.QUEUE_FLUSH, null, id)
                }
            }
        }
        if (ttsReady) run() else pending = run
    }

    /** 顺序朗读多段文本（不打断前一段）。 */
    fun speakSequence(parts: List<String>, rate: Float = 0.45f, language: Locale = Locale.JAPANESE) {
        stop()
        val run: () -> Unit = seq@{
            val engine = tts ?: return@seq
            if (!ttsReady) return@seq
            engine.language = language
            engine.setSpeechRate((rate.coerceIn(0.1f, 0.9f) * 1.6f))
            val cleaned = parts.filter { it.isNotBlank() }
            if (cleaned.isEmpty()) return@seq
            val base = System.nanoTime()
            val ids = cleaned.mapIndexed { i, part ->
                val id = "nihonlist-seq-$base-$i"
                engine.speak(part, if (i == 0) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD, null, id)
                id
            }
            currentUtteranceId = ids.lastOrNull()
            speaking = true
        }
        if (ttsReady) run() else pending = run
    }

    // MARK: - 音频文件播放

    private fun requestFocus(): AudioFocusRequest? {
        return runCatching {
            val am = app.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build()
            val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                .setAudioAttributes(attrs)
                .setAcceptsDelayedFocusGain(false)
                .setOnAudioFocusChangeListener { }
                .build()
            am.requestAudioFocus(req)
            req
        }.getOrNull()
    }

    private fun abandonFocus() {
        runCatching {
            val am = app.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            focusRequest?.let { am.abandonAudioFocusRequest(it) }
        }
        focusRequest = null
    }

    private fun playFile(file: File, background: Boolean, completion: (() -> Unit)?): Boolean {
        return runCatching {
            releasePlayer()
            val mp = MediaPlayer()
            mediaPlayer = mp
            focusRequest = requestFocus()
            mp.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build()
            )
            mp.setWakeMode(app, PowerManager.PARTIAL_WAKE_LOCK)
            mp.setDataSource(file.absolutePath)
            mp.setOnCompletionListener {
                finishPlayback()
            }
            mp.setOnErrorListener { _, _, _ ->
                finishHandler = null
                releasePlayer()
                false
            }
            finishHandler = completion
            mp.prepare()
            mp.start()
            speaking = true
            true
        }.getOrElse {
            finishHandler = null
            releasePlayer()
            false
        }
    }

    /** 播放 assets 下的音频（五十音真人发音）。 */
    fun playAsset(context: Context, assetPath: String, onCompletion: (() -> Unit)? = null) {
        playAssetInternal(assetPath, onCompletion)
    }

    private fun playAssetInternal(assetPath: String, onCompletion: (() -> Unit)?): Boolean {
        return runCatching {
            releasePlayer()
            val mp = MediaPlayer()
            mediaPlayer = mp
            focusRequest = requestFocus()
            mp.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build()
            )
            app.assets.openFd(assetPath).use { fd ->
                mp.setDataSource(fd.fileDescriptor, fd.startOffset, fd.length)
            }
            mp.setOnCompletionListener {
                finishPlayback()
            }
            mp.setOnErrorListener { _, _, _ ->
                finishHandler = null
                releasePlayer()
                true
            }
            finishHandler = onCompletion
            mp.prepare()
            mp.start()
            speaking = true
            true
        }.getOrElse {
            finishHandler = null
            releasePlayer()
            false
        }
    }

    private fun finishPlayback() {
        val h = finishHandler
        finishHandler = null
        releasePlayer()
        speaking = false
        h?.invoke()
    }

    private fun releasePlayer() {
        currentUtteranceId = null
        runCatching {
            mediaPlayer?.setOnCompletionListener(null)
            mediaPlayer?.setOnErrorListener(null)
            mediaPlayer?.stop()
        }
        runCatching { mediaPlayer?.release() }
        mediaPlayer = null
        abandonFocus()
    }

    /** 停止一切发音（对应 iOS stop）。 */
    fun stop() {
        nextGeneration()
        finishHandler = null
        currentUtteranceId = null
        runCatching { tts?.stop() }
        releasePlayer()
        speaking = false
    }

    fun stopAsset() {
        releasePlayer()
        speaking = false
    }

    /** 退到后台时：没有连续后台播放占用会话则停掉短语音（对应 handleDidEnterBackground）。 */
    fun onAppBackgrounded() {
        if (!NowPlaying.isActive.value) stop()
    }

    fun shutdown() {
        stop()
        runCatching { tts?.shutdown() }
        tts = null
    }
}