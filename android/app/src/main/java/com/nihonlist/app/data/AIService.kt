package com.nihonlist.app.data

import com.nihonlist.app.data.prefs.AppSettings
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import java.net.HttpURLConnection
import java.net.URL

/**
 * AI 释义（对应 iOS Services/AIService.swift）：OpenAI 兼容的 chat/completions 接口。
 * 支持 DeepSeek / 通义千问 / Kimi / 智谱 / 硅基流动 / OpenAI 与自定义地址，按接口域名自动识别服务商。
 */
object AIService {
    private val json = Json { ignoreUnknownKeys = true; isLenient = true }

    fun summary(settings: AppSettings): String = settings.aiSummary

    fun wordPrompt(word: VocabWord, meaning: String): String =
        "请用简体中文简明解释日语单词「${word.w}」（读音：${word.k}，现行释义：$meaning）。\n" +
            "请按以下格式输出：\n【核心含义】一句话说明\n【词性/用法】...\n【易混辨析】如果有，列出 1-2 个近义词或易混词的区别\n【例句】1 个日语例句及中文翻译。\n不要输出多余客套话。"

    fun grammarPrompt(point: GrammarPoint, meaning: String): String =
        "请用简体中文讲解日语语法「${point.pattern}」（JLPT ${point.level}，简述：$meaning）。\n" +
            "请按以下格式输出：\n【接续】...\n【核心意思】...\n【使用注意】...\n【例句】2 个日语例句及中文翻译。"

    suspend fun explain(settings: AppSettings, prompt: String): Result<String> = withContext(Dispatchers.IO) {
        runCatching {
            require(settings.aiEndpoint.isNotBlank()) { "请先在设置中填写 AI 接口地址" }
            require(settings.aiModel.isNotBlank()) { "请先在设置中填写模型名称" }
            val conn = (URL(settings.aiEndpoint).openConnection() as HttpURLConnection).apply {
                connectTimeout = 15_000
                readTimeout = 60_000
                requestMethod = "POST"
                doOutput = true
                setRequestProperty("Content-Type", "application/json; charset=utf-8")
                if (settings.aiApiKey.isNotBlank()) setRequestProperty("Authorization", "Bearer ${settings.aiApiKey}")
            }
            val body = buildJsonObject {
                put("model", settings.aiModel)
                put("stream", false)
                putJsonArray("messages") {
                    addJsonObject {
                        put("role", "system")
                        put("content", "你是一名严谨的日语教师，用简体中文回答。")
                    }
                    addJsonObject {
                        put("role", "user")
                        put("content", prompt)
                    }
                }
            }
            conn.outputStream.use { it.write(body.toString().toByteArray(Charsets.UTF_8)) }
            val code = conn.responseCode
            val text = (if (code in 200..299) conn.inputStream else conn.errorStream)?.bufferedReader(Charsets.UTF_8)?.use { it.readText() }.orEmpty()
            if (code !in 200..299) error("AI 请求失败（HTTP $code）${text.take(120)}")
            val root = json.parseToJsonElement(text).jsonObject
            val content = root["choices"]?.jsonArray?.firstOrNull()?.jsonObject?.get("message")?.jsonObject?.get("content")?.jsonPrimitive?.content
            content?.takeIf { it.isNotBlank() } ?: error("AI 返回内容为空")
        }
    }
}