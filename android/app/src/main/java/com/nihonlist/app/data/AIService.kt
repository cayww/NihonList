package com.nihonlist.app.data

import com.nihonlist.app.data.prefs.AppSettings
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import java.net.HttpURLConnection
import java.net.SocketTimeoutException
import java.net.URL
import java.net.UnknownHostException
import java.net.ConnectException

/** AI 响应的用户可见错误（文案与 iOS AIService 一致）。 */
class AIError(message: String) : Exception(message)

/**
 * AI 释义（对应 iOS Services/AIService.swift）：OpenAI 兼容 Chat Completions 接口。
 * 提示词、错误文案与 iOS 端逐字一致。
 */
object AIService {
    private val json = Json { ignoreUnknownKeys = true; isLenient = true }

    private const val SYSTEM_PROMPT = "你是日语词典助手。请用简体中文简洁解释用户给出的日语单词。只返回 Markdown 正文（可用 ## 小标题、无序列表、加粗），不要用代码块围栏包裹，不要输出 Markdown 之外的任何开场白或结语。内容包含：读音、词性、核心含义、1-2 个常用搭配或例句、容易混淆的点。控制在 200 字以内，不确定的内容请明说，不要编造。"
    private const val GRAMMAR_SYSTEM_PROMPT = "你是日语语法助手。请用简体中文简洁解释用户给出的日语语法。只返回 Markdown 正文（可用 ## 小标题、无序列表、加粗），不要用代码块围栏包裹，不要输出 Markdown 之外的任何开场白或结语。内容包含：核心含义、接续方式、使用条件与注意点、1-2 个简短例句（附中文翻译）、容易混淆的相近语法。控制在 300 字以内，不确定的内容请明说，不要编造。"
    private const val EXAM_SYSTEM_PROMPT = "你是 JLPT 真题解析助手。请用简体中文简洁解析用户给出的日语考试题目。只返回 Markdown 正文（可用 ## 小标题、无序列表、加粗），不要用代码块围栏包裹，不要输出 Markdown 之外的任何开场白或结语。内容包含：正确答案与中文意思、解题思路、涉及的重点词汇或语法、容易出错的地方；若题目附有材料或听力原文，请结合内容说明。控制在 300 字以内，不确定的内容请明说，不要编造。"
    private const val SENTENCE_SYSTEM_PROMPT = "你是日语句子结构分析助手。请用简体中文拆解用户给出的日语句子（尤其是长难句）。只返回 Markdown 正文（可用 ## 小标题、无序列表、加粗），不要用代码块围栏包裹，不要输出 Markdown 之外的任何开场白或结语。内容包含：整句中文翻译、主干结构（主语 / 谓语 / 宾语等）、修饰成分与从句关系、逗号或助词切分、关键语法与易混点。控制在 400 字以内，不确定的内容请明说，不要编造。"

    fun isConfigured(settings: AppSettings): Boolean {
        val endpoint = settings.aiEndpoint.trim()
        val model = settings.aiModel.trim()
        return endpoint.isNotEmpty() && model.isNotEmpty() && settings.aiApiKey.isNotBlank()
    }

    fun summary(settings: AppSettings): String = if (isConfigured(settings)) "已配置" else "未配置"

    fun isAllowedEndpoint(raw: String): Boolean {
        val url = runCatching { URL(raw) }.getOrNull() ?: return false
        val scheme = url.protocol.lowercase()
        if (scheme == "https") return true
        if (scheme != "http") return false
        val host = url.host.lowercase()
        return host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]"
    }

    fun normalizedEndpoint(raw: String): String {
        var value = raw.trim().trimEnd('/')
        if (value.endsWith("/chat/completions")) return value
        val url = runCatching { URL(value) }.getOrNull()
        val path = url?.path.orEmpty()
        return if (url != null && (path.isEmpty() || path == "/")) "$value/v1/chat/completions" else "$value/chat/completions"
    }

    /** 针对单词的 AI 释义。 */
    suspend fun explainWord(word: VocabWord, meaning: String, settings: AppSettings): Result<String> = runCatching {
        val parts = ArrayList<String>()
        parts.add("单词：${word.w}")
        parts.add("假名：${word.k}")
        if (meaning.trim().isNotEmpty()) parts.add("现有释义：$meaning")
        if (!word.p.isNullOrEmpty()) parts.add("词性：${word.p}")
        chatCompletion(SYSTEM_PROMPT, parts.joinToString("\n"), settings)
    }

    /** 针对语法条目的 AI 释义。 */
    suspend fun explainGrammar(point: GrammarPoint, senseIdx: Int? = null, settings: AppSettings): Result<String> = runCatching {
        val parts = ArrayList<String>()
        parts.add("语法：${point.pattern}")
        parts.add("级别：${point.level}")
        val displayMeaning = point.meaning.ifEmpty { point.senses.firstOrNull()?.meaning.orEmpty() }
        if (point.category.isNotEmpty()) parts.add("分类：${point.category}")
        if (displayMeaning.isNotEmpty()) parts.add("现有释义：$displayMeaning")
        if (senseIdx != null && senseIdx in point.senses.indices) {
            val sense = point.senses[senseIdx]
            val items = ArrayList<String>()
            if (sense.meaning.isNotEmpty()) items.add("含义：${sense.meaning}")
            if (sense.connection.isNotEmpty()) items.add("接续：${sense.connection}")
            if (sense.explainCN.isNotEmpty()) items.add("说明：${sense.explainCN}")
            if (sense.attentionCN.isNotEmpty()) items.add("注意：${sense.attentionCN}")
            val ex = sense.examples.firstOrNull()
            if (ex != null && ex.jp.isNotEmpty()) items.add("例句：${ex.jp}（${ex.zh}）")
            if (items.isNotEmpty()) parts.add("用法${senseIdx + 1}：" + items.joinToString("；"))
        }
        chatCompletion(GRAMMAR_SYSTEM_PROMPT, parts.joinToString("\n"), settings)
    }

    /** 日语句子结构 / 长难句拆解。 */
    suspend fun analyzeSentence(sentence: String, reference: String?, settings: AppSettings): String {
        val trimmed = sentence.trim()
        val parts = ArrayList<String>()
        parts.add("日语句子：${trimmed.take(1500)}")
        if (!reference.isNullOrBlank()) parts.add("参考译文：${reference.trim().take(800)}")
        return chatCompletion(SENTENCE_SYSTEM_PROMPT, parts.joinToString("\n"), settings)
    }


    /** 针对 JLPT 真题单题的 AI 解析（练习模式或考试交卷后使用）。 */
    suspend fun explainExam(
        examTitle: String,
        examTag: String?,
        question: ExamQuestion,
        material: String?,
        selected: Int?,
        correct: Int,
        settings: AppSettings,
    ): String {
        val parts = ArrayList<String>()
        parts.add("试卷：$examTitle")
        parts.add("级别：JLPT ${examTag ?: ""}")
        parts.add("板块：${question.category.title}")
        parts.add("题号：${question.number}")
        val text = examPlainText(question.block.title ?: "")
        if (text.isNotEmpty()) parts.add("题干：$text")
        val options = (question.block.options ?: emptyList()).map { examSingleLine(it) }
        options.forEachIndexed { idx, option -> parts.add("选项 ${idx + 1}：$option") }
        if (!material.isNullOrEmpty()) parts.add("相关材料/原文：${material.take(1200)}")
        if (selected != null && selected in options.indices) parts.add("用户选择：选项 ${selected + 1}")
        if (correct in options.indices) parts.add("正确答案：选项 ${correct + 1}（${options[correct]}）")
        val analysis = examPlainText(question.block.analysis ?: "")
        if (analysis.isNotEmpty()) parts.add("现有解析：${analysis.take(600)}")
        return chatCompletion(EXAM_SYSTEM_PROMPT, parts.joinToString("\n"), settings)
    }

    /** 设置页「测试连接」。 */
    suspend fun testConnection(settings: AppSettings): String =
        chatCompletion("你是连接测试助手，只回复用户要求的内容。", "请只回复：OK", settings)

    /** 兼容第一版调用：按单词提示词模板发送自由 prompt（后续页面改造后移除）。 */
    suspend fun explain(settings: AppSettings, prompt: String): Result<String> = withContext(Dispatchers.IO) {
        runCatching { chatCompletion(SYSTEM_PROMPT, prompt, settings) }
    }

    /** 兼容第一版调用（语法）。 */
    suspend fun explainGrammarLegacy(settings: AppSettings, prompt: String): Result<String> = withContext(Dispatchers.IO) {
        runCatching { chatCompletion(GRAMMAR_SYSTEM_PROMPT, prompt, settings) }
    }

    private suspend fun chatCompletion(instructions: String, prompt: String, settings: AppSettings): String = withContext(Dispatchers.IO) {
        val key = settings.aiApiKey.trim()
        if (key.isEmpty()) throw AIError("请先填写 API Key")
        val endpoint = normalizedEndpoint(settings.aiEndpoint)
        if (!isAllowedEndpoint(endpoint)) throw AIError("接口地址仅支持 https（本机调试地址除外）")
        val model = settings.aiModel.trim()
        if (model.isEmpty()) throw AIError("请填写模型名称")

        val body = buildJsonObject {
            put("model", model)
            putJsonArray("messages") {
                addJsonObject { put("role", "system"); put("content", instructions) }
                addJsonObject { put("role", "user"); put("content", prompt) }
            }
            put("stream", false)
        }.toString()

        val conn: HttpURLConnection
        try {
            conn = (URL(endpoint).openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                connectTimeout = 15_000
                readTimeout = 45_000
                doOutput = true
                setRequestProperty("Content-Type", "application/json")
                setRequestProperty("Authorization", "Bearer $key")
            }
        } catch (e: Exception) {
            throw AIError("网络请求失败：${e.localizedMessage ?: ""}")
        }
        val text: String
        val code: Int
        try {
            conn.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
            code = conn.responseCode
            text = (if (code in 200..299) conn.inputStream else conn.errorStream)?.bufferedReader(Charsets.UTF_8)?.use { it.readText() }.orEmpty()
        } catch (e: SocketTimeoutException) {
            throw AIError("请求超时")
        } catch (e: UnknownHostException) {
            throw AIError("网络连接失败")
        } catch (e: ConnectException) {
            throw AIError("网络连接失败")
        } catch (e: Exception) {
            throw AIError("网络请求失败：${e.localizedMessage ?: ""}")
        } finally {
            conn.disconnect()
        }
        if (code !in 200..299) {
            val parsed = runCatching { json.parseToJsonElement(text).jsonObject }.getOrNull()
            val message = parsed?.get("error")?.let { err ->
                runCatching { err.jsonObject["message"]?.jsonPrimitive?.content }.getOrNull()
            } ?: parsed?.get("message")?.jsonPrimitive?.content
            if (!message.isNullOrEmpty()) throw AIError(message)
            throw AIError("请求失败（HTTP $code）")
        }
        val content = runCatching {
            json.parseToJsonElement(text).jsonObject["choices"]!!.jsonArray[0].jsonObject["message"]!!.jsonObject["content"]!!.jsonPrimitive.content
        }.getOrNull()?.trim()
        if (content.isNullOrEmpty()) throw AIError("接口无响应")
        content
    }
}
