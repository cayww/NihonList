package com.nihonlist.app.util

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.nihonlist.app.data.VocabLibrary
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import org.json.JSONObject
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

enum class ExampleKind { EXAMPLES, GRAMMAR }

data class WordBulkState(
    val active: Boolean = false,
    val cancelling: Boolean = false,
    val library: VocabLibrary? = null,
    val completed: Int = 0,
    val total: Int = 0,
    val failed: Int = 0,
)

data class ExampleBulkState(
    val active: Boolean = false,
    val cancelling: Boolean = false,
    val kind: ExampleKind? = null,
    val completed: Int = 0,
    val total: Int = 0,
    val failed: Int = 0,
)

data class CacheStat(val count: Int = 0, val bytes: Long = 0)

internal object AudioIO {
    val main = Handler(Looper.getMainLooper())

    fun isMp3(data: ByteArray): Boolean {
        if (data.size < 2) return false
        val id3 = data.size >= 3 && data[0] == 0x49.toByte() && data[1] == 0x44.toByte() && data[2] == 0x33.toByte()
        val fb = data[0] == 0xFF.toByte() && (data[1] == 0xFB.toByte() || data[1] == 0xF3.toByte())
        return id3 || fb
    }

    fun isMp3(file: File): Boolean {
        if (!file.exists() || file.length() < 2) return false
        return runCatching {
            val b = ByteArray(3)
            file.inputStream().use { it.read(b) }
            isMp3(b)
        }.getOrDefault(false)
    }

    fun stat(dir: File): CacheStat {
        if (!dir.exists()) return CacheStat()
        var count = 0
        var bytes = 0L
        dir.listFiles()?.forEach { f ->
            if (f.isFile && f.name.endsWith(".mp3")) {
                count++
                bytes += f.length()
            }
        }
        return CacheStat(count, bytes)
    }

    fun sha256(text: String): String {
        val md = MessageDigest.getInstance("SHA-256")
        return md.digest(text.toByteArray(Charsets.UTF_8)).joinToString("") { "%02x".format(it) }
    }
}

/** 词库发音缓存：标准词库 → nhk/（NHK 真人发音），扩展词库 → words/（TTS 合成发音）。 */
class WordAudioCache(context: Context) {
    private val app = context.applicationContext
    private val root = File(app.filesDir, "audio")

    private val io = Executors.newFixedThreadPool(3)
    private val bulkIo = Executors.newSingleThreadExecutor()
    private val cancelFlag = AtomicBoolean(false)
    private val bulkActive = AtomicBoolean(false)

    private val _bulk = MutableStateFlow(WordBulkState())
    val bulk: StateFlow<WordBulkState> = _bulk

    private val _stats = MutableStateFlow(CacheStat())
    val stats: StateFlow<CacheStat> = _stats

    init {
        refreshStats()
    }

    fun directory(library: VocabLibrary): String = if (library == VocabLibrary.STANDARD) "nhk" else "words"
    fun audioLabel(library: VocabLibrary): String = if (library == VocabLibrary.STANDARD) "NHK 真人发音" else "TTS 合成发音"
    fun dir(library: VocabLibrary): File = File(root, directory(library))
    fun localFile(id: String, library: VocabLibrary): File = File(dir(library), "$id.mp3")
    fun cachedFile(id: String, library: VocabLibrary): File? = localFile(id, library).takeIf { it.exists() && it.length() > 0 }

    fun cachedBytes(library: VocabLibrary): Long = AudioIO.stat(dir(library)).bytes
    fun cachedCount(library: VocabLibrary): Int = AudioIO.stat(dir(library)).count

    /** 命中缓存直接返回；否则从 R2 下载，失败返回 null（调用方回退系统 TTS）。 */
    fun request(id: String, library: VocabLibrary, callback: (File?) -> Unit) {
        cachedFile(id, library)?.let {
            callback(it)
            return
        }
        val url = ResourceHost.audio(directory(library) + "/$id.mp3")
        io.execute {
            val ok = downloadOne(url, localFile(id, library))
            AudioIO.main.post {
                refreshStats()
                callback(if (ok) localFile(id, library) else null)
            }
        }
    }

    private fun downloadOne(url: String, dest: File): Boolean {
        val tmp = File(dest.parentFile, dest.name + ".dl")
        val ok = Net.download(url, tmp, timeoutMs = 15000) && AudioIO.isMp3(tmp)
        if (!ok) {
            tmp.delete()
            return false
        }
        if (dest.exists()) dest.delete()
        return tmp.renameTo(dest)
    }

    /** 批量下载指定词库下缺失的语音。 */
    fun downloadAll(ids: List<String>, library: VocabLibrary) {
        if (bulkActive.get() || ids.isEmpty()) return
        val missing = ids.filter { cachedFile(it, library) == null }
        if (missing.isEmpty()) return
        val already = ids.size - missing.size
        cancelFlag.set(false)
        bulkActive.set(true)
        _bulk.value = WordBulkState(active = true, library = library, completed = already, total = ids.size, failed = 0)
        bulkIo.execute {
            var done = already
            var failed = 0
            for (id in missing) {
                if (cancelFlag.get()) break
                val ok = downloadOne(ResourceHost.audio(directory(library) + "/$id.mp3"), localFile(id, library))
                done++
                if (!ok) failed++
                _bulk.value = WordBulkState(active = true, cancelling = false, library = library, completed = done, total = ids.size, failed = failed)
            }
            refreshStats()
            val finalFailed = _bulk.value.failed
            _bulk.value = WordBulkState(active = false, cancelling = false, library = library, completed = done, total = ids.size, failed = finalFailed)
            bulkActive.set(false)
        }
    }

    fun cancelDownloadAll() {
        if (!bulkActive.get()) return
        cancelFlag.set(true)
        _bulk.value = _bulk.value.copy(cancelling = true)
    }

    fun clearCache(library: VocabLibrary) {
        dir(library).listFiles()?.forEach { runCatching { it.delete() } }
        refreshStats()
    }

    fun refreshStats() {
        _stats.value = AudioIO.stat(dir(VocabLibrary.STANDARD)) + AudioIO.stat(dir(VocabLibrary.EXTENDED))
    }

    private operator fun CacheStat.plus(o: CacheStat) = CacheStat(count + o.count, bytes + o.bytes)
}

/** 例句 / 语法句型音频缓存：按映射表查路径，下载缓存到 audio/examples/<sha256(text)>.mp3。 */
class ExampleAudioCache(context: Context) {
    private val app = context.applicationContext
    private val root = File(app.filesDir, "audio/examples")
    private val io = Executors.newFixedThreadPool(3)
    private val bulkIo = Executors.newSingleThreadExecutor()

    private val maps = arrayOfNulls<Map<String, String>>(2)
    private val loading = BooleanArray(2)
    private val cancelFlag = AtomicBoolean(false)
    private val bulkActive = AtomicBoolean(false)

    private val _bulk = MutableStateFlow(ExampleBulkState())
    val bulk: StateFlow<ExampleBulkState> = _bulk

    private val _stats = MutableStateFlow(CacheStat())
    val stats: StateFlow<CacheStat> = _stats

    /** 映射表条目总数（audio_map_meta.json）。 */
    val exampleTotalCount: Int = 59429
    val grammarTotalCount: Int = 12882

    init {
        refreshStats()
    }

    fun localFile(text: String): File = File(root, AudioIO.sha256(text.trim()) + ".mp3")
    fun cachedFile(text: String): File? = localFile(text).takeIf { it.exists() && it.length() > 0 }

    private fun ensureMap(kind: ExampleKind): Map<String, String>? {
        val i = kind.ordinal
        maps[i]?.let { return it }
        synchronized(this) {
            maps[i]?.let { return it }
            if (loading[i]) return maps[i]
            loading[i] = true
            try {
                val name = if (kind == ExampleKind.GRAMMAR) "grammar_audio_map.json" else "example_audio_map.json"
                val raw = app.assets.open("data/$name").bufferedReader(Charsets.UTF_8).use { it.readText() }
                val obj = JSONObject(raw)
                val map = HashMap<String, String>(obj.length() * 2)
                val it = obj.keys()
                while (it.hasNext()) {
                    val k = it.next()
                    map[k] = obj.optString(k)
                }
                maps[i] = map
            } catch (_: Throwable) {
                maps[i] = emptyMap()
            } finally {
                loading[i] = false
            }
            return maps[i]
        }
    }

    fun hasAudio(text: String, kind: ExampleKind): Boolean {
        val key = text.trim()
        if (key.isEmpty()) return false
        return ensureMap(kind)?.containsKey(key) == true
    }

    /** 查表并获取音频：命中返回本地文件，未命中/下载失败返回 null（回退系统 TTS）。 */
    fun request(text: String, kind: ExampleKind, callback: (File?) -> Unit) {
        val key = text.trim()
        if (key.isEmpty()) {
            callback(null)
            return
        }
        cachedFile(key)?.let {
            callback(it)
            return
        }
        io.execute {
            val path = ensureMap(kind)?.get(key)
            if (path == null) {
                AudioIO.main.post { callback(null) }
                return@execute
            }
            val dest = localFile(key)
            val ok = downloadOne(ResourceHost.audio(path), dest)
            AudioIO.main.post {
                if (ok) refreshStats()
                callback(if (ok) dest else null)
            }
        }
    }

    private fun downloadOne(url: String, dest: File): Boolean {
        val tmp = File(dest.parentFile, dest.name + ".dl")
        val ok = Net.download(url, tmp, timeoutMs = 15000) && AudioIO.isMp3(tmp)
        if (!ok) {
            tmp.delete()
            return false
        }
        if (dest.exists()) dest.delete()
        return tmp.renameTo(dest)
    }

    /** 一次下载某一类的全部音频（已缓存的自动跳过）。 */
    fun downloadAll(kind: ExampleKind, totalHint: Int) {
        if (bulkActive.get()) return
        cancelFlag.set(false)
        bulkActive.set(true)
        _bulk.value = ExampleBulkState(active = true, kind = kind, completed = 0, total = totalHint, failed = 0)
        bulkIo.execute {
            val map = ensureMap(kind) ?: emptyMap()
            val total = map.size
            var done = 0
            var failed = 0
            var cachedCount = 0
            for ((key, path) in map) {
                if (cancelFlag.get()) break
                if (cachedFile(key) != null) {
                    done++
                    cachedCount++
                } else {
                    val ok = downloadOne(ResourceHost.audio(path), localFile(key))
                    done++
                    if (!ok) failed++
                }
                if (done % 10 == 0 || done == total) {
                    _bulk.value = ExampleBulkState(active = true, kind = kind, completed = done, total = total, failed = failed)
                }
            }
            refreshStats()
            val f = failed
            _bulk.value = ExampleBulkState(active = false, kind = kind, completed = done, total = total, failed = f)
            bulkActive.set(false)
        }
    }

    fun cancelDownload() {
        if (!bulkActive.get()) return
        cancelFlag.set(true)
        _bulk.value = _bulk.value.copy(cancelling = true)
    }

    fun clearCache() {
        root.listFiles()?.forEach { runCatching { it.delete() } }
        refreshStats()
    }

    /** 仅删除单词例句缓存（保留语法发音缓存）。 */
    fun clearCacheExamples() {
        ensureMap(ExampleKind.EXAMPLES)?.keys?.forEach { runCatching { localFile(it).delete() } }
        refreshStats()
    }

    private fun cachedKeys(kind: ExampleKind): List<String> = ensureMap(kind)?.keys?.filter { cachedFile(it) != null } ?: emptyList()
    fun grammarCachedCount(): Int = cachedKeys(ExampleKind.GRAMMAR).size
    fun grammarBytes(): Long = cachedKeys(ExampleKind.GRAMMAR).sumOf { localFile(it).length() }
    fun clearGrammarCache() {
        ensureMap(ExampleKind.GRAMMAR)?.keys?.forEach { runCatching { localFile(it).delete() } }
        refreshStats()
    }

    fun refreshStats() {
        _stats.value = AudioIO.stat(root)
    }
}