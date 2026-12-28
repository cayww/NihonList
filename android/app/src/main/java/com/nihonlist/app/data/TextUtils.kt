package com.nihonlist.app.data

import android.content.Context
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.text.Normalizer
import java.util.Locale

/**
 * 文本归一化（移植自 iOS Services/SearchTextNormalizer.swift）：
 * NFKC（全半角统一）→ 日文新字体 / 繁体转简体（OpenCC 词表）→ 片假名转平假名 → 小写。
 * 只用于检索与拼写答案核对，不改变界面显示原文。
 */
object SearchTextNormalizer {
    private var jpChars: Map<Int, String> = emptyMap()
    private var t2sChars: Map<Int, String> = emptyMap()
    private var t2sPhrasesByFirst: Map<Int, List<Pair<String, String>>> = emptyMap()
    private val protectedPhrases = listOf("给予", "予以", "授予", "赋予", "寄予", "准予", "不予", "赐予", "芸豆", "芸香", "弁言", "弁髦")

    fun init(context: Context) {
        if (t2sChars.isNotEmpty()) return
        val json = Json { ignoreUnknownKeys = true }
        try {
            context.assets.open("data/opencc_jp_shinjitai.json").bufferedReader().use { r ->
                val obj = json.parseToJsonElement(r.readText()).jsonObject
                jpChars = obj["characters"]?.jsonObject?.map { (k, v) -> k.codePointAt(0) to v.jsonPrimitive.content }?.toMap() ?: emptyMap()
            }
            context.assets.open("data/opencc_t2s.json").bufferedReader().use { r ->
                val obj = json.parseToJsonElement(r.readText()).jsonObject
                t2sChars = obj["characters"]?.jsonObject?.map { (k, v) -> k.codePointAt(0) to v.jsonPrimitive.content }?.toMap() ?: emptyMap()
                val phrases = obj["phrases"]?.jsonObject?.map { (k, v) -> k to v.jsonPrimitive.content } ?: emptyList()
                val grouped = HashMap<Int, MutableList<Pair<String, String>>>()
                for (p in phrases) {
                    val first = p.first.codePointAt(0)
                    grouped.getOrPut(first) { mutableListOf() }.add(p)
                }
                t2sPhrasesByFirst = grouped.mapValues { it.value.sortedByDescending { p -> p.first.length } }
            }
        } catch (_: Exception) {
        }
    }

    fun normalize(text: String): String {
        val nfkc = Normalizer.normalize(text, Normalizer.Form.NFKC)
        val simplified = toSimplified(nfkc)
        return katakanaToHiragana(simplified).lowercase(Locale.ROOT)
    }

    private fun toSimplified(text: String): String {
        // 1) 日文新字体 → 简体中文（保护常用简体词）
        val afterJp = StringBuilder(text.length)
        var i = 0
        while (i < text.length) {
            val hit = protectedPhrases.firstOrNull { text.startsWith(it, i) }
            if (hit != null) {
                afterJp.append(hit)
                i += hit.length
                continue
            }
            val cp = text.codePointAt(i)
            val rep = jpChars[cp]
            if (rep != null) afterJp.append(rep) else afterJp.appendCodePoint(cp)
            i += Character.charCount(cp)
        }
        // 2) 繁体 → 简体：词组优先，再逐字
        val src = afterJp.toString()
        val out = StringBuilder(src.length)
        i = 0
        while (i < src.length) {
            val cp = src.codePointAt(i)
            val candidates = t2sPhrasesByFirst[cp]
            var matched: Pair<String, String>? = null
            if (candidates != null) {
                matched = candidates.firstOrNull { src.startsWith(it.first, i) }
            }
            if (matched != null) {
                out.append(matched.second)
                i += matched.first.length
                continue
            }
            val rep = t2sChars[cp]
            if (rep != null) out.append(rep) else out.appendCodePoint(cp)
            i += Character.charCount(cp)
        }
        return out.toString()
    }

    fun katakanaToHiragana(text: String): String {
        val sb = StringBuilder(text.length)
        for (ch in text) {
            val v = ch.code
            sb.append(if (v in 0x30A1..0x30F6 || v in 0x30FD..0x30FE) (v - 0x60).toChar() else ch)
        }
        return sb.toString()
    }
}

/** 拼写目标形态：総仮名（只用假名）/ 漢字表記（按日文汉字写法，无汉字时写假名）。 */
enum class SpellingForm(val title: String, val explanation: String) {
    KANA("総仮名", "只用假名书写。"),
    JAPANESE("漢字表記", "按日文汉字写法书写，无汉字时写假名。");

    fun targetText(kana: String, japanese: String): String = when (this) {
        KANA -> kana
        JAPANESE -> if (japanese.isEmpty()) kana else japanese
    }

    fun targetText(word: VocabWord): String = targetText(word.k, word.w)

    fun targetCharacters(text: String): List<String> = text.filter { !it.isWhitespace() }.map { it.toString() }

    fun targetCharacters(word: VocabWord): List<String> = targetCharacters(targetText(word))

    /** 打字输入归一化：全半角统一、去空白、片假名转平假名、忽略大小写、占位符与弯引号统一。 */
    fun normalizedAnswer(text: String, form: SpellingForm = this): String {
        val compact = Normalizer.normalize(text, Normalizer.Form.NFKC).filter { !it.isWhitespace() }
        val cleaned = SearchTextNormalizer.katakanaToHiragana(compact)
            .lowercase(Locale.ROOT)
            .replace("~", "").replace("～", "").replace("∼", "").replace("〜", "")
            .replace("_", "")
            .replace("“", "\"").replace("”", "\"")
        return if (form == JAPANESE) SearchTextNormalizer.normalize(cleaned) else cleaned
    }
}

/** 确定性伪随机（SplitMix64），与 iOS SeededRNG 完全一致，保证同一种子得到同样的乱序。 */
class SeededRng(seed: Long) {
    private var state: Long = if (seed == 0L) 0x9E3779B97F4A7C15uL.toLong() else seed

    fun nextLong(): Long {
        state += 0x9E3779B97F4A7C15uL.toLong()
        var z = state
        z = (z xor (z ushr 30)) * 0xBF58476D1CE4E5B9uL.toLong()
        z = (z xor (z ushr 27)) * 0x94D049BB133111EBuL.toLong()
        return z xor (z ushr 31)
    }

    /** 无符号取模，等价于 Swift RandomNumberGenerator 的 next(upperBound:)。 */
    fun nextInt(bound: Int): Int {
        require(bound > 0)
        val m = bound.toLong() and 0xFFFFFFFFL
        val r = nextLong().ushr(1)
        return (r % m).toInt()
    }

    fun nextDouble(): Double = (nextLong().ushr(11)) * (1.0 / (1L shl 53))

    fun <T> shuffled(source: List<T>): List<T> {
        val arr = source.toMutableList()
        if (arr.size < 2) return arr
        for (i in arr.size - 1 downTo 1) {
            val j = nextInt(i + 1)
            val tmp = arr[i]; arr[i] = arr[j]; arr[j] = tmp
        }
        return arr
    }
}