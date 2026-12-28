package com.nihonlist.app.domain

import com.nihonlist.app.data.GrammarLibrary
import com.nihonlist.app.data.GrammarPlanConfig
import com.nihonlist.app.data.GrammarPlanProgress
import com.nihonlist.app.data.GrammarPoint
import com.nihonlist.app.data.GrammarTask
import com.nihonlist.app.data.JLPTLevel
import com.nihonlist.app.data.PlanConfig
import com.nihonlist.app.data.PlanProgress
import com.nihonlist.app.data.SeededRng
import com.nihonlist.app.data.SortMode
import com.nihonlist.app.data.StudyTask
import com.nihonlist.app.data.TaskKind
import com.nihonlist.app.data.VocabLibrary
import com.nihonlist.app.data.VocabWord
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min

/**
 * 学习计划调度（移植自 iOS Models/AppStore.swift 的 tasks(forDay:) / grammarTasks(forDay:) /
 * makePlan / makeGrammarPlan / visibleWords / maxDay 等逻辑）。
 *
 * 计划键格式与 iOS 保持一致：`standard:N5`、`extended:未分级`、`standard:collection:<id>`，
 * 便于直接读取 iOS 端导出的备份。
 */
object PlanScheduler {
    const val COLLECTION_PREFIX = "collection:"
    const val UNLEVELED_PLAN_TAG = "未分级"

    fun levelPlanKey(level: JLPTLevel, library: VocabLibrary): String =
        library.planKeyPrefix + if (level == JLPTLevel.UNLEVELED) UNLEVELED_PLAN_TAG else level.raw

    fun parseLevelPlanKey(key: String): Pair<VocabLibrary, JLPTLevel>? {
        val library = libraryForPlanKey(key)
        if (!key.startsWith(library.planKeyPrefix)) return null
        val rest = key.removePrefix(library.planKeyPrefix)
        if (rest.startsWith(COLLECTION_PREFIX)) return null
        val raw = if (rest == UNLEVELED_PLAN_TAG) "" else rest
        val level = JLPTLevel.fromRaw(raw) ?: return null
        return library to level
    }

    fun collectionPlanKey(collectionID: String, library: VocabLibrary): String =
        library.planKeyPrefix + COLLECTION_PREFIX + collectionID

    fun parseCollectionPlanKey(key: String): Pair<VocabLibrary, String>? {
        val library = libraryForPlanKey(key)
        val prefix = library.planKeyPrefix + COLLECTION_PREFIX
        if (!key.startsWith(prefix)) return null
        return library to key.removePrefix(prefix)
    }

    fun libraryForPlanKey(key: String): VocabLibrary =
        VocabLibrary.entries.firstOrNull { key.startsWith(it.planKeyPrefix) } ?: VocabLibrary.STANDARD

    fun grammarLevelKey(level: String, library: GrammarLibrary): String = library.planKeyPrefix + level

    fun grammarCollectionKey(collectionID: String, library: GrammarLibrary): String = library.planKeyPrefix + COLLECTION_PREFIX + collectionID

    fun grammarLibraryForPlanKey(key: String): GrammarLibrary =
        GrammarLibrary.entries.firstOrNull { key.startsWith(it.planKeyPrefix) } ?: GrammarLibrary.STANDARD

    fun wordPlanKey(config: PlanConfig): String {
        val collectionID = config.collectionID
        if (collectionID != null) return collectionPlanKey(collectionID, config.library)
        val level = JLPTLevel.fromRaw(config.level) ?: JLPTLevel.N5
        return levelPlanKey(level, config.library)
    }

    fun grammarPlanKey(config: GrammarPlanConfig): String {
        val collectionID = config.collectionID
        if (collectionID != null) return grammarCollectionKey(collectionID, config.library)
        return grammarLevelKey(config.level, config.library)
    }

    // -----------------------------------------------------------------------
    // 当日任务（艾宾浩斯间隔：初次记忆后的第 1/2/4/7/15 天复习对应词单）
    // -----------------------------------------------------------------------

    fun tasks(plan: PlanProgress, day: Int): List<StudyTask> {
        if (day < 1) return emptyList()
        val done = plan.dayDone[day.toString()]?.toSet() ?: emptySet()
        val result = ArrayList<StudyTask>()
        if (day <= plan.lists.size && plan.lists[day - 1].isNotEmpty()) {
            result.add(StudyTask("n", TaskKind.LEARN, day - 1, done.contains("n")))
        }
        for (offset in plan.config.effectiveReviewOffsets) {
            val listNumber = day - offset
            if (listNumber < 1 || listNumber > plan.lists.size) continue
            if (plan.lists[listNumber - 1].isEmpty()) continue
            val key = "r-$listNumber"
            result.add(StudyTask(key, TaskKind.REVIEW, listNumber - 1, done.contains(key)))
        }
        return result
    }

    fun grammarTasks(plan: GrammarPlanProgress, day: Int): List<GrammarTask> {
        if (day < 1) return emptyList()
        val done = plan.dayDone[day.toString()]?.toSet() ?: emptySet()
        val result = ArrayList<GrammarTask>()
        if (day <= plan.lists.size && plan.lists[day - 1].isNotEmpty()) {
            result.add(GrammarTask("n", TaskKind.LEARN, day - 1, done.contains("n")))
        }
        for (offset in plan.config.effectiveReviewOffsets) {
            val listNumber = day - offset
            if (listNumber < 1 || listNumber > plan.lists.size) continue
            if (plan.lists[listNumber - 1].isEmpty()) continue
            val key = "r-$listNumber"
            result.add(GrammarTask(key, TaskKind.REVIEW, listNumber - 1, done.contains(key)))
        }
        return result
    }

    fun maxDay(plan: PlanProgress): Int = plan.lists.size + (plan.config.effectiveReviewOffsets.maxOrNull() ?: 15)

    fun grammarMaxDay(plan: GrammarPlanProgress): Int = plan.lists.size + (plan.config.effectiveReviewOffsets.maxOrNull() ?: 15)

    fun dayComplete(plan: PlanProgress, day: Int): Boolean {
        val list = tasks(plan, day)
        return list.isNotEmpty() && list.all { it.done }
    }

    fun grammarDayComplete(plan: GrammarPlanProgress, day: Int): Boolean {
        val list = grammarTasks(plan, day)
        return list.isNotEmpty() && list.all { it.done }
    }

    // -----------------------------------------------------------------------
    // 计划创建：按 ceil(count / n) 切块（与 iOS makePlan / makeGrammarPlan 一致）
    // -----------------------------------------------------------------------

    private fun partition(orderedIds: List<String>, totalLists: Int): List<List<String>> {
        if (orderedIds.isEmpty()) return emptyList()
        val n = max(1, min(totalLists, orderedIds.size))
        val per = ceil(orderedIds.size.toDouble() / n.toDouble()).toInt()
        return orderedIds.chunked(per.coerceAtLeast(1))
    }

    fun makeWordPlan(
        all: List<VocabWord>,
        level: JLPTLevel,
        collectionID: String?,
        totalLists: Int,
        sequential: Boolean,
        reviewOffsets: List<Int>?,
        library: VocabLibrary,
        now: Long = System.currentTimeMillis(),
    ): Pair<String, PlanProgress>? {
        if (all.isEmpty()) return null
        val seed = (now * 31) xor (now shl 7) xor 0x5DEECE66DL
        val ordered = if (sequential) all.sortedBy { it.k } else SeededRng(seed).shuffled(all)
        val lists = partition(ordered.map { it.id }, totalLists)
        val config = PlanConfig(
            level = if (collectionID != null) JLPTLevel.N5.raw else level.raw,
            totalLists = max(1, min(totalLists, ordered.size)),
            sequential = sequential,
            seed = seed,
            createdAt = now,
            customReviewOffsets = reviewOffsets?.takeIf { it.isNotEmpty() },
            collectionID = collectionID,
            libraryRaw = if (library == VocabLibrary.EXTENDED) library.name else null,
        )
        val plan = PlanProgress(
            config = config,
            lists = lists,
            dayDone = emptyMap(),
            known = emptyMap(),
            currentDay = 1,
            sortMode = SortMode.INITIAL,
            shuffleSeed = seed + 0x517CC1B727220A95L,
        )
        return wordPlanKey(config) to plan
    }

    fun makeGrammarPlan(
        all: List<GrammarPoint>,
        level: String,
        collectionID: String?,
        totalLists: Int,
        sequential: Boolean,
        reviewOffsets: List<Int>?,
        library: GrammarLibrary,
        now: Long = System.currentTimeMillis(),
    ): Pair<String, GrammarPlanProgress>? {
        if (all.isEmpty()) return null
        val seed = (now * 31) xor (now shl 7) xor 0x5DEECE66DL
        val ordered = if (sequential) all else SeededRng(seed).shuffled(all)
        val lists = partition(ordered.map { it.id }, totalLists)
        val config = GrammarPlanConfig(
            level = if (collectionID != null) "N5" else level,
            totalLists = max(1, min(totalLists, ordered.size)),
            sequential = sequential,
            seed = seed,
            createdAt = now,
            customReviewOffsets = reviewOffsets?.takeIf { it.isNotEmpty() },
            collectionID = collectionID,
            libraryRaw = if (library == GrammarLibrary.EXTENDED) library.name else null,
        )
        val plan = GrammarPlanProgress(
            config = config,
            lists = lists,
            dayDone = emptyMap(),
            currentDay = 1,
            sortMode = SortMode.INITIAL,
            shuffleSeed = seed + 0x517CC1B727220A95L,
        )
        return grammarPlanKey(config) to plan
    }

    // -----------------------------------------------------------------------
    // 排序与词单视图
    // -----------------------------------------------------------------------

    fun sortWords(
        source: List<VocabWord>,
        mode: SortMode,
        shuffleSeed: Long,
        hardness: (String) -> Int,
    ): List<VocabWord> = when (mode) {
        SortMode.INITIAL -> source
        SortMode.FREQUENCY -> source.withIndex().sortedWith(compareBy<IndexedValue<VocabWord>> { it.value.fr ?: Int.MAX_VALUE }.thenBy { it.index }).map { it.value }
        SortMode.ALPHABETICAL -> source.sortedBy { it.k }
        SortMode.RANDOM -> SeededRng(shuffleSeed).shuffled(source)
        SortMode.HARD_FIRST -> source.withIndex().sortedWith(compareByDescending<IndexedValue<VocabWord>> { hardness(it.value.id) }.thenBy { it.index }).map { it.value }
    }

    fun visibleWords(
        plan: PlanProgress,
        listIndex: Int,
        word: (String) -> VocabWord?,
        hardness: (String) -> Int,
    ): List<VocabWord> {
        if (listIndex < 0 || listIndex >= plan.lists.size) return emptyList()
        val known = plan.known[listIndex.toString()]?.toSet() ?: emptySet()
        val arr = plan.lists[listIndex].filter { it !in known }.mapNotNull { word(it) }
        return sortWords(arr, plan.sortMode, plan.shuffleSeed, hardness)
    }

    fun visibleGrammarPoints(
        plan: GrammarPlanProgress,
        listIndex: Int,
        point: (String) -> GrammarPoint?,
        hardness: (String) -> Int,
    ): List<GrammarPoint> {
        if (listIndex < 0 || listIndex >= plan.lists.size) return emptyList()
        val arr = plan.lists[listIndex].mapNotNull { point(it) }
        return when (plan.sortMode) {
            SortMode.RANDOM -> SeededRng(plan.shuffleSeed).shuffled(arr)
            SortMode.HARD_FIRST -> arr.withIndex().sortedWith(compareByDescending<IndexedValue<GrammarPoint>> { hardness(it.value.id) }.thenBy { it.index }).map { it.value }
            SortMode.ALPHABETICAL -> arr.sortedBy { it.pattern }
            else -> arr
        }
    }

    /** 切换排序时保证随机模式的种子每次 + 黄金比例常数，产生新的乱序。 */
    fun nextShuffleSeed(current: Long): Long = current + 0x9E3779B97F4A7C15uL.toLong()
}