package com.nihonlist.app

import android.content.Context
import androidx.room.withTransaction
import com.nihonlist.app.data.AIExplanation
import com.nihonlist.app.data.ContentRepository
import com.nihonlist.app.data.GrammarLibrary
import com.nihonlist.app.data.GrammarPlanProgress
import com.nihonlist.app.data.GrammarPoint
import com.nihonlist.app.data.GrammarState
import com.nihonlist.app.data.GrammarTask
import com.nihonlist.app.data.JLPTLevel
import com.nihonlist.app.data.PlanConfig
import com.nihonlist.app.data.PlanProgress
import com.nihonlist.app.data.PlanSourceOption
import com.nihonlist.app.data.PlanSubject
import com.nihonlist.app.data.QuizBucket
import com.nihonlist.app.data.SentenceAnalysisRecord
import com.nihonlist.app.data.SortMode
import com.nihonlist.app.data.StudyDayRecord
import com.nihonlist.app.data.StudySession
import com.nihonlist.app.data.StudyTask
import com.nihonlist.app.data.TaskKind
import com.nihonlist.app.data.TodayPlanModule
import com.nihonlist.app.data.TodayPlanSummary
import com.nihonlist.app.data.UserNote
import com.nihonlist.app.data.VocabLibrary
import com.nihonlist.app.data.VocabWord
import com.nihonlist.app.data.WordState
import com.nihonlist.app.data.WrongBookEntry
import com.nihonlist.app.data.db.AIExplanationEntity
import com.nihonlist.app.data.db.AppDatabase
import com.nihonlist.app.data.db.AppMetaEntity
import com.nihonlist.app.data.db.ExamRecordEntity
import com.nihonlist.app.data.db.GrammarPlanEntity
import com.nihonlist.app.data.db.GrammarStateEntity
import com.nihonlist.app.data.db.NoteEntity
import com.nihonlist.app.data.db.QuizBucketEntity
import com.nihonlist.app.data.db.SentenceAnalysisEntity
import com.nihonlist.app.data.db.StudyDayEntity
import com.nihonlist.app.data.db.StudySessionEntity
import com.nihonlist.app.data.db.WordPlanEntity
import com.nihonlist.app.data.db.WordStateEntity
import com.nihonlist.app.data.db.WrongBookEntity
import com.nihonlist.app.data.prefs.AppSettings
import com.nihonlist.app.data.prefs.SettingsStore
import com.nihonlist.app.domain.PlanScheduler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.time.LocalDate

data class AppState(
    val ready: Boolean = false,
    val setupSkipped: Boolean = false,
    val wordStates: Map<String, WordState> = emptyMap(),
    val grammarStates: Map<String, GrammarState> = emptyMap(),
    val wordPlans: Map<String, PlanProgress> = emptyMap(),
    val grammarPlans: Map<String, GrammarPlanProgress> = emptyMap(),
    val wordLastKey: String? = null,
    val grammarLastKey: String? = null,
    val studyLog: Map<String, StudyDayRecord> = emptyMap(),
    val quizBuckets: Map<String, QuizBucket> = emptyMap(),
    val studySessions: List<StudySession> = emptyList(),
    val wrongBook: List<WrongBookEntry> = emptyList(),
    val notes: Map<String, UserNote> = emptyMap(),
    val sentenceAnalyses: Map<String, SentenceAnalysisRecord> = emptyMap(),
    val aiExplanations: Map<String, AIExplanation> = emptyMap(),
    val examRecords: List<com.nihonlist.app.data.ExamRecord> = emptyList(),
)

/** 瞬时 UI 状态（不持久化）：当前查看的天、选中任务、Toast。 */
data class UiState(
    val wordViewDay: Int = 1,
    val wordSelectedTaskId: String? = null,
    val grammarViewDay: Int = 1,
    val grammarSelectedTaskId: String? = null,
    val toast: String? = null,
    val toastSeq: Long = 0L,
)

/**
 * 应用状态仓库（移植自 iOS Models/AppStore.swift）：StateFlow 驱动 UI，写入同步落 Room / DataStore。
 */
class AppStore(
    private val context: Context,
    private val db: AppDatabase,
    private val prefs: SettingsStore,
    val content: ContentRepository,
) {
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    private val _state = MutableStateFlow(AppState())
    val state: StateFlow<AppState> = _state.asStateFlow()

    private val _ui = MutableStateFlow(UiState())
    val ui: StateFlow<UiState> = _ui.asStateFlow()

    private val _settings = MutableStateFlow(AppSettings())
    val settings: StateFlow<AppSettings> = _settings.asStateFlow()

    @Volatile
    var currentSettings: AppSettings = AppSettings()
        private set

    private val _contentVersion = MutableStateFlow(0)
    val contentVersion: StateFlow<Int> = _contentVersion.asStateFlow()

    init {
        scope.launch {
            prefs.settings.collect { s ->
                currentSettings = s
                _settings.value = s
                content.selectVocabLibrary(s.vocabLibrary)
                content.selectGrammarLibrary(s.grammarLibrary)
            }
        }
    }

    // -----------------------------------------------------------------------
    // 初始化
    // -----------------------------------------------------------------------

    suspend fun initialize() {
        content.initialize()
        val meta = db.metaDao()
        val dao = db.planDao()
        val states = db.wordStateDao().all().associate { it.wordId to WordState(it.hardness, it.starredAt, it.meaningOverride) }
        val gStates = db.grammarStateDao().all().associate { it.pointId to GrammarState(it.mastered, it.starred, it.starredAt, it.hardness, it.meaningOverride) }
        val wordPlans = dao.wordPlans().associate { it.planKey to it.toModel() }
        val grammarPlans = dao.grammarPlans().associate { it.planKey to it.toModel() }
        val log = db.studyDayDao().all().associate { it.dayKey to it.toRecord() }
        val buckets = db.miscDao().quizBuckets().associate { it.bucketKey to QuizBucket(it.correct, it.total) }
        val sessions = db.miscDao().sessions().map { StudySession(it.id, it.startedAt, it.endedAt, it.durationSeconds, it.kind) }
        val wrong = db.miscDao().wrongBook().mapNotNull { runCatching { json.decodeFromString<WrongBookEntry>(it.payloadJson) }.getOrNull() }
        val notes = db.miscDao().notes().mapNotNull { runCatching { it.noteKey to json.decodeFromString<UserNote>(it.payloadJson) }.getOrNull() }.toMap()
        val ai = db.miscDao().aiExplanations().associate { it.cacheKey to AIExplanation(it.content, it.provider, it.model, it.createdAt, it.updatedAt) }
        val analyses = db.miscDao().sentenceAnalyses().associate { it.sentence to SentenceAnalysisRecord(it.sentence, it.reference, it.result, it.createdAt, it.updatedAt) }
        val exams = db.miscDao().examRecords().mapNotNull { runCatching { json.decodeFromString<com.nihonlist.app.data.ExamRecord>(it.payloadJson) }.getOrNull() }
        val lastKey = meta.get(KEY_WORD_LAST)?.takeIf { wordPlans.containsKey(it) }
        val gLastKey = meta.get(KEY_GRAMMAR_LAST)?.takeIf { grammarPlans.containsKey(it) }
        val skipped = meta.get(KEY_SETUP_SKIPPED) == "1"

        lastKey?.let { content.selectVocabLibrary(PlanScheduler.libraryForPlanKey(it)) }
        gLastKey?.let { content.selectGrammarLibrary(PlanScheduler.grammarLibraryForPlanKey(it)) }
        content.ensureVocab(content.activeVocabLibrary)
        content.ensureGrammar(content.activeGrammarLibrary)

        _state.value = AppState(
            ready = true, setupSkipped = skipped, wordStates = states, grammarStates = gStates,
            wordPlans = wordPlans, grammarPlans = grammarPlans, wordLastKey = lastKey, grammarLastKey = gLastKey,
            studyLog = log, quizBuckets = buckets, studySessions = sessions, wrongBook = wrong,
            notes = notes, sentenceAnalyses = analyses, aiExplanations = ai, examRecords = exams,
        )
        val p = plan
        val gp = grammarPlan
        _ui.update {
            it.copy(
                wordViewDay = p?.let { pp -> it.wordViewDay.coerceIn(1, maxOf(1, PlanScheduler.maxDay(pp))) } ?: 1,
                grammarViewDay = gp?.let { pp -> it.grammarViewDay.coerceIn(1, maxOf(1, PlanScheduler.grammarMaxDay(pp))) } ?: 1,
            )
        }
        _contentVersion.value = content.vocabDataVersion.value

        // 后台预加载扩展词库 / 扩展语法库（供计划库与全局搜索使用）
        scope.launch(Dispatchers.IO) {
            runCatching { content.ensureVocab(VocabLibrary.EXTENDED); _contentVersion.value = content.vocabDataVersion.value }
            runCatching { content.ensureGrammar(GrammarLibrary.EXTENDED); _contentVersion.value = content.vocabDataVersion.value }
        }
    }

    // -----------------------------------------------------------------------
    // 设置
    // -----------------------------------------------------------------------

    fun updateSettings(transform: (AppSettings) -> AppSettings) {
        scope.launch { prefs.update(transform) }
    }

    suspend fun resetSettings() = prefs.reset()

    // -----------------------------------------------------------------------
    // 便捷访问
    // -----------------------------------------------------------------------

    val activePlanKey: String? get() = state.value.wordLastKey?.takeIf { state.value.wordPlans.containsKey(it) }
    val plan: PlanProgress? get() = activePlanKey?.let { state.value.wordPlans[it] }
    val grammarActiveKey: String? get() = state.value.grammarLastKey?.takeIf { state.value.grammarPlans.containsKey(it) }
    val grammarPlan: GrammarPlanProgress? get() = grammarActiveKey?.let { state.value.grammarPlans[it] }

    val vocabLibrary: VocabLibrary get() = currentSettings.vocabLibrary
    val grammarLibrary: GrammarLibrary get() = currentSettings.grammarLibrary

    fun word(id: String): VocabWord? = content.wordInAnyLibrary(id)

    fun planTitle(config: PlanConfig): String {
        val collectionID = config.collectionID
        if (collectionID != null) {
            content.collection(collectionID, config.library)?.let { return it.name }
        }
        return (JLPTLevel.fromRaw(config.level) ?: JLPTLevel.N5).title
    }

    fun grammarPlanTitle(config: com.nihonlist.app.data.GrammarPlanConfig): String {
        val collectionID = config.collectionID
        if (collectionID != null) {
            content.grammarCollection(collectionID, config.library)?.let { return it.name }
        }
        return if (config.level == com.nihonlist.app.data.GrammarStore.UNLEVELED_TAG) "其他语法" else "语法 ${config.level}"
    }

    fun planSummary(p: PlanProgress): String {
        val count = p.lists.sumOf { it.size }
        return "${planTitle(p.config)} · $count 词 · ${if (p.config.sequential) "正序版" else "乱序版"} · ${p.lists.size} 个词单"
    }

    fun grammarPlanSummary(p: GrammarPlanProgress): String {
        val count = p.lists.sumOf { it.size }
        return "${grammarPlanTitle(p.config)} · $count 条 · ${if (p.config.sequential) "正序版" else "乱序版"} · ${p.lists.size} 组"
    }

    fun showToast(message: String) {
        _ui.update { it.copy(toast = message, toastSeq = it.toastSeq + 1) }
    }

    fun clearToast() { _ui.update { it.copy(toast = null) } }

    // -----------------------------------------------------------------------
    // 单词状态
    // -----------------------------------------------------------------------

    fun wordState(id: String): WordState = state.value.wordStates[id] ?: WordState()

    fun hardness(id: String): Int = wordState(id).hardness

    fun meaning(word: VocabWord): String = wordState(word.id).meaningOverride?.takeIf { it.isNotEmpty() } ?: word.m

    fun isStarred(id: String): Boolean = wordState(id).starredAt != null

    fun starredWordIDs(): List<String> =
        state.value.wordStates.filter { it.value.starredAt != null }.entries.sortedByDescending { it.value.starredAt }.map { it.key }

    suspend fun putWordState(id: String, ws: WordState) {
        _state.update { s ->
            val next = s.wordStates.toMutableMap()
            if (ws == WordState()) next.remove(id) else next[id] = ws
            s.copy(wordStates = next)
        }
        if (ws == WordState()) {
            db.wordStateDao().upsert(WordStateEntity(id, 0, null, null))
        } else {
            db.wordStateDao().upsert(WordStateEntity(id, ws.hardness, ws.starredAt, ws.meaningOverride))
        }
    }

    suspend fun toggleStar(wordId: String) {
        val cur = wordState(wordId)
        val next = if (cur.starredAt != null) cur.copy(starredAt = null, meaningOverride = null) else cur.copy(starredAt = System.currentTimeMillis())
        putWordState(wordId, next)
    }

    suspend fun setWordMeaning(word: VocabWord, text: String) {
        val trimmed = text.trim()
        val cur = wordState(word.id)
        val base = content.wordInAnyLibrary(word.id)?.m ?: word.m
        val next = if (trimmed.isEmpty() || trimmed == base) cur.copy(meaningOverride = null) else cur.copy(meaningOverride = trimmed)
        putWordState(word.id, next)
    }

    suspend fun addHardness(wordId: String) = adjustHardness(wordId, 1)

    suspend fun adjustHardness(wordId: String, delta: Int) {
        if (delta == 0) return
        val cur = wordState(wordId)
        putWordState(wordId, cur.copy(hardness = maxOf(0, cur.hardness + delta)))
    }

    suspend fun clearHardness(listIndex: Int) {
        val p = plan ?: return
        val ids = p.lists.getOrNull(listIndex) ?: return
        for (id in ids) {
            val s = state.value.wordStates[id] ?: continue
            putWordState(id, s.copy(hardness = 0))
        }
    }

    // -----------------------------------------------------------------------
    // 已掌握列表
    // -----------------------------------------------------------------------

    fun knownIDs(listIndex: Int): List<String> = plan?.known?.get(listIndex.toString()) ?: emptyList()

    fun knownWords(listIndex: Int): List<VocabWord> = knownIDs(listIndex).mapNotNull { word(it) }

    fun knownWordIDs(): Set<String> = plan?.known?.values?.flatten()?.toSet() ?: emptySet()

    fun knownListIndex(wordID: String): Int? = plan?.known?.entries?.firstOrNull { it.value.contains(wordID) }?.key?.toIntOrNull()

    suspend fun markKnown(wordID: String, listIndex: Int) {
        val p = plan ?: return
        val arr = (p.known[listIndex.toString()] ?: emptyList()).filter { it != wordID }.toMutableList()
        arr.add(0, wordID)
        saveWordPlan(p.copy(known = p.known + (listIndex.toString() to arr)))
        val ws = state.value.wordStates[wordID]
        if (ws != null && ws.starredAt != null) putWordState(wordID, ws.copy(starredAt = null, meaningOverride = null))
    }

    suspend fun restoreKnown(wordID: String, listIndex: Int) {
        val p = plan ?: return
        val arr = (p.known[listIndex.toString()] ?: emptyList()).filter { it != wordID }
        saveWordPlan(p.copy(known = p.known + (listIndex.toString() to arr)))
    }

    suspend fun cancelKnown(wordID: String) {
        val idx = knownListIndex(wordID) ?: return
        restoreKnown(wordID, idx)
    }

    // -----------------------------------------------------------------------
    // 单词计划
    // -----------------------------------------------------------------------

    private suspend fun saveWordPlan(p: PlanProgress, makeActive: Boolean = false) {
        val key = PlanScheduler.wordPlanKey(p.config)
        _state.update { s ->
            val plans = s.wordPlans + (key to p)
            s.copy(wordPlans = plans, wordLastKey = if (makeActive) key else s.wordLastKey)
        }
        db.planDao().upsertWordPlan(p.toEntity(key))
        if (makeActive) db.metaDao().put(AppMetaEntity(KEY_WORD_LAST, key))
    }

    private suspend fun saveGrammarPlan(p: GrammarPlanProgress, makeActive: Boolean = false) {
        val key = PlanScheduler.grammarPlanKey(p.config)
        _state.update { s ->
            val plans = s.grammarPlans + (key to p)
            s.copy(grammarPlans = plans, grammarLastKey = if (makeActive) key else s.grammarLastKey)
        }
        db.planDao().upsertGrammarPlan(p.toEntity(key))
        if (makeActive) db.metaDao().put(AppMetaEntity(KEY_GRAMMAR_LAST, key))
    }

    suspend fun startPlan(
        level: JLPTLevel, totalLists: Int, sequential: Boolean,
        reviewOffsets: List<Int>? = null, library: VocabLibrary? = null,
    ): Boolean {
        val lib = library ?: vocabLibrary
        content.ensureVocab(lib)
        val words = content.words(level, lib)
        val built = PlanScheduler.makeWordPlan(words, level, null, totalLists, sequential, reviewOffsets, lib) ?: return false
        saveWordPlan(built.second, makeActive = true)
        content.selectVocabLibrary(lib)
        updateSettings { it.copy(vocabLibrary = lib, studyMode = com.nihonlist.app.data.StudyMode.WORDS) }
        selectWordTask(null)
        setWordViewDay(1)
        return true
    }

    suspend fun startCollectionPlan(
        collectionID: String, totalLists: Int = 15, sequential: Boolean = false,
        reviewOffsets: List<Int>? = null, library: VocabLibrary? = null,
    ): Boolean {
        val lib = library ?: vocabLibrary
        content.ensureVocab(lib)
        val collection = content.collection(collectionID, lib) ?: return false
        val words = content.wordsInCollection(collection, lib)
        val built = PlanScheduler.makeWordPlan(words, JLPTLevel.N5, collectionID, totalLists, sequential, reviewOffsets, lib) ?: return false
        saveWordPlan(built.second, makeActive = true)
        content.selectVocabLibrary(lib)
        updateSettings { it.copy(vocabLibrary = lib, studyMode = com.nihonlist.app.data.StudyMode.WORDS) }
        selectWordTask(null)
        setWordViewDay(1)
        return true
    }

    suspend fun startGrammarPlan(
        level: String, totalLists: Int, sequential: Boolean,
        reviewOffsets: List<Int>? = null, library: GrammarLibrary? = null,
    ): Boolean {
        val lib = library ?: grammarLibrary
        content.ensureGrammar(lib)
        val points = content.points(level, lib)
        val built = PlanScheduler.makeGrammarPlan(points, level, null, totalLists, sequential, reviewOffsets, lib) ?: return false
        saveGrammarPlan(built.second, makeActive = true)
        content.selectGrammarLibrary(lib)
        updateSettings { it.copy(grammarLibrary = lib) }
        selectGrammarTask(null)
        setGrammarViewDay(1)
        return true
    }

    suspend fun startGrammarCollectionPlan(
        collectionID: String, totalLists: Int = 15, sequential: Boolean = false,
        reviewOffsets: List<Int>? = null, library: GrammarLibrary? = null,
    ): Boolean {
        val lib = library ?: grammarLibrary
        content.ensureGrammar(lib)
        val collection = content.grammarCollection(collectionID, lib) ?: return false
        val points = content.pointsInCollection(collection, lib)
        val built = PlanScheduler.makeGrammarPlan(points, "N5", collectionID, totalLists, sequential, reviewOffsets, lib) ?: return false
        saveGrammarPlan(built.second, makeActive = true)
        content.selectGrammarLibrary(lib)
        updateSettings { it.copy(grammarLibrary = lib) }
        selectGrammarTask(null)
        setGrammarViewDay(1)
        return true
    }

    /** 从统一来源选项创建计划（Setup / 新建计划页共用）。当天已打卡后可选「明天开始」。 */
    suspend fun startPlanFromSource(
        source: PlanSourceOption, totalLists: Int, sequential: Boolean, reviewOffsets: List<Int>?, deferToTomorrow: Boolean = false,
    ): Boolean {
        val ok = when (source.subject) {
            PlanSubject.WORDS -> {
                updateSettings { it.copy(studyMode = com.nihonlist.app.data.StudyMode.WORDS) }
                val lib = VocabLibrary.fromRaw(source.libraryRaw)
                val levelRaw = source.levelRaw
                if (levelRaw != null) {
                    val level = JLPTLevel.fromRaw(levelRaw) ?: return false
                    startPlan(level, totalLists, sequential, reviewOffsets, lib)
                } else {
                    startCollectionPlan(source.collectionId ?: return false, totalLists, sequential, reviewOffsets, lib)
                }
            }
            PlanSubject.GRAMMAR -> {
                val lib = GrammarLibrary.fromRaw(source.libraryRaw)
                val level = source.levelRaw
                if (level != null) startGrammarPlan(level, totalLists, sequential, reviewOffsets, lib)
                else startGrammarCollectionPlan(source.collectionId ?: return false, totalLists, sequential, reviewOffsets, lib)
            }
        }
        if (!ok || !deferToTomorrow) return ok
        val tomorrow = dayKey(LocalDate.now().plusDays(1))
        if (source.subject == PlanSubject.WORDS) plan?.let { saveWordPlan(it.copy(startDate = tomorrow)) }
        else grammarPlan?.let { saveGrammarPlan(it.copy(startDate = tomorrow)) }
        setWordViewDay(1)
        return ok
    }

    suspend fun switchWordPlan(key: String, deferToTomorrow: Boolean = false): Boolean {
        val p = state.value.wordPlans[key] ?: return false
        var next = p
        if (deferToTomorrow) next = p.copy(startDate = dayKey(LocalDate.now().plusDays(1)))
        else if (p.startDate != null && p.startDate > dayKey()) next = p.copy(startDate = null)
        saveWordPlan(next, makeActive = true)
        val lib = PlanScheduler.libraryForPlanKey(key)
        content.ensureVocab(lib)
        content.selectVocabLibrary(lib)
        updateSettings { it.copy(vocabLibrary = lib) }
        setWordViewDay(if (deferToTomorrow) 1 else next.currentDay.coerceIn(1, maxOf(1, PlanScheduler.maxDay(next))))
        selectWordTask(null)
        return true
    }

    suspend fun switchGrammarPlan(key: String, deferToTomorrow: Boolean = false) {
        val p = state.value.grammarPlans[key] ?: return
        var next = p
        if (deferToTomorrow) next = p.copy(startDate = dayKey(LocalDate.now().plusDays(1)))
        else if (p.startDate != null && p.startDate > dayKey()) next = p.copy(startDate = null)
        saveGrammarPlan(next, makeActive = true)
        val lib = PlanScheduler.grammarLibraryForPlanKey(key)
        content.ensureGrammar(lib)
        content.selectGrammarLibrary(lib)
        updateSettings { it.copy(grammarLibrary = lib) }
        setGrammarViewDay(if (deferToTomorrow) 1 else next.currentDay.coerceIn(1, maxOf(1, PlanScheduler.grammarMaxDay(next))))
        selectGrammarTask(null)
    }

    suspend fun deleteWordPlan(key: String) {
        if (!state.value.wordPlans.containsKey(key)) return
        val remaining = state.value.wordPlans - key
        var last = state.value.wordLastKey
        if (last == key) {
            val next = remaining.maxByOrNull { it.value.config.createdAt }
            last = next?.key
            if (next != null) {
                val lib = PlanScheduler.libraryForPlanKey(next.key)
                content.selectVocabLibrary(lib)
                updateSettings { it.copy(vocabLibrary = lib) }
                setWordViewDay(next.value.currentDay.coerceIn(1, maxOf(1, PlanScheduler.maxDay(next.value))))
            } else {
                setWordViewDay(1)
            }
            selectWordTask(null)
        }
        _state.update { it.copy(wordPlans = remaining, wordLastKey = last) }
        db.planDao().deleteWordPlan(key)
        if (last == null) db.metaDao().put(AppMetaEntity(KEY_WORD_LAST, "")) else if (last != key) db.metaDao().put(AppMetaEntity(KEY_WORD_LAST, last))
    }

    suspend fun deleteGrammarPlan(key: String) {
        if (!state.value.grammarPlans.containsKey(key)) return
        val remaining = state.value.grammarPlans - key
        var last = state.value.grammarLastKey
        if (last == key) {
            val next = remaining.maxByOrNull { it.value.config.createdAt }
            last = next?.key
            if (next != null) {
                val lib = PlanScheduler.grammarLibraryForPlanKey(next.key)
                content.selectGrammarLibrary(lib)
                updateSettings { it.copy(grammarLibrary = lib) }
                setGrammarViewDay(next.value.currentDay.coerceIn(1, maxOf(1, PlanScheduler.grammarMaxDay(next.value))))
            } else {
                setGrammarViewDay(1)
            }
            selectGrammarTask(null)
        }
        _state.update { it.copy(grammarPlans = remaining, grammarLastKey = last) }
        db.planDao().deleteGrammarPlan(key)
        if (last == null) db.metaDao().put(AppMetaEntity(KEY_GRAMMAR_LAST, "")) else if (last != key) db.metaDao().put(AppMetaEntity(KEY_GRAMMAR_LAST, last))
    }

    suspend fun restartCurrentPlan() {
        val p = plan ?: return
        if (p.config.collectionID != null) {
            startCollectionPlan(p.config.collectionID, p.config.totalLists, p.config.sequential, p.config.customReviewOffsets, p.config.library)
        } else {
            startPlan(JLPTLevel.fromRaw(p.config.level) ?: JLPTLevel.N5, p.config.totalLists, p.config.sequential, p.config.customReviewOffsets, p.config.library)
        }
    }

    suspend fun restartGrammarPlan() {
        val p = grammarPlan ?: return
        if (p.config.collectionID != null) {
            startGrammarCollectionPlan(p.config.collectionID, p.config.totalLists, p.config.sequential, p.config.customReviewOffsets, p.config.library)
        } else {
            startGrammarPlan(p.config.level, p.config.totalLists, p.config.sequential, p.config.customReviewOffsets, p.config.library)
        }
    }

    // -----------------------------------------------------------------------
    // 单词学习日与任务
    // -----------------------------------------------------------------------

    fun tasksFor(day: Int): List<StudyTask> = plan?.let { PlanScheduler.tasks(it, day) } ?: emptyList()

    fun grammarTasksFor(day: Int): List<GrammarTask> = grammarPlan?.let { PlanScheduler.grammarTasks(it, day) } ?: emptyList()

    fun currentWordTask(): StudyTask? {
        val list = tasksFor(ui.value.wordViewDay)
        val id = ui.value.wordSelectedTaskId
        return list.firstOrNull { it.id == id } ?: list.firstOrNull()
    }

    fun currentGrammarTask(): GrammarTask? {
        val list = grammarTasksFor(ui.value.grammarViewDay)
        val id = ui.value.grammarSelectedTaskId
        return list.firstOrNull { it.id == id } ?: list.firstOrNull()
    }

    fun isViewingNextWordDay(): Boolean {
        val p = plan ?: return false
        val day = ui.value.wordViewDay
        if (day != p.currentDay || p.currentDay <= 1) return false
        if (!PlanScheduler.dayComplete(p, p.currentDay - 1)) return false
        return (p.dayDone[p.currentDay.toString()] ?: emptyList()).isEmpty()
    }

    fun isViewingNextGrammarDay(): Boolean {
        val p = grammarPlan ?: return false
        val day = ui.value.grammarViewDay
        if (day != p.currentDay || p.currentDay <= 1) return false
        if (!PlanScheduler.grammarDayComplete(p, p.currentDay - 1)) return false
        return (p.dayDone[p.currentDay.toString()] ?: emptyList()).isEmpty()
    }

    fun canGoNextWordDay(): Boolean {
        val p = plan ?: return false
        val day = ui.value.wordViewDay
        if (day < p.currentDay) return true
        return day == p.currentDay && PlanScheduler.dayComplete(p, p.currentDay) && p.currentDay < PlanScheduler.maxDay(p)
    }

    fun canGoNextGrammarDay(): Boolean {
        val p = grammarPlan ?: return false
        val day = ui.value.grammarViewDay
        if (day < p.currentDay) return true
        return day == p.currentDay && PlanScheduler.grammarDayComplete(p, p.currentDay) && p.currentDay < PlanScheduler.grammarMaxDay(p)
    }

    fun setWordViewDay(day: Int) { _ui.update { it.copy(wordViewDay = maxOf(1, day)) } }
    fun setGrammarViewDay(day: Int) { _ui.update { it.copy(grammarViewDay = maxOf(1, day)) } }
    fun selectWordTask(id: String?) { _ui.update { it.copy(wordSelectedTaskId = id) } }
    fun selectGrammarTask(id: String?) { _ui.update { it.copy(grammarSelectedTaskId = id) } }

    suspend fun goNextWordDay() {
        val p = plan ?: return
        val day = ui.value.wordViewDay
        if (day < p.currentDay) { setWordViewDay(day + 1); selectWordTask(null); return }
        if (!canGoNextWordDay()) return
        val np = p.copy(currentDay = p.currentDay + 1)
        saveWordPlan(np)
        setWordViewDay(np.currentDay)
        selectWordTask(null)
    }

    fun goPrevWordDay() {
        val day = ui.value.wordViewDay
        if (day <= 1) return
        setWordViewDay(day - 1)
        selectWordTask(null)
    }

    suspend fun goNextGrammarDay() {
        val p = grammarPlan ?: return
        val day = ui.value.grammarViewDay
        if (day < p.currentDay) { setGrammarViewDay(day + 1); selectGrammarTask(null); return }
        if (!canGoNextGrammarDay()) return
        val np = p.copy(currentDay = p.currentDay + 1)
        saveGrammarPlan(np)
        setGrammarViewDay(np.currentDay)
        selectGrammarTask(null)
    }

    fun goPrevGrammarDay() {
        val day = ui.value.grammarViewDay
        if (day <= 1) return
        setGrammarViewDay(day - 1)
        selectGrammarTask(null)
    }

    fun canJumpWordDay(day: Int): Boolean = plan?.let { day >= 1 && day <= it.currentDay && day <= PlanScheduler.maxDay(it) } ?: false
    fun canJumpGrammarDay(day: Int): Boolean = grammarPlan?.let { day >= 1 && day <= it.currentDay && day <= PlanScheduler.grammarMaxDay(it) } ?: false

    fun jumpWordDay(day: Int) { if (canJumpWordDay(day)) { setWordViewDay(day); selectWordTask(null) } }
    fun jumpGrammarDay(day: Int) { if (canJumpGrammarDay(day)) { setGrammarViewDay(day); selectGrammarTask(null) } }

    suspend fun checkIn(task: StudyTask) {
        var p = plan ?: return
        val day = ui.value.wordViewDay
        val done = (p.dayDone[day.toString()] ?: emptyList()).toMutableList()
        if (task.id !in done) {
            done.add(task.id)
            val count = p.lists.getOrNull(task.listIndex)?.size ?: 0
            recordStudy(task.kind, count)
        }
        p = p.copy(dayDone = p.dayDone + (day.toString() to done))
        saveWordPlan(p)
        val allDone = PlanScheduler.tasks(p, day).all { it.done }
        if (allDone) {
            markWordCheckedIn()
            if (day == PlanScheduler.maxDay(p)) {
                showToast("本日打卡成功，已完成全部学习计划")
            } else if (day == p.currentDay) {
                val np = p.copy(currentDay = p.currentDay + 1)
                saveWordPlan(np)
                setWordViewDay(np.currentDay)
                selectWordTask(null)
                showToast("本日打卡成功")
            } else {
                showToast("本日打卡成功")
            }
        }
        refreshPlanCheckedIn()
    }

    suspend fun grammarCheckIn(task: GrammarTask) {
        var p = grammarPlan ?: return
        val day = ui.value.grammarViewDay
        val done = (p.dayDone[day.toString()] ?: emptyList()).toMutableList()
        if (task.id !in done) {
            done.add(task.id)
            val count = p.lists.getOrNull(task.listIndex)?.size ?: 0
            recordGrammarStudy(task.kind, count)
        }
        p = p.copy(dayDone = p.dayDone + (day.toString() to done))
        saveGrammarPlan(p)
        val allDone = PlanScheduler.grammarTasks(p, day).all { it.done }
        if (allDone) {
            markGrammarCheckedIn()
            if (day == PlanScheduler.grammarMaxDay(p)) {
                showToast("本日打卡成功，已完成全部语法计划")
            } else if (day == p.currentDay) {
                val np = p.copy(currentDay = p.currentDay + 1)
                saveGrammarPlan(np)
                setGrammarViewDay(np.currentDay)
                selectGrammarTask(null)
                showToast("本日打卡成功")
            } else {
                showToast("本日打卡成功")
            }
        }
        refreshPlanCheckedIn()
    }

    // -----------------------------------------------------------------------
    // 排序与视图
    // -----------------------------------------------------------------------

    suspend fun setWordSortMode(mode: SortMode) {
        val p = plan ?: return
        val next = p.copy(sortMode = mode, shuffleSeed = if (mode == SortMode.RANDOM) PlanScheduler.nextShuffleSeed(p.shuffleSeed) else p.shuffleSeed)
        saveWordPlan(next)
    }

    suspend fun setGrammarSortMode(mode: SortMode) {
        val p = grammarPlan ?: return
        val next = p.copy(sortMode = mode, shuffleSeed = if (mode == SortMode.RANDOM) PlanScheduler.nextShuffleSeed(p.shuffleSeed) else p.shuffleSeed)
        saveGrammarPlan(next)
    }

    fun visibleWords(listIndex: Int): List<VocabWord> {
        val p = plan ?: return emptyList()
        return PlanScheduler.visibleWords(p, listIndex, { word(it) }, { hardness(it) })
    }

    fun visibleGrammarPoints(listIndex: Int): List<GrammarPoint> {
        val p = grammarPlan ?: return emptyList()
        return PlanScheduler.visibleGrammarPoints(p, listIndex, { content.pointInAnyLibrary(it) }, { grammarHardness(it) })
    }

    // -----------------------------------------------------------------------
    // 学习记录 / 统计 / 打卡
    // -----------------------------------------------------------------------

    private suspend fun saveStudyDay(key: String, rec: StudyDayRecord) {
        _state.update { it.copy(studyLog = it.studyLog + (key to rec)) }
        db.studyDayDao().upsert(rec.toEntity(key))
    }

    private suspend fun updateTodayRecord(transform: (StudyDayRecord) -> StudyDayRecord) {
        val key = dayKey()
        val rec = state.value.studyLog[key] ?: StudyDayRecord()
        saveStudyDay(key, transform(rec))
    }

    fun record(key: String): StudyDayRecord? = state.value.studyLog[key]

    fun isPlanCheckedIn(rec: StudyDayRecord?): Boolean = rec?.planCheckedIn == true

    private suspend fun recordStudy(kind: TaskKind, wordCount: Int) {
        updateTodayRecord { rec -> if (kind == TaskKind.LEARN) rec.copy(learned = rec.learned + wordCount) else rec.copy(reviewed = rec.reviewed + wordCount) }
    }

    private suspend fun recordGrammarStudy(kind: TaskKind, count: Int) {
        updateTodayRecord { rec -> if (kind == TaskKind.LEARN) rec.copy(grammarLearned = rec.grammarLearned + count) else rec.copy(grammarReviewed = rec.grammarReviewed + count) }
    }

    private suspend fun markWordCheckedIn() {
        val key = dayKey()
        val rec = state.value.studyLog[key] ?: StudyDayRecord()
        val planKey = activePlanKey
        val keys = if (planKey != null && planKey !in rec.wordCheckedPlanKeys) rec.wordCheckedPlanKeys + planKey else rec.wordCheckedPlanKeys
        saveStudyDay(key, rec.copy(wordCheckedIn = true, wordCheckedPlanKeys = keys))
    }

    private suspend fun markGrammarCheckedIn() {
        val key = dayKey()
        val rec = state.value.studyLog[key] ?: StudyDayRecord()
        val planKey = grammarActiveKey
        val keys = if (planKey != null && planKey !in rec.grammarCheckedPlanKeys) rec.grammarCheckedPlanKeys + planKey else rec.grammarCheckedPlanKeys
        saveStudyDay(key, rec.copy(grammarCheckedIn = true, grammarCheckedPlanKeys = keys))
    }

    suspend fun refreshPlanCheckedIn() {
        val key = dayKey()
        val summary = todayPlanSummary()
        val modules = listOfNotNull(summary.word, summary.grammar)
        if (modules.isEmpty()) return
        val rec = state.value.studyLog[key] ?: StudyDayRecord()
        if (modules.all { it.isDone } && !rec.planCheckedIn) saveStudyDay(key, rec.copy(planCheckedIn = true))
    }

    fun hasCheckedInToday(subject: PlanSubject): Boolean {
        val rec = state.value.studyLog[dayKey()] ?: return false
        return if (subject == PlanSubject.WORDS) rec.wordCheckedIn else rec.grammarCheckedIn
    }

    fun isPlanCompletedToday(subject: PlanSubject, key: String): Boolean {
        val rec = state.value.studyLog[dayKey()] ?: return false
        return if (subject == PlanSubject.WORDS) rec.wordCheckedIn && key in rec.wordCheckedPlanKeys
        else rec.grammarCheckedIn && key in rec.grammarCheckedPlanKeys
    }

    fun isPlanDeferred(startDate: String?): Boolean = !startDate.isNullOrEmpty() && startDate > dayKey()

    fun todayPlanSummary(): TodayPlanSummary {
        val rec = state.value.studyLog[dayKey()]
        val wp = plan
        val gp = grammarPlan
        val wordDeferred = isPlanDeferred(wp?.startDate)
        val grammarDeferred = isPlanDeferred(gp?.startDate)
        var word: TodayPlanModule? = null
        if (wp != null && !wordDeferred) {
            val activeKey = activePlanKey
            val checkedForPlan = rec != null && rec.wordCheckedIn && activeKey != null && activeKey in rec.wordCheckedPlanKeys
            word = todayPlanModule(checkedForPlan, wp.currentDay, { d -> PlanScheduler.tasks(wp, d).map { Triple(it.listIndex, it.kind, it.done) } }, { idx -> wp.lists.getOrNull(idx)?.size ?: 0 }, "词")
        }
        var grammar: TodayPlanModule? = null
        if (gp != null && !grammarDeferred) {
            val activeKey = grammarActiveKey
            val checkedForPlan = rec != null && rec.grammarCheckedIn && activeKey != null && activeKey in rec.grammarCheckedPlanKeys
            grammar = todayPlanModule(checkedForPlan, gp.currentDay, { d -> PlanScheduler.grammarTasks(gp, d).map { Triple(it.listIndex, it.kind, it.done) } }, { idx -> gp.lists.getOrNull(idx)?.size ?: 0 }, "条")
        }
        val notice = when {
            wordDeferred && grammarDeferred -> "新计划明天开始"
            wordDeferred -> "单词新计划明天开始"
            grammarDeferred -> "语法新计划明天开始"
            else -> null
        }
        return TodayPlanSummary(word, grammar, rec?.let { isPlanCheckedIn(it) } ?: false, notice, wp != null || gp != null)
    }

    private fun todayPlanModule(
        checkedToday: Boolean, currentDay: Int,
        tasks: (Int) -> List<Triple<Int, TaskKind, Boolean>>,
        itemCount: (Int) -> Int, unit: String,
    ): TodayPlanModule? {
        var day = currentDay
        if (checkedToday) {
            var candidate = currentDay
            while (candidate >= 1) {
                val list = tasks(candidate)
                if (list.isNotEmpty() && list.all { it.third }) { day = candidate; break }
                candidate--
            }
        }
        val list = tasks(day)
        if (list.isEmpty()) return null
        var newItems = 0
        var reviewItems = 0
        for (t in list) {
            val c = itemCount(t.first)
            if (t.second == TaskKind.LEARN) newItems += c else reviewItems += c
        }
        return TodayPlanModule(list.size, list.count { it.third }, newItems, reviewItems, unit)
    }

    suspend fun recordQuizAnswer(wordId: String, correct: Boolean) {
        updateTodayRecord { rec ->
            rec.copy(
                quizTotal = rec.quizTotal + 1, wordQuizTotal = rec.wordQuizTotal + 1,
                quizCorrect = rec.quizCorrect + if (correct) 1 else 0,
                wordQuizCorrect = rec.wordQuizCorrect + if (correct) 1 else 0,
            )
        }
        val level = content.wordInAnyLibrary(wordId)?.l ?: ""
        recordQuizBucket("word", level, correct)
        adjustHardness(wordId, if (correct) -1 else 1)
    }

    suspend fun recordGrammarQuizAnswer(pointID: String, correct: Boolean) {
        updateTodayRecord { rec ->
            rec.copy(
                quizTotal = rec.quizTotal + 1, grammarQuizTotal = rec.grammarQuizTotal + 1,
                quizCorrect = rec.quizCorrect + if (correct) 1 else 0,
                grammarQuizCorrect = rec.grammarQuizCorrect + if (correct) 1 else 0,
            )
        }
        val level = content.pointInAnyLibrary(pointID)?.level ?: ""
        recordQuizBucket("grammar", level, correct)
        updateGrammarState(pointID) { it.copy(hardness = maxOf(0, it.hardness + if (correct) -1 else 1)) }
    }

    private suspend fun recordQuizBucket(kind: String, level: String, correct: Boolean) {
        val normalized = level.trim().ifEmpty { "未分级" }
        val key = "$kind:$normalized"
        val cur = state.value.quizBuckets[key] ?: QuizBucket()
        val next = cur.copy(total = cur.total + 1, correct = cur.correct + if (correct) 1 else 0)
        _state.update { it.copy(quizBuckets = it.quizBuckets + (key to next)) }
        db.miscDao().upsertBucket(QuizBucketEntity(key, next.correct, next.total))
    }

    fun quizBuckets(): Map<String, QuizBucket> = state.value.quizBuckets

    /** 记录学习时长（测试 / 听写 / 拼词会话结束或被切走时调用）。 */
    suspend fun recordSession(startedAt: Long, endedAt: Long, kind: String) {
        val duration = ((endedAt - startedAt) / 1000).toInt()
        if (duration < 5) return
        val session = StudySession("$kind-$startedAt", startedAt, endedAt, duration, kind)
        _state.update { it.copy(studySessions = it.studySessions + session) }
        db.miscDao().upsertSession(StudySessionEntity(session.id, session.startedAt, session.endedAt, session.durationSeconds, session.kind))
    }

    // -----------------------------------------------------------------------
    // 语法状态
    // -----------------------------------------------------------------------

    fun grammarState(id: String): GrammarState = state.value.grammarStates[id] ?: GrammarState()

    fun grammarHardness(id: String): Int = grammarState(id).hardness

    fun grammarMeaning(point: GrammarPoint): String = grammarState(point.id).meaningOverride?.takeIf { it.isNotEmpty() } ?: point.displayMeaning

    private suspend fun putGrammarState(id: String, st: GrammarState) {
        _state.update { s ->
            val next = s.grammarStates.toMutableMap()
            if (st == GrammarState()) next.remove(id) else next[id] = st
            s.copy(grammarStates = next)
        }
        db.grammarStateDao().upsert(GrammarStateEntity(id, st.mastered, st.starred, st.starredAt, st.hardness, st.meaningOverride))
    }

    private suspend fun updateGrammarState(id: String, transform: (GrammarState) -> GrammarState) {
        putGrammarState(id, transform(grammarState(id)))
    }

    suspend fun toggleGrammarMastered(id: String) = updateGrammarState(id) { it.copy(mastered = !it.mastered) }

    suspend fun toggleGrammarStarred(id: String) = updateGrammarState(id) { s ->
        val starred = !s.starred
        s.copy(starred = starred, starredAt = if (starred) System.currentTimeMillis() else null, meaningOverride = if (starred) s.meaningOverride else null)
    }

    suspend fun unstarGrammar(id: String) {
        if (!grammarState(id).starred) return
        updateGrammarState(id) { it.copy(starred = false, starredAt = null, meaningOverride = null) }
    }

    suspend fun setGrammarMeaning(point: GrammarPoint, text: String) {
        val trimmed = text.trim()
        val base = content.pointInAnyLibrary(point.id)?.displayMeaning ?: point.displayMeaning
        updateGrammarState(point.id) { it.copy(meaningOverride = if (trimmed.isEmpty() || trimmed == base) null else trimmed) }
    }

    suspend fun addGrammarHardness(id: String) = updateGrammarState(id) { it.copy(hardness = it.hardness + 1) }

    suspend fun decreaseGrammarHardness(id: String) = updateGrammarState(id) { it.copy(hardness = maxOf(0, it.hardness - 1)) }

    fun starredGrammarIDs(): List<String> =
        state.value.grammarStates.filter { it.value.starred }.entries.sortedWith(compareByDescending<Map.Entry<String, GrammarState>> { it.value.starredAt ?: 0L }.thenBy { it.key }).map { it.key }

    fun masteredGrammarCount(level: String? = null): Int {
        val map = state.value.grammarStates
        if (level != null) return content.points(level).count { map[it.id]?.mastered == true }
        return content.allPointsAcrossLibraries().count { map[it.id]?.mastered == true }
    }

    // -----------------------------------------------------------------------
    // 笔记 / AI 缓存 / 句子解析 / 错题本 / 真题记录
    // -----------------------------------------------------------------------

    fun note(key: String): UserNote? = state.value.notes[key]

    suspend fun saveNote(key: String, note: UserNote) {
        val now = System.currentTimeMillis()
        val next = note.copy(createdAt = if (note.createdAt == 0L) now else note.createdAt, updatedAt = now)
        _state.update { it.copy(notes = it.notes + (key to next)) }
        db.miscDao().upsertNote(NoteEntity(key, json.encodeToString(next), now))
    }

    suspend fun deleteNote(key: String) {
        _state.update { it.copy(notes = it.notes - key) }
        db.miscDao().deleteNote(key)
    }

    fun aiExplanation(key: String): AIExplanation? = state.value.aiExplanations[key]

    suspend fun putAIExplanation(key: String, kind: String, refId: String, content: String, provider: String?, model: String?) {
        val now = System.currentTimeMillis()
        val created = aiExplanation(key)?.createdAt ?: now
        _state.update { it.copy(aiExplanations = it.aiExplanations + (key to AIExplanation(content, provider, model, created, now))) }
        db.miscDao().upsertAI(AIExplanationEntity(key, kind, refId, content, provider, model, created, now))
    }

    suspend fun saveSentenceAnalysis(record: SentenceAnalysisRecord) {
        val now = System.currentTimeMillis()
        val next = record.copy(createdAt = if (record.createdAt == 0L) now else record.createdAt, updatedAt = now)
        _state.update { it.copy(sentenceAnalyses = it.sentenceAnalyses + (next.sentence to next)) }
        db.miscDao().upsertSentenceAnalysis(SentenceAnalysisEntity(next.sentence, next.reference, next.result, next.createdAt, next.updatedAt))
    }

    suspend fun deleteSentenceAnalysis(sentence: String) {
        _state.update { it.copy(sentenceAnalyses = it.sentenceAnalyses - sentence) }
        db.miscDao().deleteSentenceAnalysis(sentence)
    }

    /** 句法解析历史（按更新时间倒序，对应 iOS sentenceAnalyses()）。 */
    fun sentenceAnalyses(): List<SentenceAnalysisRecord> = state.value.sentenceAnalyses.values.sortedByDescending { it.updatedAt }

    fun sentenceAnalysis(sentence: String): SentenceAnalysisRecord? = state.value.sentenceAnalyses[sentence.trim()]

    suspend fun clearSentenceAnalyses() {
        if (state.value.sentenceAnalyses.isEmpty()) return
        _state.update { it.copy(sentenceAnalyses = emptyMap()) }
        db.miscDao().clearSentenceAnalyses()
    }

    // ---- 学习数据清除（对应 iOS LearningDataSettingsView / AppStore.clearXxx） ----

    suspend fun clearMasteredWords() {
        val p = plan ?: return
        if (p.known.isEmpty()) return
        saveWordPlan(p.copy(known = emptyMap()), makeActive = true)
    }

    suspend fun clearWordbook() {
        val ids = state.value.wordStates.filter { it.value.starredAt != null }.keys
        ids.forEach { id ->
            val ws = state.value.wordStates[id] ?: return@forEach
            putWordState(id, ws.copy(starredAt = null, meaningOverride = null))
        }
    }

    suspend fun clearMasteredGrammar() {
        val ids = state.value.grammarStates.filter { it.value.mastered }.keys.toList()
        ids.forEach { id -> updateGrammarState(id) { it.copy(mastered = false) } }
    }

    suspend fun clearGrammarBook() {
        val ids = state.value.grammarStates.filter { it.value.starred }.keys.toList()
        ids.forEach { id -> updateGrammarState(id) { it.copy(starred = false, starredAt = null, meaningOverride = null) } }
    }

    suspend fun clearWrongBookOnly() {
        if (state.value.wrongBook.none { !it.isFavorite }) return
        _state.update { it.copy(wrongBook = it.wrongBook.filter { e -> e.isFavorite }) }
        db.miscDao().deleteNonFavorites()
    }

    suspend fun clearFavoritesOnly() {
        if (state.value.wrongBook.none { it.isFavorite }) return
        _state.update { it.copy(wrongBook = it.wrongBook.filter { e -> !e.isFavorite }) }
        db.miscDao().deleteFavorites()
    }

    suspend fun clearAllNotes() {
        if (state.value.notes.isEmpty()) return
        _state.update { it.copy(notes = emptyMap()) }
        db.miscDao().clearNotes()
    }

    /** AI 释义缓存读取（key 格式 kind:id，对应 iOS cachedAIExplanation）。 */
    fun cachedAIExplanation(kind: String, id: String): String? = state.value.aiExplanations["$kind:$id"]?.content

    /** 保存 AI 释义缓存（对应 iOS saveAIExplanation）。 */
    suspend fun saveAIExplanation(kind: String, id: String, content: String) {
        val s = settings.value
        putAIExplanation("$kind:$id", kind, id, content, s.aiProvider.name, s.aiModel)
    }

    suspend fun addWrongBookEntry(entry: WrongBookEntry) {
        val next = if (entry.addedAt == 0L) entry.copy(addedAt = System.currentTimeMillis()) else entry
        _state.update { s -> s.copy(wrongBook = listOf(next) + s.wrongBook.filter { it.id != next.id }) }
        db.miscDao().upsertWrong(WrongBookEntity(next.id, json.encodeToString(next), next.isFavorite, next.addedAt))
    }

    suspend fun deleteWrongBookEntry(id: String) {
        _state.update { s -> s.copy(wrongBook = s.wrongBook.filter { it.id != id }) }
        db.miscDao().deleteWrong(id)
    }

    suspend fun addExamRecord(record: com.nihonlist.app.data.ExamRecord) {
        _state.update { s -> s.copy(examRecords = listOf(record) + s.examRecords.filter { it.id != record.id }) }
        db.miscDao().upsertExamRecord(ExamRecordEntity(record.id, json.encodeToString(record), record.finishedAt))
    }

    // -----------------------------------------------------------------------
    // 设置向导跳过 / 重置全部数据
    // -----------------------------------------------------------------------

    suspend fun skipSetup() {
        _state.update { it.copy(setupSkipped = true) }
        db.metaDao().put(AppMetaEntity(KEY_SETUP_SKIPPED, "1"))
    }

    suspend fun resetSetup() {
        _state.update { it.copy(setupSkipped = false) }
        db.metaDao().put(AppMetaEntity(KEY_SETUP_SKIPPED, "0"))
    }

    /** 重置全部学习数据与设置（保留内置内容缓存）。 */
    suspend fun resetAllData() {
        db.withTransaction {
            db.wordStateDao().clear()
            db.grammarStateDao().clear()
            db.planDao().clearWordPlans()
            db.planDao().clearGrammarPlans()
            db.studyDayDao().clear()
            val misc = db.miscDao()
            misc.clearWrong(); misc.clearNotes(); misc.clearSessions(); misc.clearExamRecords()
        }
        db.metaDao().put(AppMetaEntity(KEY_WORD_LAST, ""))
        db.metaDao().put(AppMetaEntity(KEY_GRAMMAR_LAST, ""))
        db.metaDao().put(AppMetaEntity(KEY_SETUP_SKIPPED, "0"))
        prefs.reset()
        content.selectVocabLibrary(VocabLibrary.STANDARD)
        content.selectGrammarLibrary(GrammarLibrary.STANDARD)
        _state.update {
            AppState(ready = true, setupSkipped = false)
        }
        _ui.update { UiState() }
    }

    // -----------------------------------------------------------------------
    // 备份恢复：把解码后的状态对象整体写回 Room 与内存（IosBackupImporter 调用）
    // -----------------------------------------------------------------------

    suspend fun replaceAllFromArchive(state: AppState) {
        val misc = db.miscDao()
        val dao = db.planDao()
        db.withTransaction {
            db.wordStateDao().clear(); db.grammarStateDao().clear()
            dao.clearWordPlans(); dao.clearGrammarPlans(); db.studyDayDao().clear()
            misc.clearWrong(); misc.clearNotes(); misc.clearSessions(); misc.clearExamRecords()
            state.wordStates.forEach { (id, s) -> db.wordStateDao().upsert(WordStateEntity(id, s.hardness, s.starredAt, s.meaningOverride)) }
            state.grammarStates.forEach { (id, s) -> db.grammarStateDao().upsert(GrammarStateEntity(id, s.mastered, s.starred, s.starredAt, s.hardness, s.meaningOverride)) }
            state.wordPlans.forEach { (k, p) -> dao.upsertWordPlan(p.toEntity(k)) }
            state.grammarPlans.forEach { (k, p) -> dao.upsertGrammarPlan(p.toEntity(k)) }
            state.studyLog.forEach { (k, r) -> db.studyDayDao().upsert(r.toEntity(k)) }
            state.quizBuckets.forEach { (k, b) -> misc.upsertBucket(QuizBucketEntity(k, b.correct, b.total)) }
            state.studySessions.forEach { misc.upsertSession(StudySessionEntity(it.id, it.startedAt, it.endedAt, it.durationSeconds, it.kind)) }
            state.wrongBook.forEach { misc.upsertWrong(WrongBookEntity(it.id, json.encodeToString(it), it.isFavorite, it.addedAt)) }
            state.notes.forEach { (k, n) -> misc.upsertNote(NoteEntity(k, json.encodeToString(n), n.updatedAt)) }
            state.aiExplanations.forEach { (k, a) -> misc.upsertAI(AIExplanationEntity(k, "mixed", k, a.content, a.provider, a.model, a.createdAt, a.updatedAt)) }
            state.sentenceAnalyses.forEach { (k, a) -> misc.upsertSentenceAnalysis(SentenceAnalysisEntity(k, a.reference, a.result, a.createdAt, a.updatedAt)) }
            state.examRecords.forEach { misc.upsertExamRecord(ExamRecordEntity(it.id, json.encodeToString(it), it.finishedAt)) }
        }
        db.metaDao().put(AppMetaEntity(KEY_WORD_LAST, state.wordLastKey ?: ""))
        db.metaDao().put(AppMetaEntity(KEY_GRAMMAR_LAST, state.grammarLastKey ?: ""))
        state.wordLastKey?.let { content.selectVocabLibrary(PlanScheduler.libraryForPlanKey(it)) }
        state.grammarLastKey?.let { content.selectGrammarLibrary(PlanScheduler.grammarLibraryForPlanKey(it)) }
        content.ensureVocab(content.activeVocabLibrary)
        content.ensureGrammar(content.activeGrammarLibrary)
        _state.value = state.copy(ready = true)
        plan?.let { setWordViewDay(it.currentDay.coerceIn(1, maxOf(1, PlanScheduler.maxDay(it)))) }
        grammarPlan?.let { setGrammarViewDay(it.currentDay.coerceIn(1, maxOf(1, PlanScheduler.grammarMaxDay(it)))) }
    }

    // -----------------------------------------------------------------------
    // 映射工具
    // -----------------------------------------------------------------------

    private fun PlanProgress.toEntity(key: String) = WordPlanEntity(
        planKey = key, configJson = json.encodeToString(config), listsJson = json.encodeToString(lists),
        dayDoneJson = json.encodeToString(dayDone), knownJson = json.encodeToString(known),
        currentDay = currentDay, sortMode = sortMode.name, shuffleSeed = shuffleSeed, startDate = startDate, createdAt = config.createdAt,
    )

    private fun WordPlanEntity.toModel(): PlanProgress = PlanProgress(
        config = json.decodeFromString(configJson), lists = json.decodeFromString(listsJson),
        dayDone = json.decodeFromString(dayDoneJson), known = json.decodeFromString(knownJson),
        currentDay = currentDay, sortMode = SortMode.fromRaw(sortMode), shuffleSeed = shuffleSeed, startDate = startDate,
    )

    private fun GrammarPlanProgress.toEntity(key: String) = GrammarPlanEntity(
        planKey = key, configJson = json.encodeToString(config), listsJson = json.encodeToString(lists),
        dayDoneJson = json.encodeToString(dayDone), currentDay = currentDay, sortMode = sortMode.name,
        shuffleSeed = shuffleSeed, startDate = startDate, createdAt = config.createdAt,
    )

    private fun GrammarPlanEntity.toModel(): GrammarPlanProgress = GrammarPlanProgress(
        config = json.decodeFromString(configJson), lists = json.decodeFromString(listsJson),
        dayDone = json.decodeFromString(dayDoneJson), currentDay = currentDay, sortMode = SortMode.fromRaw(sortMode),
        shuffleSeed = shuffleSeed, startDate = startDate,
    )

    private fun StudyDayRecord.toEntity(key: String) = StudyDayEntity(
        dayKey = key, learned = learned, reviewed = reviewed, quizCorrect = quizCorrect, quizTotal = quizTotal,
        wordQuizCorrect = wordQuizCorrect, wordQuizTotal = wordQuizTotal, grammarQuizCorrect = grammarQuizCorrect,
        grammarQuizTotal = grammarQuizTotal, grammarLearned = grammarLearned, grammarReviewed = grammarReviewed,
        wordCheckedIn = wordCheckedIn, grammarCheckedIn = grammarCheckedIn,
        wordCheckedPlanKeysJson = json.encodeToString(wordCheckedPlanKeys),
        grammarCheckedPlanKeysJson = json.encodeToString(grammarCheckedPlanKeys), planCheckedIn = planCheckedIn,
    )

    private fun StudyDayEntity.toRecord(): StudyDayRecord = StudyDayRecord(
        learned = learned, reviewed = reviewed, quizCorrect = quizCorrect, quizTotal = quizTotal,
        wordQuizCorrect = wordQuizCorrect, wordQuizTotal = wordQuizTotal, grammarQuizCorrect = grammarQuizCorrect,
        grammarQuizTotal = grammarQuizTotal, grammarLearned = grammarLearned, grammarReviewed = grammarReviewed,
        wordCheckedIn = wordCheckedIn, grammarCheckedIn = grammarCheckedIn,
        wordCheckedPlanKeys = runCatching { json.decodeFromString<List<String>>(wordCheckedPlanKeysJson) }.getOrDefault(emptyList()),
        grammarCheckedPlanKeys = runCatching { json.decodeFromString<List<String>>(grammarCheckedPlanKeysJson) }.getOrDefault(emptyList()),
        planCheckedIn = planCheckedIn,
    )

    companion object {
        const val KEY_WORD_LAST = "state.lastLevelRaw"
        const val KEY_GRAMMAR_LAST = "state.grammarLastKeyRaw"
        const val KEY_SETUP_SKIPPED = "state.setupSkipped"

        fun dayKey(date: LocalDate = LocalDate.now()): String = date.toString()
    }
}