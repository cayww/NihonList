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
import androidx.compose.material.icons.filled.CreateNewFolder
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

/** 真题 Tab（对应 iOS Views/ExamStudyView.swift 的试卷列表；在线作答部分未迁移，见 MIGRATION_NOTES.md）。 */
@Composable
fun ExamScreen(vm: AppViewModel, nav: NavController) {
    val state by vm.state.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val index by produceState(initialValue = null as List<ExamIndexEntry>?) { value = runCatching { vm.content.examIndex() }.getOrDefault(emptyList()) }
    var levelFilter by rememberSaveable { mutableStateOf("全部") }
    var sortNewest by rememberSaveable { mutableStateOf(true) }
    val all = index
    val levels = remember(all) { listOf("全部") + (all.orEmpty().mapNotNull { it.tag }.distinct().sorted()) }
    val exams = remember(all, levelFilter, sortNewest) {
        val list = all.orEmpty().filter { levelFilter == "全部" || it.tag == levelFilter }
        if (sortNewest) list.sortedByDescending { it.title } else list.sortedBy { it.title }
    }

    val isWide = androidx.compose.ui.platform.LocalConfiguration.current.screenWidthDp >= 600
    Row(Modifier.fillMaxSize().statusBarsPadding()) {
      if (isWide) {
        Column(Modifier.width(300.dp).fillMaxSize().padding(horizontal = 14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Spacer(Modifier.height(4.dp))
            Text("真题", style = AppType.largeTitle)
            levels.forEach { l ->
                val selected = l == levelFilter
                Text(l, style = AppType.subheadline, color = if (selected) Color.White else androidx.compose.material3.LocalContentColor.current,
                    modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).background(if (selected) palette.accent else palette.card).clickable { levelFilter = l }.padding(horizontal = 12.dp, vertical = 10.dp))
            }
            Spacer(Modifier.height(4.dp))
            Text("真题记录", style = AppType.subheadline, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { nav.go(Routes.EXAM_RECORDS) }.padding(8.dp))
        }
        Box(Modifier.width(1.dp).fillMaxSize().background(palette.separator))
      }
      Column(Modifier.weight(1f).fillMaxSize()) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(levelFilter, style = AppType.largeTitle)
                Text("${exams.size} 套真题", style = AppType.subheadline, color = palette.secondaryText)
            }
            Text("真题记录", style = AppType.subheadline, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { nav.go(Routes.EXAM_RECORDS) }.padding(horizontal = 8.dp, vertical = 6.dp))
        }
        if (!isWide) {
        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            levels.forEach { l -> SelectChip(l, l == levelFilter) { levelFilter = l } }
        }
        }
        Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            SelectChip("最新优先", sortNewest) { sortNewest = true }
            SelectChip("最早优先", !sortNewest) { sortNewest = false }
            Spacer(Modifier.weight(1f))
        }
        if (all == null) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = palette.accent, modifier = Modifier.size(28.dp)) }
        } else if (exams.isEmpty()) {
            EmptyHint("暂无真题")
        } else {
            LazyColumn(Modifier.fillMaxSize().navigationBarsPadding(), contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 6.dp, bottom = 96.dp)) {
                item(key = "banner") {
                    SectionCard(Modifier.padding(bottom = 6.dp)) {
                        Text("笔下见真章，分数不撒谎。", style = AppType.headline, color = palette.secondaryText)
                    }
                }
                items(exams, key = { it.key }) { exam ->
                    val records = state.examRecords.filter { it.examKey == exam.key }
                    SectionCard(Modifier.padding(vertical = 4.dp).clickable { nav.go(Routes.examOverview(exam.key)) }) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Box(Modifier.size(42.dp).clip(RoundedCornerShape(12.dp)).background(palette.accent.copy(alpha = 0.12f)), contentAlignment = Alignment.Center) {
                                Icon(Icons.Filled.School, contentDescription = null, tint = palette.accent, modifier = Modifier.size(22.dp))
                            }
                            Spacer(Modifier.width(12.dp))
                            Column(Modifier.weight(1f)) {
                                Text("JLPT ${exam.tag.orEmpty()}", style = AppType.footnote, color = palette.accent)
                                Text(exam.title, style = AppType.headline, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                Text(
                                    (if (exam.type == "normal") "常规卷" else "其他") + " · 音频 ${formatBytes(exam.bytes)}" + if (records.isNotEmpty()) " · 已考 ${records.size} 次" else "",
                                    style = AppType.footnote, color = palette.secondaryText,
                                )
                            }
                            if (exam.isFree == true) BadgeTag("免费", palette.doneGreen)
                            Text("›", fontSize = 20.sp, color = palette.tertiaryText, modifier = Modifier.padding(start = 6.dp))
                        }
                    }
                }
            }
        }
    }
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
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar("真题记录", onBack = { nav.back() })
        if (records.isEmpty()) {
            EmptyHint("还没有真题成绩")
        } else {
            LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 6.dp)) {
                items(records, key = { it.id }) { rec -> ExamRecordCard(rec) }
            }
        }
    }
}

@Composable
private fun ExamRecordCard(rec: ExamRecord) {
    val palette = LocalPalette.current
    SectionCard(Modifier.padding(vertical = 5.dp)) {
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