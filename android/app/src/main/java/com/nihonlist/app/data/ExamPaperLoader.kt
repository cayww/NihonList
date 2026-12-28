package com.nihonlist.app.data

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.LruCache
import com.nihonlist.app.util.Net
import com.nihonlist.app.util.ResourceHost
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.zip.GZIPInputStream
import java.util.zip.ZipInputStream

// MARK: - 试卷加载器（对应 iOS ExamPaperLoader）

class ExamPaperLoader(private val context: Context) {
    private val app = context.applicationContext
    private val io = Executors.newSingleThreadExecutor()
    private val main = android.os.Handler(android.os.Looper.getMainLooper())

    data class State(
        val paper: ExamPaper? = null,
        val version: Int = 0,
        val isLoading: Boolean = false,
        val errorText: String? = null,
        val progress: Double = 0.0,
        val loadedExamID: String? = null,
    )

    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state
    private var loadedExamID: String? = null

    fun load(exam: ExamIndexEntry) {
        val tag = exam.tag
        val examID = exam.examID
        if (tag.isNullOrEmpty() || examID.isEmpty()) {
            _state.value = _state.value.copy(isLoading = false, errorText = "试卷信息不完整")
            return
        }
        if (loadedExamID == examID && (_state.value.paper != null || _state.value.isLoading)) return
        loadedExamID = examID
        _state.value = State(isLoading = true, loadedExamID = examID)
        val cached = cachedFile(app, examID)
        io.execute {
            // 先读本地缓存
            if (cached.exists()) {
                val parsed = runCatching { ExamPaper.parse(cached.readText()) }.getOrNull()
                if (parsed != null) {
                    main.post {
                        if (loadedExamID != examID) return@post
                        _state.value = _state.value.copy(paper = parsed, version = _state.value.version + 1, isLoading = false, errorText = null, progress = 1.0)
                    }
                    return@execute
                }
            }
            val url = ResourceHost.exams + "$tag/$examID.json.gz"
            var lastPct = -1
            val dest = File(app.cacheDir, "exam-dl-$examID.gz")
            val ok = Net.download(url, dest, timeoutMs = 30000) { p ->
                if (p >= 0) {
                    val pct = (p * 100).toInt()
                    if (pct >= 100 || pct - lastPct >= 1) {
                        lastPct = pct
                        main.post {
                            if (loadedExamID == examID) _state.value = _state.value.copy(progress = p, isLoading = true)
                        }
                    }
                }
            }
            if (!ok) {
                main.post {
                    if (loadedExamID != examID) return@post
                    loadedExamID = null
                    _state.value = _state.value.copy(isLoading = false, errorText = "加载失败，请检查网络后重试", progress = 0.0)
                }
                return@execute
            }
            val bytes = dest.readBytes()
            dest.delete()
            val jsonBytes = if (bytes.size > 2 && bytes[0] == 0x1F.toByte() && bytes[1] == 0x8B.toByte()) {
                runCatching { GZIPInputStream(ByteArrayInputStream(bytes)).use { it.readBytes() } }.getOrNull()
            } else bytes
            val text = jsonBytes?.toString(Charsets.UTF_8)
            val parsed = text?.let { ExamPaper.parse(it) }
            if (parsed == null) {
                main.post {
                    if (loadedExamID != examID) return@post
                    loadedExamID = null
                    _state.value = _state.value.copy(isLoading = false, errorText = "试卷解析失败", progress = 0.0)
                }
                return@execute
            }
            runCatching {
                cached.parentFile?.mkdirs()
                cached.writeText(text)
            }
            main.post {
                if (loadedExamID != examID) return@post
                _state.value = _state.value.copy(paper = parsed, version = _state.value.version + 1, isLoading = false, errorText = null, progress = 1.0)
            }
        }
    }

    /** 重置（退出试卷时调用）。 */
    fun clear() {
        loadedExamID = null
        _state.value = State()
    }

    companion object {
        fun papersDir(context: Context): File {
            val dir = File(context.applicationContext.filesDir, "exam-papers")
            if (!dir.exists()) dir.mkdirs()
            return dir
        }

        fun cachedFile(context: Context, examID: String): File = File(papersDir(context), "$examID.json")

        fun cachedBytes(context: Context): Long =
            papersDir(context).listFiles()?.filter { it.isFile }?.sumOf { it.length() } ?: 0L

        fun cachedCount(context: Context): Int = papersDir(context).listFiles()?.count { it.isFile && it.name.endsWith(".json") } ?: 0

        fun clearCache(context: Context) {
            papersDir(context).listFiles()?.forEach { runCatching { it.delete() } }
        }

        fun gunzip(bytes: ByteArray): ByteArray? {
            if (bytes.size <= 18 || bytes[0] != 0x1F.toByte() || bytes[1] != 0x8B.toByte() || bytes[2] != 0x08.toByte()) return null
            return runCatching { GZIPInputStream(ByteArrayInputStream(bytes)).use { it.readBytes() } }.getOrNull()
        }
    }
}

// MARK: - 试卷批量缓存（对应 iOS ExamPaperCache）

class ExamPaperCache(private val context: Context) {
    private val app = context.applicationContext
    private val io = Executors.newSingleThreadExecutor()
    private val main = android.os.Handler(android.os.Looper.getMainLooper())
    private val cancelFlag = AtomicBoolean(false)
    private val active = AtomicBoolean(false)
    private var batchID: String? = null
    private var batchTotal = 0
    private var batchDone = 0
    private var batchFailed = 0
    private var currentTitle: String? = null

    data class State(
        val cachedCount: Int = 0,
        val cachedBytes: Long = 0,
        val batchActive: Boolean = false,
        val batchID: String? = null,
        val batchTotal: Int = 0,
        val batchDone: Int = 0,
        val batchFailed: Int = 0,
        val batchCurrentTitle: String? = null,
    )

    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state

    init {
        refresh()
    }

    fun hasLocal(examID: String): Boolean = ExamPaperLoader.cachedFile(app, examID).exists()

    fun refresh() {
        _state.value = _state.value.copy(
            cachedCount = ExamPaperLoader.cachedCount(app),
            cachedBytes = ExamPaperLoader.cachedBytes(app),
            batchActive = active.get(),
            batchID = batchID,
            batchTotal = batchTotal,
            batchDone = batchDone,
            batchFailed = batchFailed,
            batchCurrentTitle = currentTitle,
        )
    }

    /** 串行下载所选范围内尚未缓存的试卷；已缓存的自动跳过。 */
    fun startBatch(id: String, exams: List<ExamIndexEntry>) {
        cancelBatch()
        val pending = exams.filter { e ->
            val examID = e.examID
            val tag = e.tag
            !examID.isNullOrEmpty() && !tag.isNullOrEmpty() && !hasLocal(examID)
        }
        batchID = id
        batchTotal = pending.size
        batchDone = 0
        batchFailed = 0
        currentTitle = null
        if (pending.isEmpty()) {
            refresh()
            return
        }
        cancelFlag.set(false)
        active.set(true)
        refresh()
        io.execute {
            for (exam in pending) {
                if (cancelFlag.get()) break
                currentTitle = exam.title
                refresh()
                val examID = exam.examID
                val tag = exam.tag ?: ""
                val dest = File(app.cacheDir, "exam-batch-$examID.gz")
                val ok = Net.download(ResourceHost.exams + "$tag/$examID.json.gz", dest, timeoutMs = 30000)
                var success = false
                if (ok) {
                    val bytes = dest.readBytes()
                    dest.delete()
                    val json = ExamPaperLoader.gunzip(bytes) ?: bytes
                    val text = json.toString(Charsets.UTF_8)
                    val has671 = runCatching { JSONObject(text).has("671") }.getOrDefault(false)
                    if (has671) {
                        val out = ExamPaperLoader.cachedFile(app, examID)
                        success = runCatching { out.parentFile?.mkdirs(); out.writeText(text) }.isSuccess
                    }
                }
                batchDone += 1
                if (!success) batchFailed += 1
                refresh()
            }
            finalizeBatch()
        }
    }

    private fun finalizeBatch() {
        active.set(false)
        currentTitle = null
        batchID = null
        refresh()
    }

    fun cancelBatch() {
        if (!active.get()) return
        cancelFlag.set(true)
        active.set(false)
        batchID = null
        currentTitle = null
        refresh()
    }

    fun clearAll() {
        ExamPaperLoader.clearCache(app)
        refresh()
    }

    fun remove(examIDs: List<String>) {
        examIDs.forEach { runCatching { ExamPaperLoader.cachedFile(app, it).delete() } }
        refresh()
    }
}

// MARK: - 逐题听力片段索引（对应 iOS ExamClipStore）

data class ExamClipEntry(val url: String, val bytes: Int, val examID: String?, val files: List<String>)

class ExamClipStore(context: Context) {
    private val clips: Map<String, ExamClipEntry>
    private val lines: Map<String, Map<String, List<Pair<Double, Double>>>>
    private val scriptCache = HashMap<String, List<Triple<String, Double, Double>>>()

    init {
        var c: Map<String, ExamClipEntry> = emptyMap()
        var l: Map<String, Map<String, List<Pair<Double, Double>>>> = emptyMap()
        runCatching {
            val raw = context.assets.open("data/clip_index.json").bufferedReader(Charsets.UTF_8).use { it.readText() }
            val obj = JSONObject(raw)
            val map = HashMap<String, ExamClipEntry>()
            val keys = obj.keys()
            while (keys.hasNext()) {
                val k = keys.next()
                val o = obj.optJSONObject(k) ?: continue
                val filesArr = o.optJSONArray("files")
                val files = ArrayList<String>()
                if (filesArr != null) for (i in 0 until filesArr.length()) files.add(filesArr.optString(i))
                map[k] = ExamClipEntry(o.optString("url"), o.optInt("bytes"), if (o.has("examID") && !o.isNull("examID")) o.optString("examID") else null, files)
            }
            c = map
        }
        runCatching {
            val raw = context.assets.open("data/clip_lines.json").bufferedReader(Charsets.UTF_8).use { it.readText() }
            val root = JSONObject(raw)
            val map = HashMap<String, Map<String, List<Pair<Double, Double>>>>()
            val eids = root.keys()
            while (eids.hasNext()) {
                val eid = eids.next()
                val filesObj = root.optJSONObject(eid) ?: continue
                val fm = HashMap<String, List<Pair<Double, Double>>>()
                val fkeys = filesObj.keys()
                while (fkeys.hasNext()) {
                    val fn = fkeys.next()
                    val arr = filesObj.optJSONArray(fn) ?: continue
                    val spans = ArrayList<Pair<Double, Double>>()
                    for (i in 0 until arr.length()) {
                        val pair = arr.optJSONArray(i) ?: continue
                        if (pair.length() >= 2) spans.add(pair.optDouble(0) to pair.optDouble(1))
                    }
                    fm[fn] = spans
                }
                map[eid] = fm
            }
            l = map
        }
        clips = c
        lines = l
    }

    fun clip(forExam: ExamIndexEntry): ExamClipEntry? = clips[forExam.key]

    fun lines(examID: String, file: String): List<Pair<Double, Double>> = lines[examID]?.get(file) ?: emptyList()

    fun lineIndex(examID: String, file: String, time: Double): Int? {
        val spans = lines(examID, file)
        for ((i, span) in spans.withIndex()) {
            val start = span.first - 0.15
            val end = if (i + 1 < spans.size) maxOf(span.second, spans[i + 1].first - 0.05) else span.second + 0.3
            if (time in start..end) return i
        }
        return null
    }

    @Synchronized
    fun scriptSentences(subtitle: String, examID: String, file: String): List<Triple<String, Double, Double>> {
        val cacheKey = "$examID::$file"
        scriptCache[cacheKey]?.let { return it }
        val spans = lines(examID, file)
        val texts = splitParagraphs(subtitle)
        val n = maxOf(texts.size, spans.size)
        val built = ArrayList<Triple<String, Double, Double>>(n)
        for (i in 0 until n) {
            val t = texts.getOrElse(i) { "" }
            val s = spans.getOrNull(i)?.first ?: 0.0
            val e = spans.getOrNull(i)?.second ?: 0.0
            built.add(Triple(t, s, e))
        }
        scriptCache[cacheKey] = built
        return built
    }

    private fun splitParagraphs(html: String): List<String> {
        if (html.isEmpty()) return emptyList()
        val out = ArrayList<String>()
        val regex = Regex("<p[^>]*>(.*?)</p>", RegexOption.DOT_MATCHES_ALL)
        for (m in regex.findAll(html)) {
            val plain = examPlainText(m.groupValues[1])
            if (plain.isNotEmpty()) out.add(plain)
        }
        if (out.isEmpty()) {
            val plain = examPlainText(html)
            if (plain.isNotEmpty()) out.addAll(plain.split("\n").filter { it.isNotEmpty() })
        }
        return out
    }
}

// MARK: - 试卷整卷听力音频缓存（对应 iOS ExamAudioCache）

class ExamAudioCache(context: Context) {
    private val app = context.applicationContext
    private val root = File(app.filesDir, "exam-audio")
    private val io = Executors.newFixedThreadPool(2)
    private val main = android.os.Handler(android.os.Looper.getMainLooper())

    private val _cachedBytes = MutableStateFlow(0L)
    val cachedBytes: StateFlow<Long> = _cachedBytes

    init { refresh() }

    fun localFile(examID: String): File = File(root, "$examID.mp3")
    fun hasLocal(examID: String): Boolean = localFile(examID).let { it.exists() && it.length() > 0 }

    /** 确保本地存在整卷音频；成功回调本地 File，失败回调 null。 */
    fun ensureLocal(examID: String, url: String, callback: (File?) -> Unit) {
        if (hasLocal(examID)) {
            callback(localFile(examID))
            return
        }
        io.execute {
            val dest = localFile(examID)
            val ok = Net.download(url, dest, timeoutMs = 30000) && dest.length() > 0
            main.post {
                refresh()
                callback(if (ok) dest else null)
            }
        }
    }

    fun remove(examID: String) {
        runCatching { localFile(examID).delete() }
        refresh()
    }

    fun clearAll() {
        root.listFiles()?.forEach { runCatching { it.delete() } }
        refresh()
    }

    fun remove(examIDs: List<String>) {
        examIDs.forEach { runCatching { localFile(it).delete() } }
        refresh()
    }

    data class BatchState(val active: Boolean = false, val batchID: String? = null, val batchTotal: Int = 0, val batchDone: Int = 0, val progress: Float = 0f)
    private val _batch = MutableStateFlow(BatchState())
    val batch: StateFlow<BatchState> = _batch
    private val batchIo = Executors.newSingleThreadExecutor()
    private val batchCancel = AtomicBoolean(false)
    private val batchRunning = AtomicBoolean(false)

    /** 批量下载整套听力（item: examID to url）。 */
    fun startBatch(id: String, items: List<Pair<String, String>>) {
        if (batchRunning.get()) return
        val pending = items.filter { !hasLocal(it.first) && it.second.isNotBlank() }
        if (pending.isEmpty()) return
        batchCancel.set(false)
        batchRunning.set(true)
        _batch.value = BatchState(active = true, batchID = id, batchTotal = pending.size, batchDone = 0)
        batchIo.execute {
            var done = 0
            for ((examID, url) in pending) {
                if (batchCancel.get()) break
                val ok = runCatching { Net.download(url, localFile(examID), timeoutMs = 120000) && localFile(examID).length() > 0 }.getOrDefault(false)
                if (!ok) runCatching { localFile(examID).delete() }
                done++
                _batch.value = BatchState(active = true, batchID = id, batchTotal = pending.size, batchDone = done, progress = done.toFloat() / pending.size)
            }
            batchRunning.set(false)
            refresh()
            _batch.value = BatchState()
        }
    }

    fun cancelBatch() {
        if (batchRunning.get()) batchCancel.set(true)
    }

    fun refresh() {
        _cachedBytes.value = root.listFiles()?.filter { it.isFile }?.sumOf { it.length() } ?: 0L
    }
}

// MARK: - 逐题听力片段缓存（对应 iOS ExamClipCache）

class ExamClipCache(context: Context) {
    private val app = context.applicationContext
    private val root = File(app.filesDir, "exam-clips")
    private val io = Executors.newFixedThreadPool(2)
    private val main = android.os.Handler(android.os.Looper.getMainLooper())

    private val _cachedBytes = MutableStateFlow(0L)
    val cachedBytes: StateFlow<Long> = _cachedBytes

    init { refresh() }

    fun clipDir(examID: String): File = File(root, examID)
    fun clipFile(examID: String, file: String): File = File(clipDir(examID), file)

    fun hasLocal(examID: String): Boolean {
        val items = clipDir(examID).listFiles() ?: return false
        return items.any { it.isFile && it.name.endsWith(".mp3") }
    }

    /** 确保整包片段 zip 已解压到本地；成功回调目录。 */
    fun ensureLocal(examID: String, url: String, callback: (File?) -> Unit) {
        if (hasLocal(examID)) {
            callback(clipDir(examID))
            return
        }
        io.execute {
            val zipFile = File(app.cacheDir, "clip-$examID.zip")
            val ok = Net.download(url, zipFile, timeoutMs = 120000)
            var success = false
            if (ok) {
                success = runCatching {
                    val dir = clipDir(examID)
                    dir.mkdirs()
                    ZipInputStream(zipFile.inputStream()).use { zis ->
                        while (true) {
                            val entry = zis.nextEntry ?: break
                            if (!entry.isDirectory) {
                                val name = entry.name.substringAfterLast('/')
                                if (name.isNotEmpty()) {
                                    val out = File(dir, name)
                                    FileOutputStream(out).use { fos -> zis.copyTo(fos) }
                                }
                            }
                            zis.closeEntry()
                        }
                    }
                    dir.listFiles()?.any { it.name.endsWith(".mp3") } == true
                }.getOrDefault(false)
                zipFile.delete()
            }
            main.post {
                refresh()
                callback(if (success) clipDir(examID) else null)
            }
        }
    }

    fun remove(examID: String) {
        clipDir(examID).deleteRecursively()
        refresh()
    }

    fun remove(examIDs: List<String>) {
        examIDs.forEach { runCatching { clipDir(it).deleteRecursively() } }
        refresh()
    }

    fun clearAll() {
        root.listFiles()?.forEach { it.deleteRecursively() }
        refresh()
    }

    data class BatchState(val active: Boolean = false, val batchID: String? = null, val batchTotal: Int = 0, val batchDone: Int = 0, val progress: Float = 0f)
    private val _batch = MutableStateFlow(BatchState())
    val batch: StateFlow<BatchState> = _batch
    private val batchIo = Executors.newSingleThreadExecutor()
    private val batchCancel = AtomicBoolean(false)
    private val batchRunning = AtomicBoolean(false)

    private fun downloadClip(examID: String, url: String): Boolean {
        val zipFile = File(app.cacheDir, "clip-$examID.zip")
        val ok = Net.download(url, zipFile, timeoutMs = 180000)
        var success = false
        if (ok) {
            success = runCatching {
                val dir = clipDir(examID)
                dir.mkdirs()
                ZipInputStream(zipFile.inputStream()).use { zis ->
                    while (true) {
                        val entry = zis.nextEntry ?: break
                        if (!entry.isDirectory) {
                            val name = entry.name.substringAfterLast('/')
                            if (name.isNotEmpty()) {
                                val out = File(dir, name)
                                FileOutputStream(out).use { fos -> zis.copyTo(fos) }
                            }
                        }
                        zis.closeEntry()
                    }
                }
                dir.listFiles()?.any { it.name.endsWith(".mp3") } == true
            }.getOrDefault(false)
            zipFile.delete()
        }
        return success
    }

    fun startBatch(id: String, items: List<Pair<String, String>>) {
        if (batchRunning.get()) return
        val pending = items.filter { !hasLocal(it.first) && it.second.isNotBlank() }
        if (pending.isEmpty()) return
        batchCancel.set(false)
        batchRunning.set(true)
        _batch.value = BatchState(active = true, batchID = id, batchTotal = pending.size, batchDone = 0)
        batchIo.execute {
            var done = 0
            for ((examID, url) in pending) {
                if (batchCancel.get()) break
                runCatching { downloadClip(examID, url) }
                done++
                _batch.value = BatchState(active = true, batchID = id, batchTotal = pending.size, batchDone = done, progress = done.toFloat() / pending.size)
            }
            batchRunning.set(false)
            refresh()
            _batch.value = BatchState()
        }
    }

    fun cancelBatch() {
        if (batchRunning.get()) batchCancel.set(true)
    }

    fun refresh() {
        var total = 0L
        root.walkTopDown().forEach { if (it.isFile) total += it.length() }
        _cachedBytes.value = total
    }
}

// MARK: - 试卷配图缓存（对应 iOS ExamPictureStore）

class ExamPictureStore(context: Context) {
    private val app = context.applicationContext
    private val root = File(app.filesDir, "exam-pictures")
    private val map: Map<String, String>
    private val memory = LruCache<String, Bitmap>(80)

    private val _cachedBytes = MutableStateFlow(0L)
    val cachedBytes: StateFlow<Long> = _cachedBytes

    init {
        var m: Map<String, String> = emptyMap()
        runCatching {
            val raw = context.assets.open("data/exam_picture_map.json").bufferedReader(Charsets.UTF_8).use { it.readText() }
            val obj = JSONObject(raw)
            val mm = HashMap<String, String>(obj.length() * 2)
            val keys = obj.keys()
            while (keys.hasNext()) {
                val k = keys.next()
                mm[k] = obj.optString(k)
            }
            m = mm
        }
        map = m
        refresh()
    }

    private fun lookupKey(imageId: String): String {
        val normalized = when {
            imageId.startsWith("exams/picture/") -> imageId
            imageId.contains("/") -> imageId.substringAfter("/")
            else -> imageId
        }
        val md = MessageDigest.getInstance("SHA-256")
        return md.digest(normalized.toByteArray(Charsets.UTF_8)).joinToString("") { "%02x".format(it) }
    }

    fun hasPicture(imageId: String): Boolean = imageId.isNotEmpty() && map.containsKey(lookupKey(imageId))

    /** 取配图：内存 → 磁盘 → R2（同步，需在 IO 线程调用）。 */
    fun loadBitmap(imageId: String): Bitmap? {
        if (imageId.isEmpty()) return null
        val relative = map[lookupKey(imageId)] ?: return null
        memory.get(relative)?.let { return it }
        val dest = File(root, relative.substringAfterLast('/'))
        var data: ByteArray? = null
        if (dest.exists()) {
            val cached = runCatching { dest.readBytes() }.getOrNull()
            if (cached != null && isImageData(cached)) data = cached
        }
        if (data == null) {
            val bytes = Net.getBytes(ResourceHost.audio(relative), timeoutMs = 20000) ?: return null
            if (!isImageData(bytes)) return null
            runCatching {
                root.mkdirs()
                dest.writeBytes(bytes)
            }
            data = bytes
            refresh()
        }
        val bmp = runCatching { BitmapFactory.decodeByteArray(data, 0, data.size) }.getOrNull() ?: return null
        memory.put(relative, bmp)
        return bmp
    }

    private fun isImageData(d: ByteArray): Boolean {
        val png = d.size > 4 && d[0] == 0x89.toByte() && d[1] == 0x50.toByte() && d[2] == 0x4E.toByte()
        val jpg = d.size > 3 && d[0] == 0xFF.toByte() && d[1] == 0xD8.toByte()
        val webp = d.size > 12 && String(d, 0, 4, Charsets.US_ASCII) == "RIFF" && String(d, 8, 4, Charsets.US_ASCII) == "WEBP"
        return png || jpg || webp
    }

    fun clearCache() {
        root.listFiles()?.forEach { runCatching { it.delete() } }
        memory.evictAll()
        refresh()
    }

    fun refresh() {
        _cachedBytes.value = root.listFiles()?.filter { it.isFile }?.sumOf { it.length() } ?: 0L
    }
}