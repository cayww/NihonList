package com.nihonlist.app.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.outlined.BarChart
import androidx.compose.material.icons.filled.CreateNewFolder
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.SwapVert
import androidx.compose.material.icons.filled.Verified
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.foundation.layout.widthIn
import com.nihonlist.app.ui.components.GlassBackdrop
import com.nihonlist.app.ui.components.glassClickable
import com.nihonlist.app.ui.components.GlassIconButton
import com.nihonlist.app.ui.components.HorizontalDividerLine
import androidx.compose.material.icons.filled.MenuBook
import androidx.compose.material.icons.filled.PauseCircle
import androidx.compose.material.icons.filled.Timer
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material3.AlertDialog
import androidx.compose.foundation.border
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import androidx.compose.material.icons.filled.School
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.nihonlist.app.AppViewModel
import com.nihonlist.app.data.ExamIndexEntry
import com.nihonlist.app.data.ExamRecord
import com.nihonlist.app.data.ExamAudioCache
import com.nihonlist.app.data.ExamCategory
import com.nihonlist.app.data.ExamProgressStore
import com.nihonlist.app.data.ExamSessionStore
import com.nihonlist.app.data.ExamStore
import com.nihonlist.app.ui.components.DividerLine
import com.nihonlist.app.ui.components.ScreenBackground
import com.nihonlist.app.ui.components.BadgeTag
import com.nihonlist.app.ui.components.EmptyHint
import com.nihonlist.app.ui.components.SectionCard
import com.nihonlist.app.ui.components.SelectChip
import com.nihonlist.app.ui.components.SubPageBar
import com.nihonlist.app.ui.nav.Routes
import com.nihonlist.app.ui.nav.back
import com.nihonlist.app.ui.nav.go
import com.nihonlist.app.ui.nav.resetTo
import com.nihonlist.app.ui.theme.AppType
import com.nihonlist.app.ui.theme.LocalPalette
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

private fun formatSeconds(seconds: Int): String {
    val m = seconds / 60
    val s = seconds % 60
    return if (m > 0) "${m} 分 ${s} 秒" else "${s} 秒"
}

private fun formatBytes(bytes: Int?): String {
    if (bytes == null || bytes <= 0) return "—"
    val mb = bytes / 1024.0 / 1024.0
    return "%.1f MB".format(mb)
}

private fun examDate(ms: Long): String = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm").format(Instant.ofEpochMilli(ms).atZone(ZoneId.systemDefault()))

/** 真题 Tab（对应 iOS Views/ExamStudyView.swift 手机端：玻璃顶栏 + 级别 Chips + 试卷列表）。 */
@Composable
fun ExamScreen(vm: AppViewModel, nav: NavController) {
    val palette = LocalPalette.current
    val index by produceState(initialValue = null as List<ExamIndexEntry>?) { value = runCatching { vm.content.examIndex() }.getOrDefault(emptyList()) }
    var selectedLevel by rememberSaveable { mutableStateOf("N1") }
    var sortNewest by rememberSaveable { mutableStateOf(true) }
    var sortMenu by remember { mutableStateOf(false) }
    var moreMenu by remember { mutableStateOf(false) }
    val all = index
    val levels = listOf("N1", "N2", "N3", "N4", "N5")
    val exams = remember(all, selectedLevel, sortNewest) {
        val list = all.orEmpty().filter { it.tag == selectedLevel }
        if (sortNewest) list.sortedByDescending { it.title } else list.sortedBy { it.title }
    }
    val fg = if (palette.isDark) Color.White else Color.Black

    Column(Modifier.fillMaxSize().background(palette.background).statusBarsPadding()) {
        // 顶栏：搜索 / 排序 + 「真题」胶囊 + 真题成绩 / 更多（全部液态玻璃）
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 16.dp).padding(top = 2.dp, bottom = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            GlassIconButton(backdrop = null, icon = Icons.Filled.Search, contentDescription = "搜索试卷", onClick = { nav.go(Routes.SEARCH) })
            Spacer(Modifier.width(8.dp))
            Box {
                GlassIconButton(backdrop = null, icon = Icons.Filled.SwapVert, contentDescription = "试卷排序", onClick = { sortMenu = true })
                DropdownMenu(expanded = sortMenu, onDismissRequest = { sortMenu = false }) {
                    listOf(true to "最新优先", false to "最早优先").forEach { (newest, label) ->
                        DropdownMenuItem(
                            text = { Text(label, style = AppType.body) },
                            trailingIcon = { if (sortNewest == newest) Icon(Icons.Filled.Check, contentDescription = null, tint = palette.accent, modifier = Modifier.size(18.dp)) },
                            onClick = { sortNewest = newest; sortMenu = false },
                        )
                    }
                }
            }
            Spacer(Modifier.weight(1f))
            Box(Modifier.height(38.dp).widthIn(min = 72.dp).clip(RoundedCornerShape(19.dp)), contentAlignment = Alignment.Center) {
                GlassBackdrop(Modifier.matchParentSize(), cornerRadius = 19.dp)
                Text("真题", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = fg, modifier = Modifier.padding(horizontal = 18.dp))
            }
            Spacer(Modifier.weight(1f))
            GlassIconButton(backdrop = null, icon = Icons.Filled.Verified, contentDescription = "真题成绩", onClick = { nav.go(Routes.EXAM_RECORDS) })
            Spacer(Modifier.width(8.dp))
            Box {
                GlassIconButton(backdrop = null, icon = Icons.Filled.MoreHoriz, contentDescription = "更多", onClick = { moreMenu = true })
                DropdownMenu(expanded = moreMenu, onDismissRequest = { moreMenu = false }) {
                    DropdownMenuItem(text = { Text("学习统计", style = AppType.body) }, onClick = { moreMenu = false; nav.go(Routes.STATS) })
                    DropdownMenuItem(text = { Text("错题本", style = AppType.body) }, onClick = { moreMenu = false; nav.go(Routes.WRONGBOOK) })
                    DropdownMenuItem(text = { Text("收藏本", style = AppType.body) }, onClick = { moreMenu = false; nav.go(Routes.FAVORITES) })
                    DropdownMenuItem(text = { Text("笔记本", style = AppType.body) }, onClick = { moreMenu = false; nav.go(Routes.NOTES) })
                }
            }
        }

        // 级别 Chips
        Row(
            Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            levels.forEach { level ->
                val selected = level == selectedLevel
                Box(Modifier.height(44.dp).clip(RoundedCornerShape(50)).clickable { selectedLevel = level }, contentAlignment = Alignment.Center) {
                    Box(
                        Modifier.height(34.dp).clip(RoundedCornerShape(50))
                            .background(if (selected) palette.accent.copy(alpha = 0.14f) else palette.card)
                            .padding(horizontal = 14.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(level, fontSize = 14.sp, fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal, color = if (selected) palette.accent else fg)
                    }
                }
            }
        }

        if (all == null) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = palette.accent, modifier = Modifier.size(28.dp)) }
        } else {
            LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(bottom = 100.dp)) {
                item(key = "caption") {
                    Text("$selectedLevel · ${exams.size} 套真题", fontSize = 13.sp, color = palette.secondaryText, modifier = Modifier.padding(horizontal = 20.dp, vertical = 6.dp))
                }
                if (exams.isEmpty()) {
                    item(key = "empty") { EmptyHint("该级别暂无试卷") }
                } else {
                    item(key = "list") {
                        Column(Modifier.padding(horizontal = 16.dp).clip(RoundedCornerShape(12.dp)).background(palette.card)) {
                            exams.forEachIndexed { i, exam ->
                                ExamListRow(exam) { nav.go(Routes.examOverview(exam.key)) }
                                if (i < exams.lastIndex) HorizontalDividerLine(Modifier.padding(start = 76.dp))
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ExamListRow(exam: ExamIndexEntry, onClick: () -> Unit) {
    val palette = LocalPalette.current
    Row(
        Modifier.fillMaxWidth().clickable(onClick = onClick).padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            Modifier.size(48.dp).border(1.2.dp, palette.accent.copy(alpha = 0.55f), RoundedCornerShape(12.dp)),
            contentAlignment = Alignment.Center,
        ) {
            Text(exam.tag ?: "JLPT", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = palette.accent)
        }
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(exam.title, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = if (palette.isDark) Color.White else Color.Black, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text("JLPT ${exam.tag.orEmpty()}", fontSize = 15.sp, color = palette.secondaryText, maxLines = 1, modifier = Modifier.padding(top = 3.dp))
        }
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = null, tint = palette.secondaryText.copy(alpha = 0.5f), modifier = Modifier.size(18.dp))
    }
}

/** 试卷概览（对应 iOS Views/ExamOverviewView.swift）：试卷信息、考核板块与练习 / 考试模式入口。 */
@Composable
fun ExamOverviewScreen(vm: AppViewModel, nav: NavController, examKey: String) {
    val context = LocalContext.current
    val palette = LocalPalette.current
    val scope = rememberCoroutineScope()
    val exam by produceState<ExamIndexEntry?>(null, examKey) {
        value = withContext(Dispatchers.IO) { ExamStore(context).allExams.firstOrNull { it.key == examKey } }
    }
    val progressStore = remember { ExamProgressStore(context) }
    val progress by progressStore.answers.collectAsState()
    val sessionStore = remember { ExamSessionStore(context) }
    val sessions by sessionStore.sessions.collectAsState()
    val audioCache = remember { ExamAudioCache(context) }
    var showClearConfirm by remember { mutableStateOf(false) }
    var downloaded by remember { mutableStateOf(false) }

    ScreenBackground {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            SubPageBar("JLPT ${exam?.tag.orEmpty()} 真题", onBack = { nav.back() })
            if (exam == null) {
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = palette.accent, modifier = Modifier.size(28.dp)) }
                return@Column
            }
            val e = exam!!
            val examID = e.examID
            var hasAudio by remember { mutableStateOf(false) }
            var hasLocal by remember { mutableStateOf(false) }
            LaunchedEffect(examKey) {
                val store = withContext(Dispatchers.IO) { ExamStore(context) }
                hasAudio = store.audio(forExam = e) != null
                hasLocal = withContext(Dispatchers.IO) { audioCache.hasLocal(examID) }
            }
            val answered = progress[examID]?.size ?: 0
            val pausedSession = sessions[examID]
            val examDuration = ExamStore.durationSeconds(e.tag)

            Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                // hero
                Row(Modifier.fillMaxWidth().background(palette.card, RoundedCornerShape(14.dp)).padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.size(52.dp).border(1.4.dp, palette.accent.copy(alpha = 0.55f), RoundedCornerShape(10.dp)), contentAlignment = Alignment.Center) {
                        Text(e.tag ?: "JLPT", style = AppType.headline.copy(fontWeight = FontWeight.SemiBold), color = palette.accent)
                    }
                    Spacer(Modifier.width(16.dp))
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(e.title, style = AppType.title.copy(fontWeight = FontWeight.SemiBold))
                        Text("JLPT ${e.tag.orEmpty()} 真题", style = AppType.footnote, color = palette.secondaryText)
                    }
                }
                // 试卷信息
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text("试卷信息", style = AppType.footnote.copy(fontWeight = FontWeight.Medium), color = palette.secondaryText)
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Column(Modifier.weight(1f).background(palette.card, RoundedCornerShape(12.dp)).padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text("考试时长", style = AppType.footnote, color = palette.secondaryText)
                            Text("${examDuration / 60} 分钟", style = AppType.body.copy(fontWeight = FontWeight.SemiBold, fontSize = 17.sp))
                        }
                        Column(Modifier.weight(1f).background(palette.card, RoundedCornerShape(12.dp)).padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text("听力音频", style = AppType.footnote, color = palette.secondaryText)
                            Text(if (hasAudio) (if (hasLocal) "已下载" else "按需下载") else "暂无", style = AppType.body.copy(fontWeight = FontWeight.SemiBold, fontSize = 17.sp))
                        }
                    }
                    if (answered > 0) {
                        Row(Modifier.fillMaxWidth().background(palette.softFill, RoundedCornerShape(10.dp)).padding(horizontal = 12.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text("本套练习已答 $answered 题", style = AppType.body.copy(fontSize = 14.sp), color = palette.secondaryText, modifier = Modifier.weight(1f))
                            Text("清除记录", style = AppType.body.copy(fontSize = 14.sp), color = palette.secondaryText, modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable { showClearConfirm = true }.padding(4.dp))
                        }
                    }
                    if (pausedSession != null) {
                        val remaining = maxOf(0, pausedSession.remainingSeconds)
                        Row(Modifier.fillMaxWidth().background(palette.accent.copy(alpha = 0.10f), RoundedCornerShape(10.dp)).padding(horizontal = 12.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                            Icon(Icons.Filled.PauseCircle, contentDescription = null, tint = palette.accent, modifier = Modifier.size(22.dp))
                            Spacer(Modifier.width(10.dp))
                            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Text("考试暂停中", style = AppType.body.copy(fontWeight = FontWeight.SemiBold, fontSize = 14.sp))
                                Text("已答 ${pausedSession.answers.size} 题 · 剩余 %d:%02d".format(remaining / 60, remaining % 60), style = AppType.footnote, color = palette.secondaryText)
                            }
                        }
                    }
                }
                // 考核板块
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text("考核板块", style = AppType.footnote.copy(fontWeight = FontWeight.Medium), color = palette.secondaryText)
                    Column(Modifier.fillMaxWidth().background(palette.card, RoundedCornerShape(12.dp))) {
                        val cats = ExamCategory.entries
                        cats.forEachIndexed { i, category ->
                            Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                                Text(category.title, style = AppType.body.copy(fontSize = 15.sp), modifier = Modifier.weight(1f))
                                Text("约 ${ExamStore.sectionMinutes(e.tag, category)} 分钟", style = AppType.body.copy(fontSize = 14.sp), color = palette.secondaryText)
                            }
                            if (i != cats.lastIndex) DividerLine(Modifier.padding(start = 48.dp))
                        }
                    }
                }
                // 选择做题方式
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text("选择做题方式", style = AppType.footnote.copy(fontWeight = FontWeight.Medium), color = palette.secondaryText)
                    ModeCard(icon = Icons.Filled.MenuBook, title = "练习模式", subtitle = "逐题查看答案与解析，错题可手动加入错题本") { nav.go(Routes.examDetail(examKey, "practice")) }
                    ModeCard(icon = if (pausedSession == null) Icons.Filled.Timer else Icons.Filled.PauseCircle, title = "考试模式",
                        subtitle = pausedSession?.let { "继续上次暂停的考试（已答 ${it.answers.size} 题）" } ?: "倒计时作答，交卷后查看成绩与解析") { nav.go(Routes.examDetail(examKey, "exam")) }
                }
            }
        }
    }

    if (showClearConfirm) {
        val palette = LocalPalette.current
        AlertDialog(
            onDismissRequest = { showClearConfirm = false },
            title = { Text("清除本套答题记录？") },
            text = { Text("将清空本套试卷的作答进度，不影响其他试卷、错题本与收藏本。") },
            confirmButton = { Text("清除", color = Color(0xFFE53935), modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { showClearConfirm = false; progressStore.reset(exam!!.examID) }.padding(8.dp)) },
            dismissButton = { Text("取消", modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { showClearConfirm = false }.padding(8.dp)) },
        )
    }
}

@Composable
private fun ModeCard(icon: androidx.compose.ui.graphics.vector.ImageVector, title: String, subtitle: String, onClick: () -> Unit) {
    val palette = LocalPalette.current
    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(palette.card).clickable { onClick() }.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, contentDescription = null, tint = palette.secondaryText, modifier = Modifier.width(24.dp).size(20.dp))
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(title, style = AppType.body.copy(fontWeight = FontWeight.SemiBold, fontSize = 16.sp))
            Text(subtitle, style = AppType.footnote, color = palette.secondaryText)
        }
        Icon(Icons.Filled.ChevronRight, contentDescription = null, tint = palette.secondaryText.copy(alpha = 0.5f), modifier = Modifier.size(20.dp))
    }
}

/** 真题记录（对应 iOS Views/ExamRecordsView.swift）。 */
@Composable
fun ExamRecordsScreen(vm: AppViewModel, nav: NavController) {
    val state by vm.state.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val records = remember(state.examRecords) { state.examRecords.sortedByDescending { it.finishedAt } }
    val fg = if (palette.isDark) Color.White else Color.Black
    val avg = if (records.isEmpty()) 0 else Math.round(records.sumOf { it.score }.toDouble() / records.size).toInt()
    val best = records.maxOfOrNull { it.score } ?: 0
    val totalCorrect = records.sumOf { it.correct }
    val totalQuestions = records.sumOf { it.total }
    val accuracy = if (totalQuestions > 0) Math.round(totalCorrect * 100.0 / totalQuestions) else 0

    Column(Modifier.fillMaxSize().background(palette.background).statusBarsPadding()) {
        // 顶栏：居中标题 + 右上角液态玻璃「完成」（对应 iOS sheet 导航栏）
        Box(Modifier.fillMaxWidth().height(48.dp)) {
            Text("真题成绩", style = AppType.headline, color = fg, modifier = Modifier.align(Alignment.Center))
            Box(
                Modifier.align(Alignment.CenterEnd).padding(end = 16.dp).height(38.dp).widthIn(min = 72.dp).clip(RoundedCornerShape(19.dp)).glassClickable { nav.back() },
                contentAlignment = Alignment.Center,
            ) {
                GlassBackdrop(Modifier.matchParentSize(), cornerRadius = 19.dp)
                Text("完成", style = AppType.calloutBold, color = fg, modifier = Modifier.padding(horizontal = 14.dp))
            }
        }
        if (records.isEmpty()) {
            Box(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp).clip(RoundedCornerShape(12.dp)).background(palette.card).padding(vertical = 16.dp)) {
                Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                    Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        RecordStatTile("考试次数", "—", Modifier.weight(1f), placeholder = true)
                        RecordStatTile("平均得分", "—", Modifier.weight(1f), placeholder = true)
                        RecordStatTile("最高得分", "—", Modifier.weight(1f), placeholder = true)
                    }
                    Spacer(Modifier.height(16.dp))
                    Icon(Icons.Outlined.BarChart, contentDescription = null, tint = palette.secondaryText, modifier = Modifier.size(26.dp))
                    Text("暂无成绩统计", fontSize = 15.sp, fontWeight = FontWeight.Medium, color = palette.secondaryText, modifier = Modifier.padding(top = 8.dp, bottom = 12.dp))
                }
            }
        } else {
            LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 4.dp)) {
                item {
                    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(palette.card).padding(vertical = 12.dp)) {
                        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            RecordStatTile("考试次数", "${records.size}", Modifier.weight(1f))
                            RecordStatTile("平均得分", "$avg", Modifier.weight(1f))
                            RecordStatTile("最高得分", "$best", Modifier.weight(1f))
                        }
                        Text(
                            "累计答对 $totalCorrect / $totalQuestions 题 · 作答正确率 $accuracy%",
                            fontSize = 13.sp, color = palette.secondaryText, modifier = Modifier.padding(start = 12.dp, end = 12.dp, top = 10.dp),
                        )
                    }
                }
                items(records, key = { it.id }) { rec -> ExamRecordCard(rec) }
            }
        }
    }
}

@Composable
private fun RecordStatTile(title: String, value: String, modifier: Modifier = Modifier, placeholder: Boolean = false) {
    val palette = LocalPalette.current
    Column(
        modifier.clip(RoundedCornerShape(10.dp)).background(if (placeholder) palette.softFill else palette.softFill).padding(vertical = 10.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(title, fontSize = 13.sp, color = palette.secondaryText)
        Text(value, fontSize = 20.sp, fontWeight = FontWeight.SemiBold, color = if (placeholder) palette.secondaryText else (if (palette.isDark) Color.White else Color.Black), modifier = Modifier.padding(top = 4.dp))
    }
}

@Composable
private fun ExamRecordCard(rec: ExamRecord) {
    val palette = LocalPalette.current
    SectionCard(Modifier.padding(top = 10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text("${rec.examTag ?: "JLPT"} · ${rec.examTitle}", style = AppType.headline, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(examDate(rec.finishedAt), style = AppType.footnote, color = palette.secondaryText)
            }
            Text("${rec.score}", fontSize = 26.sp, fontWeight = FontWeight.Bold, color = palette.accent)
            Text(" 分", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 6.dp))
        }
        Row(Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Text("答对 ${rec.correct} / ${rec.total} 题", style = AppType.footnote, color = palette.secondaryText)
            Text("用时 ${formatSeconds(rec.elapsedSeconds)}", style = AppType.footnote, color = palette.secondaryText)
        }
    }
}
