package com.nihonlist.app.data

import android.content.Context
import com.nihonlist.app.data.db.AppDatabase
import com.nihonlist.app.data.db.AppMetaEntity
import com.nihonlist.app.data.db.GrammarCollectionEntity
import com.nihonlist.app.data.db.GrammarPointEntity
import com.nihonlist.app.data.db.VocabCollectionEntity
import com.nihonlist.app.data.db.VocabWordEntity
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.withContext
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

/** 语法库固定标签与存储入口（对应 iOS Models/GrammarModels.swift 的 GrammarStore）。 */
object GrammarStore {
    const val UNLEVELED_TAG = "未分级"
    const val ALL_LEVEL_TAG = "全部"

    fun levelTitle(level: String): String = if (level == UNLEVELED_TAG) "其他语法" else "JLPT $level"
}

/**
 * 内置内容仓库（对应 iOS 的 VocabStore + GrammarStore）。
 *
 * 数据来源：
 *  - 标准词库 / 标准语法库：首次启动由 assets/data 下的 JSON 资源导入 Room（vocab_words / grammar_points / *_collections），
 *    之后从 Room 读取，是 Android 端的结构化内容来源；
 *  - 扩展词库 / 扩展语法库：体量大（50,672 词 / 3,319 条），按需从 assets JSON 解析进内存，不落 Room；
 *  - 扩展库的未分级词条按来源标签（lvbaoshu / baibaoshu / 考研 / 高考）派生为命名词书，与 iOS 一致。
 */
class ContentRepository(private val context: Context, private val db: AppDatabase) {
    private val json = Json { ignoreUnknownKeys = true; isLenient = true; encodeDefaults = false }
    private val contentDao = db.contentDao()
    private val metaDao = db.metaDao()

    data class VocabData(
        val words: List<VocabWord>,
        val byId: Map<String, VocabWord>,
        val byLevel: Map<JLPTLevel, List<VocabWord>>,
        val collections: List<VocabCollection>,
        val collectionCounts: Map<String, Int>,
    )

    data class GrammarData(
        val items: List<GrammarPoint>,
        val byId: Map<String, GrammarPoint>,
        val collections: List<GrammarCollection>,
        val collectionCounts: Map<String, Int>,
    )

    private val vocabCache = HashMap<VocabLibrary, VocabData>()
    private val grammarCache = HashMap<GrammarLibrary, GrammarData>()
    private var spellingBankCache: List<SpellingBankItem>? = null

    @Volatile
    var activeVocabLibrary: VocabLibrary = VocabLibrary.STANDARD
        private set

    @Volatile
    var activeGrammarLibrary: GrammarLibrary = GrammarLibrary.STANDARD
        private set

    private val _vocabDataVersion = MutableStateFlow(0)

    /** 每次词库/语法库切换或扩展库加载完成时自增，供界面重组读取最新内容。 */
    val vocabDataVersion: StateFlow<Int> = _vocabDataVersion.asStateFlow()

    private val _ready = MutableStateFlow(false)
    val ready: StateFlow<Boolean> = _ready.asStateFlow()

    fun selectVocabLibrary(library: VocabLibrary) { activeVocabLibrary = library }
    fun selectGrammarLibrary(library: GrammarLibrary) { activeGrammarLibrary = library }

    // -----------------------------------------------------------------------
    // 初始化与导入
    // -----------------------------------------------------------------------

    suspend fun initialize() = withContext(Dispatchers.IO) {
        if (metaDao.get(KEY_CONTENT_VERSION) != CONTENT_VERSION) {
            importStandardContent()
        }
        if (!vocabCache.containsKey(VocabLibrary.STANDARD)) vocabCache[VocabLibrary.STANDARD] = loadVocabFromRoom()
        if (!grammarCache.containsKey(GrammarLibrary.STANDARD)) grammarCache[GrammarLibrary.STANDARD] = loadGrammarFromRoom()
        _vocabDataVersion.value++
        _ready.value = true
    }

    /** 按需确保某个库已加载（扩展库首次选中时解析 assets JSON）。 */
    suspend fun ensureVocab(library: VocabLibrary): VocabData = withContext(Dispatchers.IO) {
        vocabCache[library] ?: loadVocabFromAsset(library).also {
            vocabCache[library] = it
            _vocabDataVersion.value++
        }
    }

    suspend fun ensureGrammar(library: GrammarLibrary): GrammarData = withContext(Dispatchers.IO) {
        grammarCache[library] ?: loadGrammarFromAsset(library).also {
            grammarCache[library] = it
            _vocabDataVersion.value++
        }
    }

    /** 把标准词库与标准语法库导入 Room（对应 iOS 从 bundle 读取 vocab.json / grammar.json 的加载阶段）。 */
    private suspend fun importStandardContent() {
        val vocabFile = readAsset<VocabFile>("data/vocab.json")
        contentDao.clearWords()
        contentDao.clearVocabCollections()
        contentDao.insertWords(vocabFile.words.map { it.toEntity(VocabLibrary.STANDARD) })
        val vocabCollections = readAsset<VocabCollectionFile>("data/vocab_collections.json").collections
        contentDao.insertWordCollections(vocabCollections.map { it.toEntity(VocabLibrary.STANDARD) })

        val grammarFile = readAsset<GrammarFile>("data/grammar.json")
        contentDao.clearGrammarPoints()
        contentDao.clearGrammarCollections()
        contentDao.insertGrammarPoints(grammarFile.items.map { it.toEntity(GrammarLibrary.STANDARD) })
        contentDao.insertGrammarCollections(grammarFile.collections.map { it.toEntity(GrammarLibrary.STANDARD) })
        metaDao.put(AppMetaEntity(KEY_CONTENT_VERSION, CONTENT_VERSION))
    }

    private suspend fun loadVocabFromRoom(): VocabData {
        val lib = VocabLibrary.STANDARD
        val words = contentDao.vocabWords(lib.name).map { it.toModel() }
        val collections = contentDao.vocabCollections(lib.name).map { it.toModel() }
        return buildVocabData(words, collections, lib)
    }

    private suspend fun loadGrammarFromRoom(): GrammarData {
        val lib = GrammarLibrary.STANDARD
        val items = contentDao.grammarPoints(lib.name).map { it.toModel() }
        val collections = contentDao.grammarCollections(lib.name).map { it.toModel() }
        return buildGrammarData(items, collections, lib)
    }

    private fun loadVocabFromAsset(library: VocabLibrary): VocabData {
        val file = readAsset<VocabFile>("data/${library.vocabResource}.json")
        var collections = readAsset<VocabCollectionFile>("data/${library.collectionsResource}.json").collections
        if (library == VocabLibrary.EXTENDED) {
            collections = derivedVocabBooks(file.words) + collections
        }
        return buildVocabData(file.words, collections, library)
    }

    private fun loadGrammarFromAsset(library: GrammarLibrary): GrammarData {
        val file = readAsset<GrammarFile>("data/${library.grammarResource}.json")
        val items = file.items.map { if (it.level.isEmpty()) it.copy(level = GrammarStore.UNLEVELED_TAG) else it }
        var collections = file.collections
        if (library == GrammarLibrary.EXTENDED) collections = derivedGrammarBooks(items) + collections
        return buildGrammarData(items, collections, library)
    }

    private fun buildVocabData(words: List<VocabWord>, collections: List<VocabCollection>, library: VocabLibrary): VocabData {
        val byId = HashMap<String, VocabWord>(words.size * 2)
        val byLevel = HashMap<JLPTLevel, MutableList<VocabWord>>()
        for (w in words) {
            byId.putIfAbsent(w.id, w)
            val level = JLPTLevel.fromRaw(w.l) ?: JLPTLevel.UNLEVELED
            byLevel.getOrPut(level) { ArrayList() }.add(w)
        }
        val counts = HashMap<String, Int>()
        for (c in collections) {
            var count = 0
            val seen = HashSet<String>()
            for (id in c.ids) if (byId.containsKey(id) && seen.add(id)) count++
            counts[c.id] = count
        }
        return VocabData(words, byId, byLevel, collections, counts)
    }

    private fun buildGrammarData(items: List<GrammarPoint>, collections: List<GrammarCollection>, library: GrammarLibrary): GrammarData {
        val byId = HashMap<String, GrammarPoint>(items.size * 2)
        for (item in items) byId.putIfAbsent(item.id, item)
        val counts = HashMap<String, Int>()
        for (c in collections) {
            var count = 0
            val seen = HashSet<String>()
            for (id in c.ids) if (byId.containsKey(id) && seen.add(id)) count++
            counts[c.id] = count
        }
        return GrammarData(items, byId, collections, counts)
    }

    /** 扩展词库：未分级且带来源标签的词条派生为命名词书（与 iOS VocabStore.derivedBookCollections 一致）。 */
    private fun derivedVocabBooks(words: List<VocabWord>): List<VocabCollection> {
        fun hasTag(w: VocabWord, tag: String) = w.t?.contains(tag) == true
        val books = listOf(
            VocabCollection("book:lvbaoshu", "绿宝书词汇", "扩展词书 · 绿宝书", words.filter { hasTag(it, "lvbaoshu") }.map { it.id }),
            VocabCollection("book:baibaoshu", "白宝书词汇", "扩展词书 · 白宝书（考研）", words.filter { hasTag(it, "baibaoshu") }.map { it.id }),
            VocabCollection("book:kaoyan", "考研词汇", "扩展词书 · 考研", words.filter { hasTag(it, "考研") }.map { it.id }),
            VocabCollection("book:gaokao", "高考词汇", "扩展词书 · 高考", words.filter { hasTag(it, "高考") }.map { it.id }),
            VocabCollection("book:other", "其他扩展词汇", "扩展词书 · 未归类", words.filter { it.l.isEmpty() && it.t.isNullOrEmpty() }.map { it.id }),
        )
        return books.filter { it.ids.isNotEmpty() }
    }

    /** 扩展语法库：未标级别、带 lvbaoshu 来源的条目归入「绿宝书语法」，其余未归类条目并入「其他扩展语法」。 */
    private fun derivedGrammarBooks(items: List<GrammarPoint>): List<GrammarCollection> {
        val green = items.filter { it.t?.contains("lvbaoshu") == true }.map { it.id }
        val other = items.filter { it.level == GrammarStore.UNLEVELED_TAG && it.t.isNullOrEmpty() }.map { it.id }
        return listOf(
            GrammarCollection("book:lvbaoshu", "绿宝书语法", "扩展词书 · 绿宝书", green),
            GrammarCollection("book:other", "其他扩展语法", "扩展词书 · 未归类", other),
        ).filter { it.ids.isNotEmpty() }
    }

    // -----------------------------------------------------------------------
    // 词汇查询（对应当前 / 指定词库）
    // -----------------------------------------------------------------------

    fun vocab(library: VocabLibrary = activeVocabLibrary): VocabData = vocabCache[library] ?: VocabData(emptyList(), emptyMap(), emptyMap(), emptyList(), emptyMap())

    fun grammar(library: GrammarLibrary = activeGrammarLibrary): GrammarData = grammarCache[library] ?: GrammarData(emptyList(), emptyMap(), emptyList(), emptyMap())

    fun words(level: JLPTLevel, library: VocabLibrary = activeVocabLibrary): List<VocabWord> = vocab(library).byLevel[level] ?: emptyList()

    fun wordCount(level: JLPTLevel, library: VocabLibrary = activeVocabLibrary): Int = words(level, library).size

    fun word(id: String): VocabWord? = vocab().byId[id]

    /** 跨标准 / 扩展两套词库查找单词（生词本、搜索、词典等场景）。 */
    fun wordInAnyLibrary(id: String): VocabWord? {
        vocabCache[activeVocabLibrary]?.byId?.get(id)?.let { return it }
        for (lib in VocabLibrary.entries) vocabCache[lib]?.byId?.get(id)?.let { return it }
        return null
    }

    fun libraryOfWord(id: String): VocabLibrary? =
        VocabLibrary.entries.firstOrNull { vocabCache[it]?.byId?.containsKey(id) == true }

    fun collections(library: VocabLibrary = activeVocabLibrary): List<VocabCollection> = vocab(library).collections

    fun collection(id: String, library: VocabLibrary = activeVocabLibrary): VocabCollection? = collections(library).firstOrNull { it.id == id }

    fun wordsInCollection(collection: VocabCollection, library: VocabLibrary = activeVocabLibrary): List<VocabWord> {
        val byId = vocab(library).byId
        val seen = HashSet<String>()
        return collection.ids.mapNotNull { id -> if (seen.add(id)) byId[id] else null }
    }

    fun wordCountInCollection(collection: VocabCollection, library: VocabLibrary = activeVocabLibrary): Int = vocab(library).collectionCounts[collection.id] ?: 0

    // -----------------------------------------------------------------------
    // 语法查询
    // -----------------------------------------------------------------------

    fun points(level: String, library: GrammarLibrary = activeGrammarLibrary): List<GrammarPoint> = grammar(library).items.filter { it.level == level }

    fun pointCount(level: String, library: GrammarLibrary = activeGrammarLibrary): Int = points(level, library).size

    fun point(id: String): GrammarPoint? = grammar().byId[id]

    fun pointInAnyLibrary(id: String): GrammarPoint? {
        grammarCache[activeGrammarLibrary]?.byId?.get(id)?.let { return it }
        for (lib in GrammarLibrary.entries) grammarCache[lib]?.byId?.get(id)?.let { return it }
        return null
    }

    fun grammarCollections(library: GrammarLibrary = activeGrammarLibrary): List<GrammarCollection> = grammar(library).collections

    fun grammarCollection(id: String, library: GrammarLibrary = activeGrammarLibrary): GrammarCollection? = grammarCollections(library).firstOrNull { it.id == id }

    fun pointsInCollection(collection: GrammarCollection, library: GrammarLibrary = activeGrammarLibrary): List<GrammarPoint> {
        val byId = grammar(library).byId
        val seen = HashSet<String>()
        return collection.ids.mapNotNull { id -> if (seen.add(id)) byId[id] else null }
    }

    fun pointCountInCollection(collection: GrammarCollection, library: GrammarLibrary = activeGrammarLibrary): Int = grammar(library).collectionCounts[collection.id] ?: 0

    fun allPointsAcrossLibraries(): List<GrammarPoint> = GrammarLibrary.entries.flatMap { grammarCache[it]?.items ?: emptyList() }

    // -----------------------------------------------------------------------
    // 语法拼词题库、假名笔顺
    // -----------------------------------------------------------------------

    suspend fun spellingBank(): List<SpellingBankItem> = withContext(Dispatchers.IO) {
        spellingBankCache ?: readAsset<SpellingBankFile>("data/grammar_spelling_bank.json").items.also { spellingBankCache = it }
    }

    suspend fun kanaStrokes(): Map<String, List<String>> = withContext(Dispatchers.IO) {
        try {
            json.decodeFromString<Map<String, List<String>>>(readAssetText("data/kana_strokes.json"))
        } catch (_: Exception) {
            emptyMap()
        }
    }

    suspend fun examIndex(): List<ExamIndexEntry> = withContext(Dispatchers.IO) {
        try {
            val map = json.decodeFromString<Map<String, ExamIndexEntry>>(readAssetText("data/exams_index.json"))
            map.mapNotNull { (key, v) -> if (v.isValid) v.also { it.key = key } else null }
                .sortedWith(compareBy<ExamIndexEntry> { levelRank(it.tag) }.thenBy { it.title })
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun levelRank(tag: String?): Int = listOf("N1", "N2", "N3", "N4", "N5").indexOf(tag).let { if (it < 0) 99 else it }

    // -----------------------------------------------------------------------
    // 工具
    // -----------------------------------------------------------------------

    private fun readAssetText(path: String): String =
        context.assets.open(path).bufferedReader(Charsets.UTF_8).use { it.readText() }

    private inline fun <reified T> readAsset(path: String): T = json.decodeFromString(readAssetText(path))

    private fun VocabWord.toEntity(library: VocabLibrary) = VocabWordEntity(
        id = id, library = library.name, w = w, k = k, m = m, l = l, a = a, p = p, n = n, f = f,
        tJson = t?.let { json.encodeToString(it) },
        sJson = s?.let { json.encodeToString(it) },
        o = o, fr = fr,
    )

    private fun VocabWordEntity.toModel(): VocabWord = VocabWord(
        id = id, w = w, k = k, m = m, l = l, a = a, p = p, n = n, f = f,
        t = tJson?.let { runCatching { json.decodeFromString<List<String>>(it) }.getOrNull() },
        s = sJson?.let { runCatching { json.decodeFromString<List<Sentence>>(it) }.getOrNull() },
        o = o, fr = fr,
    )

    private fun VocabCollection.toEntity(library: VocabLibrary) = VocabCollectionEntity(id, library.name, name, note, json.encodeToString(ids))

    private fun VocabCollectionEntity.toModel(): VocabCollection =
        VocabCollection(id, name, note, runCatching { json.decodeFromString<List<String>>(idsJson) }.getOrDefault(emptyList()))

    private fun GrammarPoint.toEntity(library: GrammarLibrary) = GrammarPointEntity(
        id = id, library = library.name, pattern = pattern, level = level, kana = kana, category = category,
        meaning = meaning, basis = basis,
        similarJson = json.encodeToString(similar),
        sensesJson = json.encodeToString(senses),
        comparisonsJson = json.encodeToString(comparisons),
        tJson = t?.let { json.encodeToString(it) },
    )

    private fun GrammarPointEntity.toModel(): GrammarPoint = GrammarPoint(
        id = id, pattern = pattern, level = level, kana = kana, category = category, meaning = meaning, basis = basis,
        similar = runCatching { json.decodeFromString<List<String>>(similarJson ?: "[]") }.getOrDefault(emptyList()),
        senses = runCatching { json.decodeFromString<List<GrammarSense>>(sensesJson ?: "[]") }.getOrDefault(emptyList()),
        comparisons = runCatching { json.decodeFromString<List<GrammarComparison>>(comparisonsJson ?: "[]") }.getOrDefault(emptyList()),
        t = tJson?.let { runCatching { json.decodeFromString<List<String>>(it) }.getOrNull() },
    )

    private fun GrammarCollection.toEntity(library: GrammarLibrary) = GrammarCollectionEntity(id, library.name, name, note, json.encodeToString(ids))

    private fun GrammarCollectionEntity.toModel(): GrammarCollection =
        GrammarCollection(id, name, note, runCatching { json.decodeFromString<List<String>>(idsJson) }.getOrDefault(emptyList()))

    companion object {
        private const val KEY_CONTENT_VERSION = "content.version"
        private const val CONTENT_VERSION = "1"
    }
}