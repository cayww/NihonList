package com.nihonlist.app.util

/** 语法朗读文本清洗（移植自 iOS Services/GrammarSpeech.swift）：系统 TTS 朗读句型与例句前，先去掉括号注释、占位符与 <hi> 高亮标签。 */
object GrammarSpeech {
    private val paren = Regex("[（(][^）)]*[）)]")
    private val waves = Regex("[〜～∼~•・+＋]")
    private val letters = Regex("[A-Za-zＡ-Ｚａ-ｚ0-9０-９]")
    private val seps = Regex("[、\\s　]+")
    private val speaker = Regex("[A-Za-zＡ-Ｚａ-ｚ][：:]\\s*")

    fun patternText(pattern: String): String? {
        var text = pattern
        text = paren.replace(text, "")
        text = text.replace("/", "、").replace("／", "、")
        text = waves.replace(text, "")
        text = letters.replace(text, "")
        text = seps.replace(text, "、")
        text = text.trim('、', '。', ' ', '　')
        return text.ifEmpty { null }
    }

    fun exampleText(raw: String): String? {
        val stripped = raw.replace("<hi>", "").replace("</hi>", "")
        val lines = stripped.split(Regex("\\r?\\n")).map { it.trim() }.filter { it.isNotEmpty() }
            .filter { line -> line.any { ch -> ch.code in 0x3040..0x30FF } }
            .map { line -> speaker.replace(line, "") }
            .filter { it.isNotEmpty() }
        val text = lines.joinToString("\n")
        return text.ifEmpty { null }
    }
}
