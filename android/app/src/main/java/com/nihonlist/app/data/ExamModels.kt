package com.nihonlist.app.data

import android.content.Context
import android.util.LruCache
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

// MARK: - 内置索引

data class ExamAudioEntry(
    val title: String? = null,
    val tag: String? = null,
    val id: String? = null,
    val repo: String? = null,
    val path: String? = null,
    val bytes: Int? = null,
    val url: String = "",
)

/** 试卷与音频索引：来自内置的 exams_index.json / audio_index.json（对应 iOS ExamStore）。 */
class ExamStore(context: Context) {
    val allExams: List<ExamIndexEntry>
    val audioIndex: Map<String, ExamAudioEntry>

    init {
        var loaded: List<ExamIndexEntry> = emptyList()
        runCatching {
            val raw = context.assets.open("data/exams_index.json").bufferedReader(Charsets.UTF_8).use { it.readText() }
            val obj = JSONObject(raw)
            val list = ArrayList<ExamIndexEntry>()
            val keys = obj.keys()
            while (keys.hasNext()) {
                val key = keys.next()
                val o = obj.optJSONObject(key) ?: continue
                val entry = ExamIndexEntry(
                    title = o.str("title") ?: "",
                    tag = o.str("tag"),
                    type = o.str("type"),
                    id = o.str("id"),
                    isFree = if (o.has("isFree") && !o.isNull("isFree")) o.optBoolean("isFree") else null,
                    mediaId = o.str("mediaId"),
                    bytes = o.int("bytes"),
                    error = o.str("error"),
                ).apply { this.key = key }
                if (entry.isValid) list.add(entry)
            }
            loaded = list
        }
        allExams = loaded.sortedWith(Comparator { a, b ->
            val ra = levelRank(a.tag)
            val rb = levelRank(b.tag)
            if (ra != rb) return@Comparator ra - rb
            val ao = sortOrder(a.title)
            val bo = sortOrder(b.title)
            if (ao.first != bo.first) return@Comparator bo.first - ao.first
            if (ao.second != bo.second) return@Comparator bo.second - ao.second
            b.title.compareTo(a.title)
        })
        var audio: Map<String, ExamAudioEntry> = emptyMap()
        runCatching {
            val raw = context.assets.open("data/audio_index.json").bufferedReader(Charsets.UTF_8).use { it.readText() }
            val obj = JSONObject(raw)
            val map = HashMap<String, ExamAudioEntry>()
            val keys = obj.keys()
            while (keys.hasNext()) {
                val key = keys.next()
                val o = obj.optJSONObject(key) ?: continue
                map[key] = ExamAudioEntry(
                    title = o.str("title"), tag = o.str("tag"), id = o.str("id"), repo = o.str("repo"),
                    path = o.str("path"), bytes = o.int("bytes"), url = o.str("url") ?: "",
                )
            }
            audio = map
        }
        audioIndex = audio
    }

    fun exams(level: String): List<ExamIndexEntry> = allExams.filter { it.tag == level }

    fun audio(forExam: ExamIndexEntry): ExamAudioEntry? = audioIndex[forExam.key]

    companion object {
        val levels = listOf("N5", "N4", "N3", "N2", "N1")

        private fun levelRank(tag: String?): Int = levels.indexOf(tag).let { if (it < 0) levels.size else it }

        private fun sortOrder(title: String): Pair<Int, Int> {
            val parts = title.split("年")
            val year = parts.firstOrNull()?.filter { it.isDigit() }?.toIntOrNull() ?: 0
            var month = 0
            if (parts.size > 1) {
                val rest = parts[1].split("月").firstOrNull() ?: ""
                month = rest.filter { it.isDigit() }.toIntOrNull() ?: 0
            }
            return year to month
        }

        /** 各级别考试时长（秒）。 */
        fun durationSeconds(tag: String?): Int = when (tag) {
            "N1" -> 165 * 60
            "N2" -> 155 * 60
            "N3" -> 110 * 60
            "N4" -> 85 * 60
            "N5" -> 85 * 60
            else -> 120 * 60
        }

        /** 各级别分板块参考用时（分钟）。 */
        fun sectionMinutes(tag: String?, category: ExamCategory): Int = when (tag) {
            "N1" -> when (category) {
                ExamCategory.VOCABULARY -> 30
                ExamCategory.GRAMMAR -> 25
                ExamCategory.READING -> 50
                ExamCategory.LISTENING -> 60
            }
            "N2" -> when (category) {
                ExamCategory.VOCABULARY -> 30
                ExamCategory.GRAMMAR -> 25
                ExamCategory.READING -> 45
                ExamCategory.LISTENING -> 55
            }
            "N3" -> when (category) {
                ExamCategory.VOCABULARY -> 20
                ExamCategory.GRAMMAR -> 20
                ExamCategory.READING -> 40
                ExamCategory.LISTENING -> 30
            }
            "N4", "N5" -> when (category) {
                ExamCategory.VOCABULARY -> 20
                ExamCategory.GRAMMAR -> 15
                ExamCategory.READING -> 30
                ExamCategory.LISTENING -> 20
            }
            else -> when (category) {
                ExamCategory.VOCABULARY -> 25
                ExamCategory.GRAMMAR -> 20
                ExamCategory.READING -> 40
                ExamCategory.LISTENING -> 35
            }
        }
    }
}

// MARK: - 试卷模型

data class ExamDuration(val languageKnowledgeReading: Int? = null, val listening: Int? = null)

data class ExamMeta(
    val title: String? = null,
    val tag: String? = null,
    val listeningNum: Int? = null,
    val readingNum: Int? = null,
    val grammarNum: Int? = null,
    val vocabularyNum: Int? = null,
    val duration: ExamDuration? = null,
    val objectId: String? = null,
    val type: String? = null,
)

/** 试卷 `671` 区里的一个块：dataType 20 = 大题说明，21 = 材料/听力段落，22 = 小题。 */
data class ExamBlock(
    val objectId: String,
    val dataType: Int? = null,
    val questionType: Int? = null,
    val index: Int? = null,
    val title: String? = null,
    val subtitle: String? = null,
    val translation: String? = null,
    val analysis: String? = null,
    var options: List<String>? = null,
    val rightAnswer: String? = null,
    val items: List<String>? = null,
    val mediaId: String? = null,
    val imageId: String? = null,
    val parentId: String? = null,
    val identity: List<String>? = null,
)

/** 单个 block 预计算好的纯文本 / 富文本。 */
data class ExamBlockText(
    val plainTitle: String,
    val lineTitle: String,
    val plainSubtitle: String,
    val plainTranslation: String,
    val plainAnalysis: String,
    val optionLines: List<String>,
    val attributedLineTitle: AnnotatedString,
    val attributedPlainTitle: AnnotatedString,
    val attributedPlainSubtitle: AnnotatedString,
    val attributedOptionLines: List<AnnotatedString>,
)

enum class ExamMode { PRACTICE, EXAM }

enum class ExamCategory(val raw: String, val title: String, val subtitle: String) {
    VOCABULARY("vocabulary", "文字・語彙", "读音、词义与用法"),
    GRAMMAR("grammar", "文法", "句型接续与辨析"),
    READING("reading", "読解", "文章理解与主旨"),
    LISTENING("listening", "聴解", "会话与独白听力");

    companion object {
        fun from(questionType: Int?): ExamCategory = when (questionType ?: 0) {
            in 11..16 -> VOCABULARY
            in 21..23 -> GRAMMAR
            in 31..36 -> READING
            in 41..46 -> LISTENING
            else -> VOCABULARY
        }
    }
}

data class ExamQuestion(val id: String, val number: Int, val block: ExamBlock, val category: ExamCategory)
data class ExamMaterial(val id: String, val block: ExamBlock, val category: ExamCategory)

sealed class ExamOutlineItem {
    abstract val itemId: String

    data class Material(val material: ExamMaterial) : ExamOutlineItem() {
        override val itemId: String get() = "m-${material.id}"
    }

    data class Question(val question: ExamQuestion) : ExamOutlineItem() {
        override val itemId: String get() = "q-${question.id}"
    }
}

data class ExamOutlineSection(
    val id: String,
    val title: String,
    val titleMarkup: String,
    val category: ExamCategory,
    val items: List<ExamOutlineItem>,
)

data class ExamQuestionLocation(val category: ExamCategory, val rowID: String, val materialID: String?, val materialIDForListening: String? = null)

/** 单份试卷（对应 iOS ExamPaper）。 */
class ExamPaper(
    val meta: ExamMeta?,
    val blocks: List<ExamBlock>,
    val outline: List<ExamOutlineSection>,
    val totalQuestions: Int,
    val texts: Map<String, ExamBlockText>,
    val orderedQuestions: List<ExamQuestion>,
    val locationByQuestionID: Map<String, ExamQuestionLocation>,
    val questionIDsByRowID: Map<String, List<String>>,
) {
    fun block(objectId: String): ExamBlock? = blocks.firstOrNull { it.objectId == objectId }

    fun contextFor(questionID: String): ExamQuestionContext? = contextsFor(listOf(questionID))[questionID]

    fun contextsFor(questionIDs: Collection<String>): Map<String, ExamQuestionContext> {
        if (questionIDs.isEmpty()) return emptyMap()
        val wanted = questionIDs.toSet()
        val result = HashMap<String, ExamQuestionContext>()
        for (section in outline) {
            val sectionTitle = examPlainText(section.title)
            var lastMaterial: ExamMaterial? = null
            for (item in section.items) {
                when (item) {
                    is ExamOutlineItem.Material -> lastMaterial = item.material
                    is ExamOutlineItem.Question -> if (item.question.id in wanted) {
                        val q = item.question
                        val mt = lastMaterial?.let { texts[it.id] }
                        val materialText = mt?.let { listOf(it.plainTitle, it.plainSubtitle).filter { s -> s.isNotEmpty() }.joinToString("\n") }
                        val materialMarkup = lastMaterial?.let { m ->
                            listOf(m.block.title ?: "", m.block.subtitle ?: "").filter { it.isNotEmpty() }.joinToString("\n")
                        }
                        val translation = mt?.plainTranslation
                        val subtitleHTML = lastMaterial?.block?.subtitle ?: ""
                        result[q.id] = ExamQuestionContext(
                            sectionTitle = sectionTitle,
                            sectionTitleMarkup = section.titleMarkup,
                            material = materialText?.takeIf { it.isNotEmpty() },
                            materialMarkup = materialMarkup?.takeIf { it.isNotEmpty() },
                            materialTranslation = translation?.takeIf { it.isNotEmpty() },
                            materialID = lastMaterial?.id,
                            subtitleHTML = subtitleHTML.takeIf { it.isNotEmpty() },
                        )
                        if (result.size == wanted.size) return result
                    }
                }
            }
        }
        return result
    }

    fun audioContextFor(questionID: String): ExamAudioContext? {
        val ctx = contextFor(questionID) ?: return null
        val materialID = ctx.materialID
        if (materialID.isNullOrEmpty()) return null
        return ExamAudioContext(materialID, ctx.subtitleHTML ?: "")
    }

    companion object {
        /** 解析试卷 JSON（`670` 试卷元信息、`671` 题目块）。 */
        fun parse(jsonText: String): ExamPaper? {
            return runCatching {
                val root = JSONObject(jsonText)
                if (!root.has("671")) return null
                val metaArr = root.optJSONArray("670")
                val meta = if (metaArr != null && metaArr.length() > 0) parseMeta(metaArr.optJSONObject(0)) else null
                val arr = root.optJSONArray("671") ?: JSONArray()
                val blocks = ArrayList<ExamBlock>(arr.length())
                for (i in 0 until arr.length()) {
                    val o = arr.optJSONObject(i) ?: continue
                    blocks.add(parseBlock(o))
                }
                enrichListeningOptions(blocks)

                val texts = HashMap<String, ExamBlockText>(blocks.size)
                for (b in blocks) {
                    val title = b.title ?: ""
                    val subtitle = b.subtitle ?: ""
                    texts[b.objectId] = ExamBlockText(
                        plainTitle = examPlainText(title),
                        lineTitle = examSingleLine(title),
                        plainSubtitle = examPlainText(subtitle),
                        plainTranslation = examPlainText(b.translation ?: ""),
                        plainAnalysis = examPlainText(b.analysis ?: ""),
                        optionLines = (b.options ?: emptyList()).map { examSingleLine(it) },
                        attributedLineTitle = examAttributedText(title),
                        attributedPlainTitle = examAttributedText(title),
                        attributedPlainSubtitle = examAttributedText(subtitle),
                        attributedOptionLines = (b.options ?: emptyList()).map { examAttributedText(it, singleLine = true) },
                    )
                }
                val built = buildOutline(blocks)
                val index = buildQuestionIndex(built.first)
                ExamPaper(
                    meta = meta,
                    blocks = blocks,
                    outline = built.first,
                    totalQuestions = built.second,
                    texts = texts,
                    orderedQuestions = index.first,
                    locationByQuestionID = index.second,
                    questionIDsByRowID = index.third,
                )
            }.getOrNull()
        }

        private fun parseMeta(o: JSONObject?): ExamMeta? {
            if (o == null) return null
            val d = o.optJSONObject("duration")
            return ExamMeta(
                title = o.str("title"), tag = o.str("tag"),
                listeningNum = o.int("listeningNum"), readingNum = o.int("readingNum"),
                grammarNum = o.int("grammarNum"), vocabularyNum = o.int("vocabularyNum"),
                duration = d?.let { ExamDuration(it.int("languageKnowledgeReading"), it.int("listening")) },
                objectId = o.str("objectId"), type = o.str("type"),
            )
        }

        private fun strList(o: JSONObject, name: String): List<String>? {
            val a = o.optJSONArray(name) ?: return null
            val list = ArrayList<String>(a.length())
            for (i in 0 until a.length()) {
                val v = a.opt(i)
                list.add(
                    when (v) {
                        null, JSONObject.NULL -> ""
                        is String -> v
                        is Number -> {
                            // 个别试卷选项为整数（1, 2, 3…）
                            if (v is Double && v == Math.floor(v)) v.toLong().toString() else v.toString()
                        }
                        else -> v.toString()
                    }
                )
            }
            return list
        }

        private fun parseBlock(o: JSONObject): ExamBlock = ExamBlock(
            objectId = o.str("objectId") ?: "",
            dataType = o.int("dataType"),
            questionType = o.int("questionType"),
            index = o.int("index"),
            title = o.str("title"),
            subtitle = o.str("subtitle"),
            translation = o.str("translation"),
            analysis = o.str("analysis"),
            options = strList(o, "options"),
            rightAnswer = o.str("rightAnswer"),
            items = strList(o, "items"),
            mediaId = o.str("mediaId"),
            imageId = o.str("imageId"),
            parentId = o.str("parentId"),
            identity = strList(o, "identity"),
        )

        private fun isPlaceholderOption(raw: String): Boolean {
            val trimmed = raw.trim()
            if (trimmed.isEmpty()) return true
            val placeholders = setOf("1", "2", "3", "4", "１", "２", "３", "４", "①", "②", "③", "④", "⑴", "⑵", "⑶", "⑷", "❶", "❷", "❸", "❹")
            if (trimmed in placeholders) return true
            if (trimmed.length <= 2) {
                val first = trimmed[0]
                if (optionIndex(first) != null) {
                    return trimmed.drop(1).all { it in ".．、:：)）" }
                }
            }
            return false
        }

        private fun optionIndex(ch: Char): Int? = when (ch) {
            '1', '１', '①', '⑴', '❶' -> 1
            '2', '２', '②', '⑵', '❷' -> 2
            '3', '３', '③', '⑶', '❸' -> 3
            '4', '４', '④', '⑷', '❹' -> 4
            else -> null
        }

        private fun numberedOptions(html: String, count: Int): List<String>? {
            if (count <= 0) return null
            val lines = examPlainText(html).split("\n").map { it.trim() }.filter { it.isNotEmpty() }
            if (lines.size < count) return null
            val found = arrayOfNulls<String>(count)
            var upperBound = lines.size - 1
            for (number in count downTo 1) {
                var matched: Pair<Int, String>? = null
                if (upperBound >= 0) {
                    for (lineIndex in upperBound downTo 0) {
                        val text = optionText(lines[lineIndex], number)
                        if (text != null) {
                            matched = lineIndex to text
                            break
                        }
                    }
                }
                if (matched == null) return null
                found[number - 1] = matched.second
                upperBound = matched.first - 1
            }
            val result = found.filterNotNull()
            return if (result.size == count) result else null
        }

        private fun optionText(line: String, number: Int): String? {
            if (line.isEmpty()) return null
            if (optionIndex(line[0]) != number) return null
            var rest = line.drop(1).trim { it in " \t\u3000.．、:：)）" }
            if (rest.isNotEmpty() && rest[0] in ".．、:：)）") {
                rest = rest.drop(1).trim()
            }
            if (rest.isEmpty()) return null
            return rest
        }

        private fun enrichListeningOptions(blocks: MutableList<ExamBlock>) {
            val indexByID = HashMap<String, Int>(blocks.size)
            for ((i, b) in blocks.withIndex()) if (b.objectId.isNotEmpty()) indexByID[b.objectId] = i
            val materialIndexByQuestion = HashMap<String, Int>()
            for ((i, b) in blocks.withIndex()) {
                b.items?.forEach { childID -> materialIndexByQuestion[childID] = i }
            }
            for (i in blocks.indices) {
                val block = blocks[i]
                if (block.dataType != 22) continue
                if (ExamCategory.from(block.questionType) != ExamCategory.LISTENING) continue
                val current = block.options ?: continue
                if (current.isEmpty() || !current.all { isPlaceholderOption(it) }) continue
                val materialIndex = materialIndexByQuestion[block.objectId]
                    ?: block.parentId?.let { indexByID[it] }
                val parsed = materialIndex?.let { numberedOptions(blocks[it].subtitle ?: "", current.size) }
                blocks[i] = block.copy(
                    options = when {
                        parsed != null -> parsed
                        !block.imageId.isNullOrEmpty() -> List(current.size) { "" }
                        else -> List(current.size) { "录音选项（原文暂缺）" }
                    }
                )
            }
        }

        private fun buildOutline(blocks: List<ExamBlock>): Pair<List<ExamOutlineSection>, Int> {
            val byID = HashMap<String, ExamBlock>()
            for (b in blocks) if (b.objectId.isNotEmpty()) byID[b.objectId] = b
            val headers = blocks.filter { it.dataType == 20 }
            val result = ArrayList<ExamOutlineSection>()
            var number = 0
            for (category in ExamCategory.entries) {
                val catHeaders = headers
                    .filter { ExamCategory.from(it.questionType) == category }
                    .sortedBy { it.index ?: 0 }
                for (header in catHeaders) {
                    val items = ArrayList<ExamOutlineItem>()
                    for (childID in header.items ?: emptyList()) {
                        val child = byID[childID] ?: continue
                        if (child.dataType == 22) {
                            number += 1
                            items.add(ExamOutlineItem.Question(ExamQuestion(child.objectId, number, child, category)))
                        } else if (child.dataType == 21) {
                            items.add(ExamOutlineItem.Material(ExamMaterial(child.objectId, child, category)))
                            for (qid in child.items ?: emptyList()) {
                                val q = byID[qid] ?: continue
                                if (q.dataType != 22) continue
                                number += 1
                                items.add(ExamOutlineItem.Question(ExamQuestion(q.objectId, number, q, category)))
                            }
                        }
                    }
                    val rawTitle = header.title ?: ""
                    result.add(ExamOutlineSection(header.objectId, examPlainText(rawTitle), rawTitle, category, items))
                }
            }
            return result to number
        }

        private fun buildQuestionIndex(
            outline: List<ExamOutlineSection>,
        ): Triple<List<ExamQuestion>, Map<String, ExamQuestionLocation>, Map<String, List<String>>> {
            val questions = ArrayList<ExamQuestion>()
            val locations = HashMap<String, ExamQuestionLocation>()
            val rows = HashMap<String, MutableList<String>>()
            for (section in outline) {
                var lastMaterialID: String? = null
                for (item in section.items) {
                    when (item) {
                        is ExamOutlineItem.Material -> lastMaterialID = item.material.id
                        is ExamOutlineItem.Question -> {
                            val q = item.question
                            questions.add(q)
                            val rowID = if (section.category == ExamCategory.LISTENING && lastMaterialID != null) "lg-$lastMaterialID" else "q-${q.id}"
                            locations[q.id] = ExamQuestionLocation(section.category, rowID, lastMaterialID)
                            rows.getOrPut(rowID) { ArrayList() }.add(q.id)
                            if (section.category != ExamCategory.LISTENING && lastMaterialID != null) {
                                rows.getOrPut("m-$lastMaterialID") { ArrayList() }.add(q.id)
                            }
                        }
                    }
                }
            }
            return Triple(questions, locations, rows)
        }
    }
}

private fun JSONObject.str(name: String): String? = if (has(name) && !isNull(name)) optString(name) else null
private fun JSONObject.int(name: String): Int? = if (has(name) && !isNull(name)) runCatching { optInt(name) }.getOrNull() else null

// MARK: - 文本工具（对应 iOS examPlainText / examSingleLine / examAttributedText）

private object ExamTextRegex {
    val tagRules: List<Pair<Regex, String>> = listOf(
        Regex("<br\\s*/?>", RegexOption.IGNORE_CASE) to "\n",
        Regex("</p\\s*>", RegexOption.IGNORE_CASE) to "\n",
        Regex("</div\\s*>", RegexOption.IGNORE_CASE) to "\n",
        Regex("</li\\s*>", RegexOption.IGNORE_CASE) to "\n",
        Regex("<[^>]+>") to "",
    )
    val spaces = Regex("[ \\t]+")
    val newlines = Regex("\n+")
    val underlineOpen = Regex("<u(?:\\s[^>]*)?>", RegexOption.IGNORE_CASE)
    val underlineClose = Regex("</u\\s*>", RegexOption.IGNORE_CASE)
    val markupTag = Regex("<[^>]+>")
    val blockBreak = Regex("<br\\s*/?>|</p\\s*>|</div\\s*>|</li\\s*>", RegexOption.IGNORE_CASE)
    val numericEntity = Regex("&#(?:([xX][0-9A-Fa-f]+)|([0-9]+));")
    val rubyFallback = Regex("<rp(?:\\s[^>]*)?>.*?</rp>", setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL))
    val controlCharacters = Regex("[\\u0001-\\u0008\\u000B\\u000C\\u000E-\\u001F\\u007F-\\u009F]")
    val zeroWidthCharacters = Regex("[\\u200B-\\u200D\\uFEFF]")

    fun decodeNumericEntities(text: String): String {
        if (!text.contains("&#")) return text
        return numericEntity.replace(text) { m ->
            val hex = m.groupValues[1]
            val dec = m.groupValues[2]
            val value = try {
                if (hex.isNotEmpty()) hex.substring(1).toInt(16) else dec.toInt(10)
            } catch (_: Throwable) {
                -1
            }
            if (value > 0 && value <= 0x10FFFF && !(value in 0xD800..0xDFFF)) String(Character.toChars(value)) else m.value
        }
    }
}

/** 把试卷里的简单 HTML 转成可读纯文本。 */
fun examPlainText(raw: String): String = examCleanedText(raw, stripsMarkup = true)

/** 单行文本（题干、选项）：段落合并为空格。 */
fun examSingleLine(raw: String): String = examSingleLineText(examPlainText(raw))

private fun examSingleLineText(plainText: String): String =
    ExamTextRegex.newlines.replace(plainText, " ").trim()

private fun examCleanedText(raw: String, stripsMarkup: Boolean): String {
    if (raw.isEmpty()) return ""
    var s = raw
    if (stripsMarkup) {
        s = ExamTextRegex.rubyFallback.replace(s, "")
        for ((regex, replacement) in ExamTextRegex.tagRules) s = regex.replace(s, replacement)
    }
    val entities = listOf(
        "&nbsp;" to " ", "&emsp;" to " ", "&ensp;" to " ", "&#160;" to " ",
        "&amp;" to "&", "&lt;" to "<", "&gt;" to ">", "&quot;" to "\"",
        "&#39;" to "'", "&apos;" to "'", "&mdash;" to "—", "&hellip;" to "…",
    )
    for ((k, v) in entities) s = s.replace(k, v)
    s = ExamTextRegex.decodeNumericEntities(s)
    s = s.replace("\r\n", "\n").replace("\r", "\n")
    s = ExamTextRegex.controlCharacters.replace(s, " ")
    s = ExamTextRegex.zeroWidthCharacters.replace(s, "")
    val lines = s.split("\n").map { line ->
        val normalized = line.replace('\u00A0', ' ').replace('\u3000', ' ')
        ExamTextRegex.spaces.replace(normalized, " ").trim()
    }
    val output = ArrayList<String>()
    var lastEmpty = true
    for (line in lines) {
        if (line.isEmpty()) {
            if (!lastEmpty && output.isNotEmpty()) output.add("")
            lastEmpty = true
        } else {
            output.add(line)
            lastEmpty = false
        }
    }
    return output.joinToString("\n").trim()
}

private const val MARK_OPEN = "\uE001U\uE001"
private const val MARK_CLOSE = "\uE001/U\uE001"
private const val MARK_SPACE = "\uE000"

private fun markedTextFrom(raw: String): String {
    var s = raw.replace("\uE000", "").replace("\uE001", "")
    s = ExamTextRegex.rubyFallback.replace(s, "")
    val matches = ExamTextRegex.markupTag.findAll(s).toList()
    val out = StringBuilder(s.length)
    var depth = 0
    var cursor = 0
    fun appendText(from: Int, to: Int) {
        if (from >= to) return
        var text = s.substring(from, to)
        if (depth > 0) {
            text = text
                .replace("&nbsp;", MARK_SPACE)
                .replace("&#160;", MARK_SPACE)
                .replace(Regex("&#xA0;", RegexOption.IGNORE_CASE), MARK_SPACE)
                .replace("\u00A0", MARK_SPACE)
        }
        out.append(text)
    }
    for (m in matches) {
        if (cursor < m.range.first) appendText(cursor, m.range.first)
        val tag = m.value
        if (ExamTextRegex.underlineOpen.matches(tag)) {
            if (depth == 0) out.append(MARK_OPEN)
            depth += 1
        } else if (ExamTextRegex.underlineClose.matches(tag)) {
            if (depth > 0) {
                depth -= 1
                if (depth == 0) out.append(MARK_CLOSE)
            }
        } else if (ExamTextRegex.blockBreak.matches(tag)) {
            out.append("\n")
        }
        cursor = m.range.last + 1
    }
    if (cursor < s.length) appendText(cursor, s.length)
    if (depth > 0) out.append(MARK_CLOSE)
    return out.toString()
}

private fun attributedFromMarked(text: String): AnnotatedString = buildAnnotatedString {
    var depth = 0
    var i = 0
    while (i < text.length) {
        if (text.startsWith(MARK_OPEN, i)) {
            depth += 1
            i += MARK_OPEN.length
        } else if (text.startsWith(MARK_CLOSE, i)) {
            depth = maxOf(0, depth - 1)
            i += MARK_CLOSE.length
        } else {
            val nextOpen = text.indexOf(MARK_OPEN, i).let { if (it < 0) text.length else it }
            val nextClose = text.indexOf(MARK_CLOSE, i).let { if (it < 0) text.length else it }
            val end = minOf(nextOpen, nextClose)
            if (end > i) {
                val chunk = text.substring(i, end).replace(MARK_SPACE, " ")
                val start = length
                append(chunk)
                if (depth > 0) addStyle(SpanStyle(textDecoration = androidx.compose.ui.text.style.TextDecoration.Underline), start, length)
            }
            if (end == text.length) break
            i = end
        }
    }
}

private val attributedCache = LruCache<String, AnnotatedString>(3000)

/** 保留 `<u>…</u>` 下划线样式的富文本。 */
fun examAttributedText(raw: String, singleLine: Boolean = false): AnnotatedString {
    if (raw.isEmpty()) return AnnotatedString("")
    val cacheKey = (if (singleLine) "1:" else "0:") + raw
    attributedCache.get(cacheKey)?.let { return it }
    val marked = markedTextFrom(raw)
    val cleaned = examCleanedText(marked, stripsMarkup = false)
    val plain = if (singleLine) examSingleLineText(cleaned) else cleaned
    val result = attributedFromMarked(plain)
    attributedCache.put(cacheKey, result)
    return result
}

// MARK: - 题目上下文

data class ExamQuestionContext(
    val sectionTitle: String,
    val sectionTitleMarkup: String,
    val material: String?,
    val materialMarkup: String?,
    val materialTranslation: String?,
    val materialID: String?,
    val subtitleHTML: String?,
)

data class ExamAudioContext(val materialID: String, val subtitleHTML: String)

// MARK: - 练习作答记录（仅保存在本机）

/** 每套试卷的作答记录：examId → questionId → 选项下标（对应 iOS ExamProgressStore，SQLite exam_answers 表）。 */
class ExamProgressStore(context: Context) {
    private val app = context.applicationContext
    private val prefs = app.getSharedPreferences("exam_progress", Context.MODE_PRIVATE)
    private val json = Json { ignoreUnknownKeys = true }
    private val _answers = MutableStateFlow<Map<String, Map<String, Int>>>(emptyMap())
    val answers: StateFlow<Map<String, Map<String, Int>>> = _answers

    init {
        runCatching {
            prefs.getString("answers", null)?.let { raw ->
                _answers.value = json.decodeFromString<Map<String, Map<String, Int>>>(raw)
            }
        }
    }

    fun answer(examID: String, questionID: String): Int? = _answers.value[examID]?.get(questionID)
    fun answeredCount(examID: String): Int = _answers.value[examID]?.size ?: 0
    val totalAnswered: Int get() = _answers.value.values.sumOf { it.size }

    fun setAnswer(examID: String, questionID: String, option: Int) {
        if (_answers.value[examID]?.get(questionID) == option) return
        val next = _answers.value.toMutableMap()
        val m = (next[examID] ?: emptyMap()).toMutableMap()
        m[questionID] = option
        next[examID] = m
        _answers.value = next
        persistAsync()
    }

    fun reset(examID: String) {
        if (!_answers.value.containsKey(examID)) return
        _answers.value = _answers.value - examID
        persistAsync()
    }

    fun resetAll() {
        _answers.value = emptyMap()
        persistAsync()
    }

    fun replaceAll(newAnswers: Map<String, Map<String, Int>>) {
        if (_answers.value == newAnswers) return
        _answers.value = newAnswers
        persistAsync()
    }

    private fun persistAsync() {
        val snapshot = _answers.value
        Thread {
            runCatching {
                prefs.edit().putString("answers", json.encodeToString(snapshot)).apply()
            }
        }.start()
    }
}

// MARK: - 考试暂停会话

@Serializable
data class ExamSessionSnapshot(
    val answers: Map<String, Int> = emptyMap(),
    val remainingSeconds: Int,
    val currentQuestionID: String? = null,
    val scrollRowID: String? = null,
    val expandedCategories: List<String> = emptyList(),
)

/** 独立保存考试模式暂停中的会话，键为试卷 ID（对应 iOS ExamSessionStore，exam-sessions.json）。 */
class ExamSessionStore(context: Context) {
    private val file = File(context.applicationContext.filesDir, "exam-sessions.json")
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }
    private val _sessions = MutableStateFlow<Map<String, ExamSessionSnapshot>>(emptyMap())
    val sessions: StateFlow<Map<String, ExamSessionSnapshot>> = _sessions

    init {
        runCatching {
            if (file.exists()) _sessions.value = json.decodeFromString<Map<String, ExamSessionSnapshot>>(file.readText())
        }
    }

    fun session(examID: String): ExamSessionSnapshot? = _sessions.value[examID]

    fun save(examID: String, snapshot: ExamSessionSnapshot) {
        if (examID.isEmpty() || _sessions.value[examID] == snapshot) return
        _sessions.value = _sessions.value + (examID to snapshot)
        persistAsync()
    }

    fun remove(examID: String) {
        if (examID.isEmpty() || !_sessions.value.containsKey(examID)) return
        _sessions.value = _sessions.value - examID
        persistAsync()
    }

    fun replaceAll(newSessions: Map<String, ExamSessionSnapshot>) {
        _sessions.value = newSessions
        persistAsync()
    }

    fun removeAll() {
        _sessions.value = emptyMap()
        persistAsync()
    }

    private fun persistAsync() {
        val snapshot = _sessions.value
        Thread {
            runCatching {
                file.parentFile?.mkdirs()
                file.writeText(json.encodeToString(snapshot))
            }
        }.start()
    }
}