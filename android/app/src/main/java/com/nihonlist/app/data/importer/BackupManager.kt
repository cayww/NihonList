package com.nihonlist.app.data.importer

import com.nihonlist.app.AppState
import com.nihonlist.app.AppStore
import com.nihonlist.app.data.AIExplanation
import com.nihonlist.app.data.ContentRepository
import com.nihonlist.app.data.ExamRecord
import com.nihonlist.app.data.GrammarCollection
import com.nihonlist.app.data.GrammarLibrary
import com.nihonlist.app.data.GrammarPlanConfig
import com.nihonlist.app.data.GrammarPlanProgress
import com.nihonlist.app.data.GrammarState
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
import com.nihonlist.app.data.UserNote
import com.nihonlist.app.data.VocabCollection
import com.nihonlist.app.data.VocabLibrary
import com.nihonlist.app.data.WordState
import com.nihonlist.app.data.WrongBookEntry
import com.nihonlist.app.data.prefs.AppSettings
import com.nihonlist.app.data.prefs.SettingsStore
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull
import java.time.Instant

// ---------------------------------------------------------------------------
// iOS BackupArchive 兼容 DTO：字段名与 iOS PersistedState / BackupArchive 一致。
// iOS 的 Date 默认以「2001-01-01 起秒数」（Double）编码，UInt64 种子会超出 Long，
// 因此这里统一用 Double 接收，再按数值大小换算为毫秒时间戳 / Long 种子。
// ---------------------------------------------------------------------------

@Serializable
data class IosWordState(val hardness: Int = 0, val starredAt: Double? = null, val meaningOverride: String? = null)

@Serializable
data class IosGrammarState(val mastered: Boolean = false, val starred: Boolean = false, val starredAt: Double? = null, val hardness: Int = 0, val meaningOverride: String? = null)

@Serializable
data class IosPlanConfig(
    val level: String = "N5", val totalLists: Int = 1, val sequential: Boolean = false, val seed: Double = 0.0,
    val createdAt: Double = 0.0, val customReviewOffsets: List<Int>? = null, val collectionID: String? = null, val libraryRaw: String? = null,
)

@Serializable
data class IosPlanProgress(
    val config: IosPlanConfig, val lists: List<List<String>> = emptyList(), val dayDone: Map<String, List<String>> = emptyMap(),
    val known: Map<String, List<String>> = emptyMap(), val currentDay: Int = 1, val sortMode: String = "initial",
    val shuffleSeed: Double = 0.0, val startDate: String? = null,
)

@Serializable
data class IosGrammarPlanProgress(
    val config: IosPlanConfig, val lists: List<List<String>> = emptyList(), val dayDone: Map<String, List<String>> = emptyMap(),
    val currentDay: Int = 1, val sortMode: String = "initial", val shuffleSeed: Double = 0.0, val startDate: String? = null,
)

@Serializable
data class IosStudyDayRecord(
    val learned: Int = 0, val reviewed: Int = 0, val quizCorrect: Int = 0, val quizTotal: Int = 0,
    val wordQuizCorrect: Int = 0, val wordQuizTotal: Int = 0, val grammarQuizCorrect: Int = 0, val grammarQuizTotal: Int = 0,
    val grammarLearned: Int = 0, val grammarReviewed: Int = 0, val wordCheckedIn: Boolean = false, val grammarCheckedIn: Boolean = false,
    val wordCheckedPlanKeys: List<String> = emptyList(), val grammarCheckedPlanKeys: List<String> = emptyList(), val planCheckedIn: Boolean = false,
)

@Serializable
data class IosAIExplanation(val content: String = "", val provider: String? = null, val model: String? = null, val createdAt: Double = 0.0, val updatedAt: Double = 0.0)

@Serializable
data class IosStudySession(val id: String = "", val startedAt: Double = 0.0, val endedAt: Double = 0.0, val durationSeconds: Int = 0, val kind: String = "")

@Serializable
data class IosWrongBookEntry(
    val id: String, val examID: String? = null, val examKey: String? = null, val examTitle: String? = null, val examTag: String? = null,
    val questionID: String? = null, val questionNumber: Int? = null, val categoryTitle: String? = null, val sectionTitle: String? = null,
    val stem: String? = null, val material: String? = null, val options: List<String>? = null, val correctIndex: Int? = null,
    val selectedIndex: Int? = null, val analysis: String? = null, val source: String = "", val isFavorite: Boolean = false, val addedAt: Double = 0.0,
)

@Serializable
data class IosExamRecord(
    val id: String, val examKey: String = "", val examTitle: String = "", val examTag: String? = null, val score: Int = 0,
    val correct: Int = 0, val total: Int = 0, val elapsedSeconds: Int = 0, val finishedAt: Double = 0.0,
)

@Serializable
data class IosUserNote(val content: String = "", val createdAt: Double = 0.0, val updatedAt: Double = 0.0, val title: String? = null, val tags: List<String>? = null, val isPinned: Boolean? = null)

@Serializable
data class IosSentenceAnalysis(val sentence: String, val reference: String = "", val result: String = "", val createdAt: Double = 0.0, val updatedAt: Double = 0.0)

@Serializable
data class IosPersistedState(
    val wordStates: Map<String, IosWordState>? = null,
    val plans: Map<String, IosPlanProgress>? = null,
    val lastLevelRaw: String? = null,
    val studyLog: Map<String, IosStudyDayRecord>? = null,
    val grammarStates: Map<String, IosGrammarState>? = null,
    val grammarPlans: Map<String, IosGrammarPlanProgress>? = null,
    val grammarLastKeyRaw: String? = null,
    val aiExplanations: Map<String, IosAIExplanation>? = null,
    val wrongBook: List<IosWrongBookEntry>? = null,
    val examRecords: List<IosExamRecord>? = null,
    val studySessions: List<IosStudySession>? = null,
    val notes: Map<String, IosUserNote>? = null,
    val quizBuckets: Map<String, QuizBucket>? = null,
    val sentenceAnalyses: Map<String, IosSentenceAnalysis>? = null,
)

/** 兼容 iOS BackupArchive 与 Android 自己导出的备份文件（额外带 schemaVersion / exportedAt）。 */
@Serializable
data class BackupArchiveDto(
    val state: IosPersistedState = IosPersistedState(),
    val settings: JsonElement? = null,
    val examAnswers: JsonElement? = null,
    val examSessions: JsonElement? = null,
    val schemaVersion: Int? = null,
    val exportedAt: String? = null,
)

object BackupManager {
    private val json = Json { ignoreUnknownKeys = true; isLenient = true; encodeDefaults = true; explicitNulls = false }

    /** 秒（2001 参考日或 Unix 秒）与毫秒统一换算为毫秒时间戳。 */
    private fun toMillis(value: Double?): Long {
        if (value == null || value == 0.0) return 0L
        return when {
            value > 1e11 -> value.toLong()          // 已是毫秒
            value > 1e8 -> (value * 1000).toLong()  // Unix 秒
            else -> ((value + 978307200.0) * 1000).toLong() // 2001-01-01 起秒数（Apple 参考日）
        }
    }

    private fun toMillisOrNull(value: Double?): Long? = if (value == null) null else toMillis(value)

    /** 导出为与 iOS BackupArchive 字段兼容的 JSON（含 state / examAnswers / examSessions / settings）。 */
    fun export(store: AppStore): String {
        val s = store.state.value
        val archive = BackupArchiveDto(
            state = IosPersistedState(
                wordStates = s.wordStates.mapValues { IosWordState(it.value.hardness, it.value.starredAt?.toDouble(), it.value.meaningOverride) },
                plans = s.wordPlans.mapValues { (_, p) -> p.toIos() },
                lastLevelRaw = s.wordLastKey,
                studyLog = s.studyLog.mapValues { (_, r) ->
                    IosStudyDayRecord(r.learned, r.reviewed, r.quizCorrect, r.quizTotal, r.wordQuizCorrect, r.wordQuizTotal, r.grammarQuizCorrect, r.grammarQuizTotal, r.grammarLearned, r.grammarReviewed, r.wordCheckedIn, r.grammarCheckedIn, r.wordCheckedPlanKeys, r.grammarCheckedPlanKeys, r.planCheckedIn)
                },
                grammarStates = s.grammarStates.mapValues { IosGrammarState(it.value.mastered, it.value.starred, it.value.starredAt?.toDouble(), it.value.hardness, it.value.meaningOverride) },
                grammarPlans = s.grammarPlans.mapValues { (_, p) -> p.toIos() },
                grammarLastKeyRaw = s.grammarLastKey,
                aiExplanations = s.aiExplanations.mapValues { IosAIExplanation(it.value.content, it.value.provider, it.value.model, it.value.createdAt.toDouble(), it.value.updatedAt.toDouble()) },
                wrongBook = s.wrongBook.map { IosWrongBookEntry(it.id, it.examID, it.examKey, it.examTitle, it.examTag, it.questionID, it.questionNumber, it.categoryTitle, it.sectionTitle, it.stem, it.material, it.options, it.correctIndex, it.selectedIndex, it.analysis, it.source, it.isFavorite, it.addedAt.toDouble()) },
                examRecords = s.examRecords.map { IosExamRecord(it.id, it.examKey, it.examTitle, it.examTag, it.score, it.correct, it.total, it.elapsedSeconds, it.finishedAt.toDouble()) },
                studySessions = s.studySessions.map { IosStudySession(it.id, it.startedAt.toDouble(), it.endedAt.toDouble(), it.durationSeconds, it.kind) },
                notes = s.notes.mapValues { IosUserNote(it.value.content, it.value.createdAt.toDouble(), it.value.updatedAt.toDouble(), it.value.title, it.value.tags, it.value.isPinned) },
                quizBuckets = s.quizBuckets,
                sentenceAnalyses = s.sentenceAnalyses.mapValues { IosSentenceAnalysis(it.value.sentence, it.value.reference, it.value.result, it.value.createdAt.toDouble(), it.value.updatedAt.toDouble()) },
            ),
            settings = json.encodeToJsonElement(AppSettings.serializer(), store.currentSettings),
            schemaVersion = 1,
            exportedAt = Instant.now().toString(),
        )
        return json.encodeToString(BackupArchiveDto.serializer(), archive)
    }

    /** 解析 iOS 备份或 Android 备份；返回还原后的应用状态与设置（不落库）。 */
    fun parse(text: String): Pair<AppState, AppSettings?> {
        val dto = json.decodeFromString(BackupArchiveDto.serializer(), text)
        val st = dto.state
        val state = AppState(
            wordStates = st.wordStates?.mapValues { WordState(it.value.hardness, toMillisOrNull(it.value.starredAt), it.value.meaningOverride) } ?: emptyMap(),
            grammarStates = st.grammarStates?.mapValues { GrammarState(it.value.mastered, it.value.starred, toMillisOrNull(it.value.starredAt), it.value.hardness, it.value.meaningOverride) } ?: emptyMap(),
            wordPlans = st.plans?.mapValues { it.value.toModel() } ?: emptyMap(),
            grammarPlans = st.grammarPlans?.mapValues { it.value.toModel() } ?: emptyMap(),
            wordLastKey = st.lastLevelRaw,
            grammarLastKey = st.grammarLastKeyRaw,
            studyLog = st.studyLog?.mapValues { (_, r) ->
                StudyDayRecord(r.learned, r.reviewed, r.quizCorrect, r.quizTotal, r.wordQuizCorrect, r.wordQuizTotal, r.grammarQuizCorrect, r.grammarQuizTotal, r.grammarLearned, r.grammarReviewed, r.wordCheckedIn, r.grammarCheckedIn, r.wordCheckedPlanKeys, r.grammarCheckedPlanKeys, r.planCheckedIn)
            } ?: emptyMap(),
            quizBuckets = st.quizBuckets ?: emptyMap(),
            studySessions = st.studySessions?.map { StudySession(it.id.ifEmpty { "s-${toMillis(it.startedAt)}" }, toMillis(it.startedAt), toMillis(it.endedAt), it.durationSeconds, it.kind) } ?: emptyList(),
            wrongBook = st.wrongBook?.map {
                WrongBookEntry(it.id, it.examID, it.examKey, it.examTitle, it.examTag, it.questionID, it.questionNumber, it.categoryTitle, it.sectionTitle, it.stem, it.material, it.options, it.correctIndex, it.selectedIndex, it.analysis, it.source, it.isFavorite, toMillis(it.addedAt))
            } ?: emptyList(),
            notes = st.notes?.mapValues { UserNote(it.value.content, toMillis(it.value.createdAt), toMillis(it.value.updatedAt), it.value.title, it.value.tags, it.value.isPinned) } ?: emptyMap(),
            aiExplanations = st.aiExplanations?.mapValues { AIExplanation(it.value.content, it.value.provider, it.value.model, toMillis(it.value.createdAt), toMillis(it.value.updatedAt)) } ?: emptyMap(),
            sentenceAnalyses = st.sentenceAnalyses?.mapValues { SentenceAnalysisRecord(it.value.sentence, it.value.reference, it.value.result, toMillis(it.value.createdAt), toMillis(it.value.updatedAt)) } ?: emptyMap(),
            examRecords = st.examRecords?.map { ExamRecord(it.id, it.examKey, it.examTitle, it.examTag, it.score, it.correct, it.total, it.elapsedSeconds, toMillis(it.finishedAt)) } ?: emptyList(),
        )
        val settings = dto.settings?.let { runCatching { json.decodeFromJsonElement(AppSettings.serializer(), it) }.getOrNull() }
        return state to settings
    }

    suspend fun import(text: String, store: AppStore, prefs: SettingsStore) {
        val (state, settings) = parse(text)
        store.replaceAllFromArchive(state)
        if (settings != null) prefs.importSnapshot(settings)
    }

    private fun PlanProgress.toIos() = IosPlanProgress(
        config = IosPlanConfig(config.level, config.totalLists, config.sequential, config.seed.toDouble(), config.createdAt.toDouble(), config.customReviewOffsets, config.collectionID, config.libraryRaw),
        lists = lists, dayDone = dayDone, known = known, currentDay = currentDay, sortMode = sortMode.name.lowercase(),
        shuffleSeed = shuffleSeed.toDouble(), startDate = startDate,
    )

    private fun IosPlanProgress.toModel() = PlanProgress(
        config = PlanConfig(config.level, config.totalLists, config.sequential, config.seed.toLong(), toMillis(config.createdAt), config.customReviewOffsets, config.collectionID, config.libraryRaw),
        lists = lists, dayDone = dayDone, known = known, currentDay = currentDay, sortMode = SortMode.fromRaw(sortMode), shuffleSeed = shuffleSeed.toLong(), startDate = startDate,
    )

    private fun GrammarPlanProgress.toIos() = IosGrammarPlanProgress(
        config = IosPlanConfig(config.level, config.totalLists, config.sequential, config.seed.toDouble(), config.createdAt.toDouble(), config.customReviewOffsets, config.collectionID, config.libraryRaw),
        lists = lists, dayDone = dayDone, currentDay = currentDay, sortMode = sortMode.name.lowercase(), shuffleSeed = shuffleSeed.toDouble(), startDate = startDate,
    )

    private fun IosGrammarPlanProgress.toModel() = GrammarPlanProgress(
        config = GrammarPlanConfig(config.level, config.totalLists, config.sequential, config.seed.toLong(), toMillis(config.createdAt), config.customReviewOffsets, config.collectionID, config.libraryRaw),
        lists = lists, dayDone = dayDone, currentDay = currentDay, sortMode = SortMode.fromRaw(sortMode), shuffleSeed = shuffleSeed.toLong(), startDate = startDate,
    )
}

/** 计划来源选项：标准 / 扩展词库的 JLPT 分级与词书合集，标准 / 扩展语法库的分级与合集。 */
object PlanSources {
    suspend fun all(content: ContentRepository): List<PlanSourceOption> {
        val list = ArrayList<PlanSourceOption>()
        for (lib in VocabLibrary.entries) {
            content.ensureVocab(lib)
            for (level in lib.levels) {
                val count = content.wordCount(level, lib)
                if (count <= 0) continue
                val title = if (level == JLPTLevel.UNLEVELED) "其他词汇" else level.title
                val note = if (level == JLPTLevel.UNLEVELED) "${lib.title} · 其他词汇" else "${lib.title} · JLPT 分级"
                list.add(PlanSourceOption(PlanSubject.WORDS, lib.name, levelRaw = level.raw, collectionId = null, title = title, note = note, total = count, unit = "词"))
            }
            for (c in content.collections(lib)) {
                val count = content.wordCountInCollection(c, lib)
                if (count <= 0) continue
                val kind = if (c.id.startsWith("book:")) "扩展词书" else if (lib == VocabLibrary.STANDARD) "精选合集" else "词书"
                list.add(PlanSourceOption(PlanSubject.WORDS, lib.name, levelRaw = null, collectionId = c.id, title = c.name, note = "${lib.title} · $kind", total = count, unit = "词"))
            }
        }
        for (lib in GrammarLibrary.entries) {
            content.ensureGrammar(lib)
            for (level in lib.levels) {
                val count = content.pointCount(level, lib)
                if (count <= 0) continue
                val title = if (level == com.nihonlist.app.data.GrammarStore.UNLEVELED_TAG) "其他语法" else "JLPT $level"
                list.add(PlanSourceOption(PlanSubject.GRAMMAR, lib.name, levelRaw = level, collectionId = null, title = title, note = "${lib.title} · JLPT 分级", total = count, unit = "条"))
            }
            for (c in content.grammarCollections(lib)) {
                val count = content.pointCountInCollection(c, lib)
                if (count <= 0) continue
                val kind = if (c.id.startsWith("book:")) "扩展词书" else if (lib == GrammarLibrary.STANDARD) "精选合集" else "词书"
                list.add(PlanSourceOption(PlanSubject.GRAMMAR, lib.name, levelRaw = null, collectionId = c.id, title = c.name, note = "${lib.title} · $kind", total = count, unit = "条"))
            }
        }
        return list
    }
}