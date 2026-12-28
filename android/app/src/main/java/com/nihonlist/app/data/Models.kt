package com.nihonlist.app.data

import kotlinx.serialization.Serializable

// ---------------------------------------------------------------------------
// 内置内容模型（与 iOS Models/Models.swift、GrammarModels.swift、
// ExamModels.swift 的字段一一对应，JSON 键名保持一致）
// ---------------------------------------------------------------------------

@Serializable
data class Sentence(
    val t: String? = null,
    val j: String,
    val r: String? = null,
    val z: String,
)

@Serializable
data class VocabWord(
    val id: String,
    val w: String,
    val k: String,
    val m: String,
    val l: String = "",
    val a: String? = null,
    val p: String? = null,
    val n: String? = null,
    val f: String? = null,
    val t: List<String>? = null,
    val s: List<Sentence>? = null,
    val o: String? = null,
    /** 词频排名（1 = 最高频）。 */
    val fr: Int? = null,
)

@Serializable
data class VocabFile(
    val version: Int = 1,
    val levels: List<String> = emptyList(),
    val count: Int = 0,
    val words: List<VocabWord> = emptyList(),
)

@Serializable
data class VocabCollection(
    val id: String,
    val name: String,
    val note: String = "",
    val ids: List<String> = emptyList(),
)

@Serializable
data class VocabCollectionFile(
    val version: Int = 1,
    val source: String? = null,
    val collections: List<VocabCollection> = emptyList(),
)

/** JLPT 级别；未标注级别的词为 [UNLEVELED]（raw = ""）。 */
enum class JLPTLevel(val raw: String, val title: String, val subtitle: String) {
    N5("N5", "JLPT N5", "入门 · 基础词汇"),
    N4("N4", "JLPT N4", "初级 · 日常词汇"),
    N3("N3", "JLPT N3", "中级 · 进阶词汇"),
    N2("N2", "JLPT N2", "中高级 · 实用词汇"),
    N1("N1", "JLPT N1", "高级 · 综合词汇"),
    UNLEVELED("", "其他词汇", "绿宝书 / 白宝书等 · 未标 JLPT 级别");

    val id: String get() = if (raw.isEmpty()) "unleveled" else raw

    companion object {
        fun fromRaw(raw: String?): JLPTLevel? = entries.firstOrNull { it.raw == (raw ?: "") }
        val graded: List<JLPTLevel> = listOf(N5, N4, N3, N2, N1)
    }
}

enum class VocabLibrary(val title: String, val detail: String) {
    STANDARD("标准词库", "10,654 词 · N5–N1"),
    EXTENDED("扩展词库", "50,672 词 · N5–N1 与扩展词书");

    val vocabResource: String get() = if (this == STANDARD) "vocab" else "vocab_ext"
    val collectionsResource: String get() = if (this == STANDARD) "vocab_collections" else "vocab_collections_ext"
    val levels: List<JLPTLevel> get() = if (this == STANDARD) JLPTLevel.graded else JLPTLevel.graded + JLPTLevel.UNLEVELED
    /** 计划键前缀，区分标准库与扩展库的同名级别、合集。 */
    val planKeyPrefix: String get() = name.lowercase() + ":"

    companion object {
        fun fromRaw(raw: String?): VocabLibrary = enumFromRaw<VocabLibrary>(raw) ?: STANDARD
    }
}

enum class GrammarLibrary(val title: String, val detail: String) {
    STANDARD("标准语法库", "1,335 条 · N5–N1"),
    EXTENDED("扩展语法库", "3,319 条 · N5–N1 与扩展词书");

    val grammarResource: String get() = if (this == STANDARD) "grammar" else "grammar_ext"
    val levels: List<String> get() = if (this == STANDARD) listOf("N5", "N4", "N3", "N2", "N1") else listOf("N5", "N4", "N3", "N2", "N1", GrammarStore.UNLEVELED_TAG)
    val planKeyPrefix: String get() = name.lowercase() + ":"

    companion object {
        fun fromRaw(raw: String?): GrammarLibrary = enumFromRaw<GrammarLibrary>(raw) ?: STANDARD
    }
}

@Serializable
data class GrammarExample(
    val jp: String,
    val zh: String,
    val r: String? = null,
)

@Serializable
data class GrammarSense(
    val meaning: String = "",
    val jpMeaning: String = "",
    val connection: String = "",
    val category: String = "",
    val explainCN: String = "",
    val explainJP: String = "",
    val attentionCN: String = "",
    val attentionJP: String = "",
    val examples: List<GrammarExample> = emptyList(),
)

@Serializable
data class GrammarComparison(
    val names: List<String> = emptyList(),
    val text: String = "",
)

@Serializable
data class GrammarPoint(
    val id: String,
    val pattern: String,
    val level: String = "",
    val kana: String = "",
    val category: String = "",
    val meaning: String = "",
    val basis: String = "",
    val similar: List<String> = emptyList(),
    val senses: List<GrammarSense> = emptyList(),
    val comparisons: List<GrammarComparison> = emptyList(),
    val t: List<String>? = null,
) {
    /** 列表与卡片显示的简洁中文含义：优先 meaning，其次第一条释义 explainCN 的第一句。 */
    val displayMeaning: String
        get() {
            val trimmed = meaning.trim()
            if (trimmed.isNotEmpty()) return trimmed
            val first = senses.firstOrNull() ?: return ""
            val fallback = first.explainCN.trim()
            val sentence = fallback.split("。").firstOrNull() ?: return ""
            return if (sentence.length <= 30) sentence else sentence.take(30) + "…"
        }
}

@Serializable
data class GrammarCollection(
    val id: String,
    val name: String,
    val note: String = "",
    val ids: List<String> = emptyList(),
)

@Serializable
data class GrammarFile(
    val version: Int = 1,
    val levels: List<String> = emptyList(),
    val count: Int = 0,
    val items: List<GrammarPoint> = emptyList(),
    val collections: List<GrammarCollection> = emptyList(),
)

@Serializable
data class SpellingBankItem(
    val id: String,
    val level: String = "",
    val category: String = "",
    val answer: String = "",
    val answerKana: String = "",
    val question: String = "",
    val hint: String = "",
    val patternPrompt: String? = null,
    val context: String? = null,
    val contextZh: String? = null,
)

@Serializable
data class SpellingBankFile(
    val version: Int = 1,
    val count: Int = 0,
    val items: List<SpellingBankItem> = emptyList(),
)

/** 真题索引条目（exams_index.json 的 value；key 由 map 的键填入）。 */
@Serializable
data class ExamIndexEntry(
    val title: String = "",
    val tag: String? = null,
    val type: String? = null,
    val id: String? = null,
    val isFree: Boolean? = null,
    val mediaId: String? = null,
    val bytes: Int? = null,
    val error: String? = null,
) {
    var key: String = ""
    val examID: String get() = id.orEmpty()
    val isValid: Boolean get() = error == null && examID.isNotEmpty() && !tag.isNullOrEmpty()
}

// ---------------------------------------------------------------------------
// 设置相关枚举（与 iOS Models/Models.swift 一致）
// ---------------------------------------------------------------------------

enum class StudyMode(val title: String) {
    WORDS("单词"), GRAMMAR("语法"), EXAM("真题");
    companion object { fun fromRaw(raw: String?): StudyMode = enumFromRaw<StudyMode>(raw) ?: WORDS }
}

enum class DisplayMode(val title: String) {
    BILINGUAL("双语"), JAPANESE_ONLY("只显示日语"), CHINESE_ONLY("只显示中文");
    companion object { fun fromRaw(raw: String?): DisplayMode = enumFromRaw<DisplayMode>(raw) ?: BILINGUAL }
}

enum class SingleStyle(val title: String) {
    SLIDE("侧滑样式"), HIDDEN("隐藏样式");
    companion object { fun fromRaw(raw: String?): SingleStyle = enumFromRaw<SingleStyle>(raw) ?: SLIDE }
}

enum class TapBehavior(val title: String, val detail: String) {
    DEFAULT("默认（不熟 +1）", "点任意位置：发音，并让「不会程度」加 1"),
    LEFT_SPEAK_ONLY("左侧仅发音", "点左侧仅发音；点右侧发音，并让「不会程度」加 1"),
    RIGHT_SPEAK_ONLY("右侧仅发音", "点右侧仅发音；点左侧发音，并让「不会程度」加 1"),
    SPEAK_ONLY("仅发音", "点任意位置仅发音，不改变「不会程度」");

    companion object { fun fromRaw(raw: String?): TapBehavior = enumFromRaw<TapBehavior>(raw) ?: DEFAULT }
}

/** 记语法行点击行为：与记单词的 TapBehavior 对齐（发音即系统 TTS 朗读句型）。 */
enum class GrammarTapBehavior(val title: String, val detail: String) {
    DEFAULT("默认（不熟 +1）", "点任意位置：朗读句型，并让「不熟次数」加 1"),
    LEFT_SPEAK_ONLY("左侧仅发音", "点左侧仅朗读句型；点右侧朗读句型，并让「不熟次数」加 1"),
    RIGHT_SPEAK_ONLY("右侧仅发音", "点右侧仅朗读句型；点左侧朗读句型，并让「不熟次数」加 1"),
    SPEAK_ONLY("仅发音", "点任意位置仅朗读句型，不改变「不熟次数」");

    companion object { fun fromRaw(raw: String?): GrammarTapBehavior = enumFromRaw<GrammarTapBehavior>(raw) ?: DEFAULT }
}

enum class SortMode(val title: String) {
    INITIAL("初始排列"), FREQUENCY("高频优先"), ALPHABETICAL("按假名排序"), RANDOM("随机打乱"), HARD_FIRST("不会的词排在前面");
    companion object { fun fromRaw(raw: String?): SortMode = enumFromRaw<SortMode>(raw) ?: INITIAL }
}

/** 复习间隔预设：标准 1/2/4/7/15 天、紧凑 1/2/4/7 天、快速 1/3/7 天。 */
enum class ReviewPreset(val title: String, val shortTitle: String, val offsets: List<Int>) {
    STANDARD("标准（1/2/4/7/15 天）", "标准", listOf(15, 7, 4, 2, 1)),
    COMPACT("紧凑（1/2/4/7 天）", "紧凑", listOf(7, 4, 2, 1)),
    FAST("快速（1/3/7 天）", "快速", listOf(7, 3, 1)),
}

enum class TaskKind(val title: String) { LEARN("记忆"), REVIEW("复习") }

enum class NotePaperStyle(val title: String) {
    BLANK("空白"), RULED("横线"), GRID("方格"), DOTTED("点阵")
}

enum class WrongBookKind(val title: String) {
    WRONG("错题本"), FAVORITE("收藏本")
}

@Serializable
data class OnlineDictionary(
    val id: String,
    val name: String,
    val url: String,
    val enabled: Boolean,
    val builtin: Boolean,
)

/** AI 服务商：按接口域名自动识别（与 iOS Models/AIProvider.swift 一致）。 */
enum class AIProvider(val title: String, val host: String?, val defaultEndpoint: String?, val models: List<String>, val keyPageURL: String?) {
    DEEPSEEK("DeepSeek", "api.deepseek.com", "https://api.deepseek.com/chat/completions", listOf("deepseek-chat", "deepseek-reasoner"), "https://platform.deepseek.com/api_keys"),
    QWEN("通义千问", "dashscope.aliyuncs.com", "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions", listOf("qwen-plus", "qwen-max", "qwen-flash", "qwen3.8-max"), "https://bailian.console.aliyun.com/"),
    KIMI("Kimi", "api.moonshot.cn", "https://api.moonshot.cn/v1/chat/completions", listOf("kimi-k3.1-pro", "kimi-k3", "kimi-k3.1-pro-highspeed"), "https://platform.moonshot.cn/console/api-keys"),
    ZHIPU("智谱 GLM", "open.bigmodel.cn", "https://open.bigmodel.cn/api/paas/v4/chat/completions", listOf("glm-5.3", "glm-4.6", "glm-4.7"), "https://open.bigmodel.cn/usercenter/apikeys"),
    SILICONFLOW("硅基流动", "api.siliconflow.cn", "https://api.siliconflow.cn/v1/chat/completions", listOf("deepseek-ai/DeepSeek-V4.1-Flash", "deepseek-ai/DeepSeek-V4-Pro", "zai-org/GLM-5.3"), "https://cloud.siliconflow.cn/account/ak"),
    OPENAI("OpenAI", "api.openai.com", "https://api.openai.com/v1/chat/completions", listOf("gpt-5.4-mini", "gpt-5.4", "gpt-4.1-mini"), "https://platform.openai.com/api-keys"),
    CUSTOM("自定义接口", null, null, emptyList(), null);

    companion object {
        fun matching(endpoint: String): AIProvider? = entries.firstOrNull { it.host != null && endpoint.contains(it.host) }
        val selectable: List<AIProvider> = entries.toList()
    }
}

// ---------------------------------------------------------------------------
// 学习状态与计划（持久化到 Room；结构与 iOS PersistedState 的字段对应）
// ---------------------------------------------------------------------------

@Serializable
data class WordState(
    val hardness: Int = 0,
    val starredAt: Long? = null,
    val meaningOverride: String? = null,
)

@Serializable
data class GrammarState(
    val mastered: Boolean = false,
    val starred: Boolean = false,
    val starredAt: Long? = null,
    val hardness: Int = 0,
    val meaningOverride: String? = null,
)

@Serializable
data class PlanConfig(
    val level: String = "N5",
    val totalLists: Int = 1,
    val sequential: Boolean = false,
    val seed: Long = 0L,
    val createdAt: Long = 0L,
    /** 自定义复习间隔（相对初次记忆的天数），null 使用默认 15/7/4/2/1。 */
    val customReviewOffsets: List<Int>? = null,
    /** 词书 / 精选合集 ID；null 表示按 JLPT 级别划分。 */
    val collectionID: String? = null,
    /** 内置词库版本；null 表示标准词库。 */
    val libraryRaw: String? = null,
) {
    val library: VocabLibrary get() = VocabLibrary.fromRaw(libraryRaw)
    val effectiveReviewOffsets: List<Int>
        get() {
            val list = (customReviewOffsets ?: DEFAULT_REVIEW_OFFSETS).filter { it > 0 }
            return list.ifEmpty { DEFAULT_REVIEW_OFFSETS }
        }

    companion object {
        val DEFAULT_REVIEW_OFFSETS = listOf(15, 7, 4, 2, 1)
    }
}

@Serializable
data class PlanProgress(
    val config: PlanConfig,
    val lists: List<List<String>> = emptyList(),
    val dayDone: Map<String, List<String>> = emptyMap(),
    val known: Map<String, List<String>> = emptyMap(),
    val currentDay: Int = 1,
    val sortMode: SortMode = SortMode.INITIAL,
    val shuffleSeed: Long = 0L,
    /** 计划开始日期（yyyy-MM-dd）；晚于今天时表示计划延后到该日开始显示。 */
    val startDate: String? = null,
)

@Serializable
data class GrammarPlanConfig(
    val level: String = "N5",
    val totalLists: Int = 1,
    val sequential: Boolean = false,
    val seed: Long = 0L,
    val createdAt: Long = 0L,
    val customReviewOffsets: List<Int>? = null,
    val collectionID: String? = null,
    val libraryRaw: String? = null,
) {
    val library: GrammarLibrary get() = GrammarLibrary.fromRaw(libraryRaw)
    val effectiveReviewOffsets: List<Int>
        get() {
            val list = (customReviewOffsets ?: PlanConfig.DEFAULT_REVIEW_OFFSETS).filter { it > 0 }
            return list.ifEmpty { PlanConfig.DEFAULT_REVIEW_OFFSETS }
        }
}

@Serializable
data class GrammarPlanProgress(
    val config: GrammarPlanConfig,
    val lists: List<List<String>> = emptyList(),
    val dayDone: Map<String, List<String>> = emptyMap(),
    val currentDay: Int = 1,
    val sortMode: SortMode = SortMode.INITIAL,
    val shuffleSeed: Long = 0L,
    val startDate: String? = null,
)

@Serializable
data class StudyDayRecord(
    val learned: Int = 0,
    val reviewed: Int = 0,
    val quizCorrect: Int = 0,
    val quizTotal: Int = 0,
    val wordQuizCorrect: Int = 0,
    val wordQuizTotal: Int = 0,
    val grammarQuizCorrect: Int = 0,
    val grammarQuizTotal: Int = 0,
    val grammarLearned: Int = 0,
    val grammarReviewed: Int = 0,
    val wordCheckedIn: Boolean = false,
    val grammarCheckedIn: Boolean = false,
    val wordCheckedPlanKeys: List<String> = emptyList(),
    val grammarCheckedPlanKeys: List<String> = emptyList(),
    val planCheckedIn: Boolean = false,
) {
    val hasActivity: Boolean
        get() = learned > 0 || reviewed > 0 || quizTotal > 0 || grammarLearned > 0 || grammarReviewed > 0
}

@Serializable
data class QuizBucket(val correct: Int = 0, val total: Int = 0) {
    val accuracy: Double get() = if (total > 0) correct.toDouble() / total else 0.0
}

@Serializable
data class AIExplanation(
    val content: String,
    val provider: String? = null,
    val model: String? = null,
    val createdAt: Long = 0L,
    val updatedAt: Long = 0L,
)

@Serializable
data class StudySession(
    val id: String,
    val startedAt: Long,
    val endedAt: Long,
    val durationSeconds: Int,
    val kind: String,
)

@Serializable
data class UserNote(
    val content: String = "",
    val createdAt: Long = 0L,
    val updatedAt: Long = 0L,
    val title: String? = null,
    val tags: List<String>? = null,
    val isPinned: Boolean? = null,
) {
    val displayTitle: String
        get() {
            val clean = title?.trim()?.takeIf { it.isNotEmpty() }
            if (clean != null) return clean
            return derivedTitle(content)
        }

    val effectiveTags: List<String>
        get() = (tags ?: emptyList()).map { it.trim() }.filter { it.isNotEmpty() }

    companion object {
        fun derivedTitle(content: String, fallback: String = "未命名笔记"): String {
            for (raw in content.replace("\r\n", "\n").replace("\r", "\n").split("\n")) {
                var line = raw.trim()
                if (line.isEmpty()) continue
                line = stripBlockMarkdown(line)
                val plain = line.replace(Regex("\\*\\*|__|`|\\*|_|~~|\\[|\\]\\([^)]*\\)|\\[|\\]"), "").trim()
                if (plain.isNotEmpty()) return plain.take(30)
            }
            return fallback
        }

        private fun stripBlockMarkdown(original: String): String {
            var cur = original.trim()
            var changed = true
            while (changed) {
                changed = false
                if (cur.isEmpty()) return ""
                if (cur.startsWith("```")) return ""
                if (Regex("^#{1,6}\\s").containsMatchIn(cur)) { cur = cur.replace(Regex("^#{1,6}\\s+"), ""); changed = true; continue }
                if (cur.startsWith(">")) { cur = cur.drop(1).trim(); changed = true; continue }
                if (Regex("^[-*+]\\s").containsMatchIn(cur)) { cur = cur.replace(Regex("^[-*+]\\s+"), ""); changed = true; continue }
                if (Regex("^\\d{1,3}[.)]\\s").containsMatchIn(cur)) { cur = cur.replace(Regex("^\\d{1,3}[.)]\\s+"), ""); changed = true; continue }
                for (p in listOf("[ ] ", "[x] ", "[X] ")) if (cur.startsWith(p)) { cur = cur.drop(p.length).trim(); changed = true; break }
            }
            return cur
        }
    }
}

@Serializable
data class SentenceAnalysisRecord(
    val sentence: String,
    val reference: String = "",
    val result: String = "",
    val createdAt: Long = 0L,
    val updatedAt: Long = 0L,
)

@Serializable
data class WrongBookEntry(
    val id: String,
    val examID: String? = null,
    val examKey: String? = null,
    val examTitle: String? = null,
    val examTag: String? = null,
    val questionID: String? = null,
    val questionNumber: Int? = null,
    val categoryTitle: String? = null,
    val sectionTitle: String? = null,
    val stem: String? = null,
    val material: String? = null,
    val options: List<String>? = null,
    val correctIndex: Int? = null,
    val selectedIndex: Int? = null,
    val analysis: String? = null,
    val source: String = "",
    val isFavorite: Boolean = false,
    val addedAt: Long = 0L,
)

@Serializable
data class ExamRecord(
    val id: String,
    val examKey: String = "",
    val examTitle: String = "",
    val examTag: String? = null,
    val score: Int = 0,
    val correct: Int = 0,
    val total: Int = 0,
    val elapsedSeconds: Int = 0,
    val finishedAt: Long = 0L,
)

// ---------------------------------------------------------------------------
// 派生/瞬时结构
// ---------------------------------------------------------------------------

data class StudyTask(val id: String, val kind: TaskKind, val listIndex: Int, val done: Boolean) {
    val listNumber: Int get() = listIndex + 1
    val displayName: String get() = "词单$listNumber"
    val actionTitle: String get() = "完成词单${listNumber}的${kind.title}打卡"
}

data class GrammarTask(val id: String, val kind: TaskKind, val listIndex: Int, val done: Boolean) {
    val listNumber: Int get() = listIndex + 1
    val displayName: String get() = "语法$listNumber"
    val actionTitle: String get() = "完成${displayName}的${kind.title}打卡"
}

data class TodayPlanModule(
    val totalTasks: Int,
    val doneTasks: Int,
    val newItems: Int,
    val reviewItems: Int,
    val unit: String,
) {
    val isDone: Boolean get() = totalTasks > 0 && doneTasks >= totalTasks
    val progress: Double get() = if (totalTasks > 0) doneTasks.toDouble() / totalTasks else 0.0
    val itemsText: String
        get() = buildList {
            if (newItems > 0) add("新学 $newItems $unit")
            if (reviewItems > 0) add("复习 $reviewItems $unit")
        }.joinToString(" · ")
}

data class TodayPlanSummary(
    val word: TodayPlanModule? = null,
    val grammar: TodayPlanModule? = null,
    val todayCheckedIn: Boolean = false,
    val deferredNotice: String? = null,
    val hasPlan: Boolean = true,
) {
    val hasTasks: Boolean get() = word != null || grammar != null
    val allDone: Boolean get() {
        val modules = listOfNotNull(word, grammar)
        if (modules.isEmpty()) return todayCheckedIn
        return modules.all { it.isDone }
    }
    val completedTasks: Int get() = listOfNotNull(word, grammar).sumOf { it.doneTasks }
    val totalTasks: Int get() = listOfNotNull(word, grammar).sumOf { it.totalTasks }
    val shortText: String
        get() = when {
            !hasTasks -> "今日无学习任务"
            allDone -> "今日计划已完成"
            else -> "今日计划 $completedTasks / $totalTasks 组"
        }
}

data class PlanSourceOption(
    val subject: PlanSubject,
    val libraryRaw: String,
    val levelRaw: String? = null,
    val collectionId: String? = null,
    val title: String,
    val note: String,
    val total: Int,
    val unit: String,
) {
    val id: String get() = "${subject.name}:$libraryRaw:" + (collectionId?.let { "collection:$it" } ?: "level:${levelRaw ?: ""}")
    val extended: Boolean get() = libraryRaw.equals("extended", ignoreCase = true)
    val countText: String get() = "$total $unit"
}

enum class PlanSubject(val unit: String, val title: String) {
    WORDS("词", "单词"), GRAMMAR("条", "语法");

    val newPlanTitle: String get() = if (this == WORDS) "新建单词计划" else "新建语法计划"
    val collectionSectionTitle: String get() = "词书与合集"
    val countLabel: String get() = if (this == WORDS) "词单数量" else "分组数量"
    val perListTitle: String get() = if (this == WORDS) "每个词单" else "每组约"
    val timesTitle: String get() = if (this == WORDS) "每词单学" else "每组学"
    val groupHeader: String get() = if (this == WORDS) "词单划分" else "语法分组"
    val totalTitle: String get() = if (this == WORDS) "词库共" else "语法共"
    val groupUnit: String get() = if (this == WORDS) "个词单" else "组"
}

internal fun normKey(raw: String?): String = (raw ?: "").replace("_", "").replace("-", "").lowercase()

internal inline fun <reified E : Enum<E>> enumFromRaw(raw: String?): E? {
    val key = normKey(raw)
    if (key.isEmpty()) return null
    return enumValues<E>().firstOrNull { normKey(it.name) == key }
}
