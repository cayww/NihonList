package com.nihonlist.app.ui.screens

import androidx.compose.foundation.background
import com.nihonlist.app.ui.components.glassClickable
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.History
import androidx.compose.material.icons.filled.Key
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.nihonlist.app.AppViewModel
import com.nihonlist.app.data.AIService
import com.nihonlist.app.data.SentenceAnalysisRecord
import com.nihonlist.app.ui.components.EmptyHint
import com.nihonlist.app.ui.components.MarkdownText
import com.nihonlist.app.ui.components.ScreenBackground
import com.nihonlist.app.ui.components.SubPageBar
import com.nihonlist.app.ui.nav.Routes
import com.nihonlist.app.ui.nav.back
import com.nihonlist.app.ui.nav.go
import com.nihonlist.app.ui.theme.AppType
import com.nihonlist.app.ui.theme.LocalPalette
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

private fun sentenceDate(ms: Long): String =
    DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm").format(Instant.ofEpochMilli(ms).atZone(ZoneId.systemDefault()))

/** 句法解析（对应 iOS Views/SentenceAnalysisView.swift）。 */
@Composable
fun SentenceAnalysisScreen(vm: AppViewModel, nav: NavController, initialSentence: String? = null) {
    val palette = LocalPalette.current
    val settings by vm.settings.collectAsStateWithLifecycle()
    val state by vm.state.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    var sentence by rememberSaveable { mutableStateOf(initialSentence ?: "") }
    var reference by rememberSaveable { mutableStateOf("") }
    var result by remember { mutableStateOf<String?>(null) }
    var loading by remember { mutableStateOf(false) }
    var errorText by remember { mutableStateOf<String?>(null) }
    var showHistory by rememberSaveable { mutableStateOf(false) }
    var requestToken by remember { mutableStateOf(0) }

    fun cacheKey(): String = sentence.trim()
    fun lookup(k: String): String? = if (k.isEmpty()) null else vm.store.sentenceAnalysis(k)?.result ?: vm.store.cachedAIExplanation("sentence", k)
    val configured = AIService.isConfigured(settings)

    LaunchedEffect(sentence, state.sentenceAnalyses) {
        if (!loading) {
            val k = cacheKey()
            if (k.isNotEmpty() && result == null) result = lookup(k)
        }
    }

    fun analyze(force: Boolean) {
        val k = cacheKey()
        if (k.isEmpty() || !configured || loading) return
        if (!force) {
            val cached = vm.store.cachedAIExplanation("sentence", k)
            if (cached != null) {
                result = cached
                scope.launch { vm.store.saveSentenceAnalysis(SentenceAnalysisRecord(k, reference.trim(), cached)) }
                return
            }
        }
        loading = true
        errorText = null
        requestToken += 1
        val token = requestToken
        val ref = reference
        val snap = settings
        scope.launch {
            runCatching { AIService.analyzeSentence(k, ref, snap) }
                .onSuccess { out ->
                    vm.store.saveAIExplanation("sentence", k, out)
                    vm.store.saveSentenceAnalysis(SentenceAnalysisRecord(k, ref.trim(), out))
                    if (token == requestToken) result = out
                }
                .onFailure { e ->
                    if (token == requestToken) errorText = e.message ?: "未知错误"
                }
            if (token == requestToken) loading = false
        }
    }

    if (showHistory) {
        SentenceHistoryScreen(vm, nav, onClose = { showHistory = false })
        return
    }

    ScreenBackground {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            // 顶栏：居中标题 + 左侧历史 + 右上角液态玻璃「完成」（对应 iOS sheet 导航栏）
            Box(Modifier.fillMaxWidth().height(48.dp)) {
                Text("句法解析", style = AppType.headline, color = if (palette.isDark) Color.White else Color.Black, modifier = Modifier.align(Alignment.Center))
                IconButton(onClick = { showHistory = true }, modifier = Modifier.align(Alignment.CenterStart).padding(start = 8.dp)) {
                    Icon(Icons.Filled.History, contentDescription = "历史记录", tint = palette.accent)
                }
                Box(
                    Modifier.align(Alignment.CenterEnd).padding(end = 16.dp).height(38.dp).widthIn(min = 72.dp).clip(RoundedCornerShape(19.dp)).glassClickable { nav.back() },
                    contentAlignment = Alignment.Center,
                ) {
                    com.nihonlist.app.ui.components.GlassBackdrop(Modifier.matchParentSize(), cornerRadius = 19.dp)
                    Text("完成", style = AppType.calloutBold, color = if (palette.isDark) Color.White else Color.Black, modifier = Modifier.padding(horizontal = 14.dp))
                }
            }
            Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("日语句子", style = AppType.footnote.copy(fontWeight = FontWeight.Medium), color = palette.secondaryText)
                    Box(Modifier.fillMaxWidth().height(120.dp).background(palette.card, RoundedCornerShape(10.dp)).padding(8.dp)) {
                        BasicTextField(
                            value = sentence,
                            onValueChange = { v ->
                                sentence = v
                                requestToken += 1
                                loading = false
                                errorText = null
                                val k = v.trim()
                                result = if (k.isEmpty()) null else vm.store.sentenceAnalysis(k)?.result ?: vm.store.cachedAIExplanation("sentence", k)
                            },
                            textStyle = AppType.body.copy(color = LocalContentColor.current, fontSize = 16.sp),
                            cursorBrush = SolidColor(palette.accent),
                            modifier = Modifier.fillMaxWidth(),
                            decorationBox = { inner ->
                                if (sentence.isEmpty()) Text("", style = AppType.body, color = palette.secondaryText)
                                inner()
                            },
                        )
                    }
                    Text("参考译文（可选）", style = AppType.footnote.copy(fontWeight = FontWeight.Medium), color = palette.secondaryText)
                    Box(Modifier.fillMaxWidth().background(palette.card, RoundedCornerShape(10.dp)).padding(10.dp)) {
                        BasicTextField(
                            value = reference,
                            onValueChange = { reference = it },
                            textStyle = AppType.body.copy(color = LocalContentColor.current, fontSize = 15.sp),
                            cursorBrush = SolidColor(palette.accent),
                            modifier = Modifier.fillMaxWidth(),
                            decorationBox = { inner ->
                                if (reference.isEmpty()) Text("有中文译文时填入，帮助 AI 更准确判断", style = AppType.body.copy(fontSize = 15.sp), color = palette.secondaryText)
                                inner()
                            },
                        )
                    }
                }
                val enabled = !loading && cacheKey().isNotEmpty() && configured
                Row(
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(if (enabled) palette.accent else palette.accent.copy(alpha = 0.4f)).clickable(enabled = enabled) { analyze(force = result != null) }.padding(vertical = 12.dp),
                    horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically,
                ) {
                    if (loading) {
                        CircularProgressIndicator(color = Color.White, strokeWidth = 2.dp, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(8.dp))
                    }
                    Text(if (loading) "解析中…" else if (result == null) "分析句子结构" else "重新分析", style = AppType.body.copy(fontWeight = FontWeight.SemiBold, fontSize = 15.sp), color = Color.White)
                }
                if (!configured) {
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text("请先在「设置 → AI 释义」中配置接口、模型与 API Key 后使用。", style = AppType.footnote, color = palette.secondaryText)
                        Row(Modifier.clip(RoundedCornerShape(8.dp)).clickable { nav.go(Routes.AI_SETTINGS) }.padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                            Icon(Icons.Filled.Key, contentDescription = null, tint = palette.accent, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.width(6.dp))
                            Text("配置 AI 释义", style = AppType.body.copy(fontWeight = FontWeight.Medium, fontSize = 15.sp), color = palette.accent)
                        }
                    }
                }
                errorText?.let { Text("解析失败：$it", style = AppType.body.copy(fontSize = 14.sp), color = Color(0xFFE53935)) }
                result?.let { res ->
                    Column(Modifier.fillMaxWidth().background(palette.card, RoundedCornerShape(14.dp)).padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text("结构解析", style = AppType.body.copy(fontWeight = FontWeight.SemiBold, fontSize = 15.sp), color = LocalContentColor.current)
                        MarkdownText(res)
                    }
                }
            }
        }
    }
}

/** 句法解析历史（对应 iOS SentenceHistoryView / SentenceHistoryDetailView）。 */
@Composable
fun SentenceHistoryScreen(vm: AppViewModel, nav: NavController, onClose: () -> Unit) {
    val palette = LocalPalette.current
    val state by vm.state.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    var query by rememberSaveable { mutableStateOf("") }
    var detail by remember { mutableStateOf<SentenceAnalysisRecord?>(null) }
    var confirmClear by remember { mutableStateOf(false) }
    val records = remember(state.sentenceAnalyses) { state.sentenceAnalyses.values.sortedByDescending { it.updatedAt } }
    val key = com.nihonlist.app.data.SearchTextNormalizer.normalize(query.trim())
    val filtered = if (key.isEmpty()) records else records.filter {
        com.nihonlist.app.data.SearchTextNormalizer.normalize("${it.sentence}\n${it.reference}\n${it.result}").contains(key)
    }

    ScreenBackground {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            SubPageBar(title = "句法解析历史", onBack = onClose, actions = {
                if (records.isNotEmpty()) Text("清空", style = AppType.body, color = Color(0xFFE53935), modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { confirmClear = true }.padding(horizontal = 8.dp, vertical = 6.dp))
                Text("完成", style = AppType.body, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { onClose() }.padding(horizontal = 8.dp, vertical = 6.dp))
            })
            Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp).background(palette.card, RoundedCornerShape(10.dp)).padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                BasicTextField(
                    value = query, onValueChange = { query = it }, singleLine = true,
                    textStyle = AppType.body.copy(color = LocalContentColor.current),
                    cursorBrush = SolidColor(palette.accent), modifier = Modifier.weight(1f),
                    decorationBox = { inner -> if (query.isEmpty()) Text("搜索句子或译文", style = AppType.body, color = palette.secondaryText); inner() },
                )
            }
            when {
                records.isEmpty() -> EmptyHint("历史记录为空")
                filtered.isEmpty() -> EmptyHint("无匹配结果")
                else -> LazyColumn(Modifier.fillMaxSize().navigationBarsPadding(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    items(filtered, key = { it.sentence }) { rec ->
                        Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(palette.card).clickable { detail = rec }.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                                Text(rec.sentence, style = AppType.body.copy(fontSize = 15.sp), color = LocalContentColor.current, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Text(sentenceDate(rec.updatedAt), style = AppType.body.copy(fontSize = 12.sp), color = palette.secondaryText)
                                    if (rec.reference.isNotEmpty()) Text("含参考译文", style = AppType.body.copy(fontSize = 12.sp), color = palette.secondaryText)
                                }
                            }
                            IconButton(onClick = { scope.launch { vm.store.deleteSentenceAnalysis(rec.sentence) } }) {
                                Icon(Icons.Filled.Delete, contentDescription = "删除", tint = palette.secondaryText, modifier = Modifier.size(20.dp))
                            }
                        }
                    }
                }
            }
        }
    }

    if (confirmClear) {
        androidx.compose.material3.AlertDialog(
            onDismissRequest = { confirmClear = false },
            title = { Text("清空历史记录") },
            text = { Text("将删除全部句法解析历史记录，无法恢复。") },
            confirmButton = { Text("清空", color = Color(0xFFE53935), modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { confirmClear = false; scope.launch { vm.store.clearSentenceAnalyses() } }.padding(8.dp)) },
            dismissButton = { Text("取消", modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { confirmClear = false }.padding(8.dp)) },
        )
    }

    detail?.let { rec ->
        ScreenBackground {
            Column(Modifier.fillMaxSize().statusBarsPadding()) {
                SubPageBar(title = "句法解析", onBack = { detail = null })
                Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                    DetailCard("原句") { Text(rec.sentence, style = AppType.body.copy(fontSize = 16.sp), color = LocalContentColor.current) }
                    if (rec.reference.isNotEmpty()) DetailCard("参考译文") { Text(rec.reference, style = AppType.body.copy(fontSize = 15.sp), color = LocalContentColor.current) }
                    DetailCard("结构解析") { MarkdownText(rec.result) }
                    Text("更新于 ${sentenceDate(rec.updatedAt)}", style = AppType.body.copy(fontSize = 12.sp), color = palette.secondaryText)
                }
            }
        }
    }
}

@Composable
private fun DetailCard(title: String, content: @Composable () -> Unit) {
    val palette = LocalPalette.current
    Column(Modifier.fillMaxWidth().background(palette.card, RoundedCornerShape(14.dp)).padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(title, style = AppType.body.copy(fontWeight = FontWeight.SemiBold, fontSize = 13.sp), color = palette.secondaryText)
        content()
    }
}
