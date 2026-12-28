package com.nihonlist.app.ui.components

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nihonlist.app.ui.theme.AppType
import com.nihonlist.app.ui.theme.LocalPalette

/**
 * 轻量 Markdown 正文渲染（对应 iOS Views/MarkdownContentView.swift）：
 * 支持 # 标题、- / * / • / 数字列表、> 引用、--- 分隔线、**加粗**、*斜体*、`行内代码`、```代码块```。
 */
@Composable
fun MarkdownText(source: String, modifier: Modifier = Modifier, baseStyle: TextStyle = AppType.body) {
    val palette = LocalPalette.current
    val blocks = remember(source) { parseMarkdown(source) }
    Column(modifier = modifier, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        for (b in blocks) {
            when (b) {
                is MdBlock.Heading -> Text(
                    b.text, style = when (b.level) {
                        1 -> baseStyle.copy(fontSize = 20.sp, fontWeight = FontWeight.Bold)
                        2 -> baseStyle.copy(fontSize = 17.sp, fontWeight = FontWeight.Bold)
                        else -> baseStyle.copy(fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                    }, color = LocalContentColor.current, modifier = Modifier.padding(top = 4.dp),
                )
                is MdBlock.Bullet -> Row(Modifier.fillMaxWidth()) {
                    Text("•", style = baseStyle, color = palette.secondaryText, modifier = Modifier.width(16.dp))
                    Text(b.inline, style = baseStyle, color = LocalContentColor.current, modifier = Modifier.weight(1f))
                }
                is MdBlock.Numbered -> Row(Modifier.fillMaxWidth()) {
                    Text("${b.index}.", style = baseStyle, color = palette.secondaryText, modifier = Modifier.width(24.dp))
                    Text(b.inline, style = baseStyle, color = LocalContentColor.current, modifier = Modifier.weight(1f))
                }
                is MdBlock.Quote -> Text(
                    b.inline, style = baseStyle.copy(fontStyle = FontStyle.Italic),
                    color = palette.secondaryText, modifier = Modifier.padding(start = 10.dp),
                )
                is MdBlock.Code -> Text(
                    b.code, style = baseStyle.copy(fontFamily = FontFamily.Monospace, fontSize = 13.sp),
                    color = LocalContentColor.current,
                    modifier = Modifier.fillMaxWidth().padding(vertical = 2.dp),
                )
                MdBlock.Rule -> DividerLine()
                is MdBlock.Paragraph -> Text(b.inline, style = baseStyle, color = LocalContentColor.current)
            }
        }
    }
}

private sealed class MdBlock {
    data class Heading(val level: Int, val text: String) : MdBlock()
    data class Bullet(val inline: AnnotatedString) : MdBlock()
    data class Numbered(val index: Int, val inline: AnnotatedString) : MdBlock()
    data class Quote(val inline: AnnotatedString) : MdBlock()
    data class Code(val code: String) : MdBlock()
    data class Paragraph(val inline: AnnotatedString) : MdBlock()
    object Rule : MdBlock()
}

private val boldStyle = SpanStyle(fontWeight = FontWeight.Bold)

private fun parseMarkdown(source: String): List<MdBlock> {
    val out = ArrayList<MdBlock>()
    val lines = source.replace("\r\n", "\n").split("\n")
    var inCode = false
    val code = StringBuilder()
    val para = StringBuilder()
    fun flushPara() {
        if (para.isNotEmpty()) {
            out.add(MdBlock.Paragraph(inlineMarkdown(para.toString().trim())))
            para.clear()
        }
    }
    for (raw in lines) {
        val line = raw.trimEnd()
        if (line.trimStart().startsWith("```")) {
            if (inCode) {
                out.add(MdBlock.Code(code.toString().trimEnd()))
                code.clear()
                inCode = false
            } else {
                flushPara()
                inCode = true
            }
            continue
        }
        if (inCode) {
            if (code.isNotEmpty()) code.append('\n')
            code.append(raw)
            continue
        }
        val trimmed = line.trim()
        when {
            trimmed.isEmpty() -> flushPara()
            trimmed == "---" || trimmed == "***" -> { flushPara(); out.add(MdBlock.Rule) }
            trimmed.startsWith("### ") -> { flushPara(); out.add(MdBlock.Heading(3, trimmed.removePrefix("### ").trim())) }
            trimmed.startsWith("## ") -> { flushPara(); out.add(MdBlock.Heading(2, trimmed.removePrefix("## ").trim())) }
            trimmed.startsWith("# ") -> { flushPara(); out.add(MdBlock.Heading(1, trimmed.removePrefix("# ").trim())) }
            trimmed.startsWith("- ") || trimmed.startsWith("* ") || trimmed.startsWith("• ") -> {
                flushPara(); out.add(MdBlock.Bullet(inlineMarkdown(trimmed.drop(2).trim())))
            }
            trimmed.startsWith("> ") -> { flushPara(); out.add(MdBlock.Quote(inlineMarkdown(trimmed.removePrefix("> ").trim()))) }
            Regex("^\\d+[.、)]\\s+.*").matches(trimmed) -> {
                flushPara()
                val idx = trimmed.takeWhile { it.isDigit() }
                out.add(MdBlock.Numbered(idx.toIntOrNull() ?: 1, inlineMarkdown(trimmed.drop(idx.length).dropWhile { !it.isWhitespace() }.trim())))
            }
            else -> {
                if (para.isNotEmpty()) para.append('\n')
                para.append(trimmed)
            }
        }
    }
    if (inCode && code.isNotEmpty()) out.add(MdBlock.Code(code.toString().trimEnd()))
    flushPara()
    return out
}

/** 行内样式：**加粗**、`代码`、*斜体*。 */
fun inlineMarkdown(text: String): AnnotatedString = buildAnnotatedString {
    var i = 0
    while (i < text.length) {
        when {
            text.startsWith("**", i) -> {
                val end = text.indexOf("**", i + 2)
                if (end > i) {
                    withStyle(boldStyle) { append(text.substring(i + 2, end)) }
                    i = end + 2
                } else { append(text[i]); i++ }
            }
            text[i] == '`' -> {
                val end = text.indexOf('`', i + 1)
                if (end > i) {
                    withStyle(SpanStyle(fontFamily = FontFamily.Monospace)) { append(text.substring(i + 1, end)) }
                    i = end + 1
                } else { append(text[i]); i++ }
            }
            text[i] == '*' && i + 1 < text.length && text[i + 1] != ' ' && text[i + 1] != '*' -> {
                val end = text.indexOf('*', i + 1)
                if (end > i) {
                    withStyle(SpanStyle(fontStyle = FontStyle.Italic)) { append(text.substring(i + 1, end)) }
                    i = end + 1
                } else { append(text[i]); i++ }
            }
            else -> { append(text[i]); i++ }
        }
    }
}
