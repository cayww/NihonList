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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.nihonlist.app.AppViewModel
import com.nihonlist.app.data.PlanSubject
import com.nihonlist.app.data.QuizBucket
import com.nihonlist.app.data.StudyDayRecord
import com.nihonlist.app.ui.components.SectionCard
import com.nihonlist.app.ui.components.SelectChip
import com.nihonlist.app.ui.components.SubPageBar
import com.nihonlist.app.ui.nav.back
import com.nihonlist.app.ui.nav.go
import com.nihonlist.app.ui.theme.AppType
import com.nihonlist.app.ui.theme.LocalPalette
import java.time.Instant
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import kotlin.math.roundToInt

private fun formatDuration(seconds: Int): String {
    if (seconds <= 0) return "0 分钟"
    val h = seconds / 3600
    val m = (seconds % 3600) / 60
    return when {
        h > 0 && m > 0 -> "${h} 小时 ${m} 分"
        h > 0 -> "${h} 小时"
        else -> "${maxOf(1, m)} 分钟"
    }
}

private const val QUIZ_TOTAL_KEY = "quiz.total"
private const val QUIZ_CORRECT_KEY = "quiz.correct"

/** 学习统计（对应 iOS Views/StatsView.swift）。 */
@Composable
fun StatsScreen(vm: AppViewModel, nav: NavController) {
    val state by vm.state.collectAsStateWithLifecycle()
    val contentVersion by vm.contentVersion.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val store = vm.store
    var scope by rememberSaveable { mutableStateOf("all") }
    var reportRange by rememberSaveable { mutableStateOf("week") }
    val today = remember { LocalDate.now() }

    val log = state.studyLog
    val sessions = state.studySessions
    val exams = state.examRecords
    val summary = remember(state, contentVersion) { store.todayPlanSummary() }

    // 连续打卡 / 累计打卡（含今天或截至昨天）
    val checkedDays: Set<LocalDate> = remember(log) {
        log.filter { it.value.wordCheckedIn || it.value.grammarCheckedIn || it.value.planCheckedIn || it.value.hasActivity }
            .keys.mapNotNull { runCatching { LocalDate.parse(it) }.getOrNull() }.toSet()
    }
    val streak = remember(checkedDays, today) {
        var d = if (today in checkedDays) today else today.minusDays(1)
        var n = 0
        while (d in checkedDays) { n++; d = d.minusDays(1) }
        n
    }
    val totalWords = remember(log) { log.values.sumOf { it.learned + it.reviewed } }
    val totalGrammar = remember(log) { log.values.sumOf { it.grammarLearned + it.grammarReviewed } }
    val quizCorrectAll = remember(log) { log.values.sumOf { it.quizCorrect } }
    val quizTotalAll = remember(log) { log.values.sumOf { it.quizTotal } }
    val totalSeconds = remember(sessions) { sessions.sumOf { it.durationSeconds } }

    val wordQuizCorrect = remember(log) { log.values.sumOf { it.wordQuizCorrect } }
    val wordQuizTotal = remember(log) { log.values.sumOf { it.wordQuizTotal } }
    val grammarQuizCorrect = remember(log) { log.values.sumOf { it.grammarQuizCorrect } }
    val grammarQuizTotal = remember(log) { log.values.sumOf { it.grammarQuizTotal } }
    val examCount = exams.size
    val examAverage = if (examCount > 0) exams.map { it.score }.average().roundToInt() else 0
    val examBest = if (examCount > 0) exams.maxOf { it.score } else 0
    val examCorrect = exams.sumOf { it.correct }
    val examTotal = exams.sumOf { it.total }
    val examSeconds = exams.sumOf { it.elapsedSeconds }

    fun pct(c: Int, t: Int): Pair<String, String> = if (t > 0) "${(c * 100.0 / t).roundToInt()}" to "%" else "—" to ""

    val cards: List<Triple<String, String, String>> = when (scope) {
        "words" -> {
            val acc = pct(wordQuizCorrect, wordQuizTotal)
            listOf(
                Triple("连续打卡", "$streak", "天"), Triple("累计打卡", "${checkedDays.size}", "天"),
                Triple("累计词次", "$totalWords", "词"), Triple("已掌握", "${store.knownWordIDs().size}", "词"),
                Triple("单词测试", acc.first, acc.second),
            )
        }
        "grammar" -> {
            val acc = pct(grammarQuizCorrect, grammarQuizTotal)
            listOf(
                Triple("连续打卡", "$streak", "天"), Triple("累计打卡", "${checkedDays.size}", "天"),
                Triple("累计语法", "$totalGrammar", "条"), Triple("已掌握", "${store.masteredGrammarCount()}", "条"),
                Triple("语法测试", acc.first, acc.second),
            )
        }
        "exam" -> {
            val acc = pct(examCorrect, examTotal)
            listOf(
                Triple("考试天数", "${exams.map { runCatching { Instant.ofEpochMilli(it.finishedAt).atZone(ZoneId.systemDefault()).toLocalDate() }.getOrNull() }.filterNotNull().distinct().size}", "天"),
                Triple("考试次数", "$examCount", "次"), Triple("平均得分", if (examCount > 0) "$examAverage" else "—", if (examCount > 0) "分" else ""),
                Triple("最高得分", if (examCount > 0) "$examBest" else "—", if (examCount > 0) "分" else ""),
                Triple("正确率", acc.first, acc.second), Triple("累计答对", "$examCorrect", "题"),
                Triple("累计用时", formatDuration(examSeconds), ""),
            )
        }
        else -> {
            val acc = pct(quizCorrectAll, quizTotalAll)
            listOf(
                Triple("连续打卡", "$streak", "天"), Triple("累计打卡", "${checkedDays.size}", "天"),
                Triple("累计词次", "$totalWords", "词"), Triple("累计语法", "$totalGrammar", "条"),
                Triple("测试正确率", acc.first, acc.second), Triple("累计时长", formatDuration(totalSeconds), ""),
                Triple("真题考试", "$examCount", "次"), Triple("真题均分", if (examCount > 0) "$examAverage" else "—", if (examCount > 0) "分" else ""),
            )
        }
    }

    // 学习报告（近 7 天 / 近 30 天）
    val reportDays = if (reportRange == "week") 7L else 30L
    val reportStart = today.minusDays(reportDays - 1)
    val reportSeconds = remember(sessions, reportRange) {
        val zone = ZoneId.systemDefault()
        sessions.filter {
            val d = Instant.ofEpochMilli(it.startedAt).atZone(zone).toLocalDate()
            !d.isBefore(reportStart) && !d.isAfter(today)
        }.sumOf { it.durationSeconds }
    }
    val reportActiveDays = remember(log, reportRange) {
        log.count { (k, v) ->
            val d = runCatching { LocalDate.parse(k) }.getOrNull()
            d != null && !d.isBefore(reportStart) && !d.isAfter(today) && (v.hasActivity || v.wordCheckedIn || v.grammarCheckedIn)
        }
    }
    // 近 7/30 天活跃，用于时长和日均时长：优先 sessions 秒数；若 sessions 为空但 studyLog 有活动，则按每天估算（无法精确还原），显示 0 分钟
    val reportAvg = if (reportActiveDays > 0) reportSeconds / reportActiveDays else 0

    // 测试结果分析：按级别
    val buckets: Map<String, QuizBucket> = state.quizBuckets
    val levelRows = remember(buckets, scope) {
        buckets.entries.filter { (k, _) ->
            val kind = k.substringBefore(":")
            when (scope) {
                "words" -> kind == "word"
                "grammar" -> kind == "grammar"
                "exam" -> false
                else -> true
            }
        }.map { (k, b) -> k.replace("word:", "单词 ").replace("grammar:", "语法 ") to b }.sortedBy { it.first }
    }
    val strongest = levelRows.filter { it.second.total >= 1 }.maxByOrNull { it.second.accuracy }
    val weakest = levelRows.filter { it.second.total >= 1 }.minByOrNull { it.second.accuracy }

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        // 顶栏：居中标题 + 右上角液态玻璃「完成」（对应 iOS sheet 导航栏）
        Box(Modifier.fillMaxWidth().height(48.dp)) {
            Text("学习统计", style = AppType.headline, color = if (palette.isDark) Color.White else Color.Black, modifier = Modifier.align(Alignment.Center))
            Box(
                Modifier.align(Alignment.CenterEnd).padding(end = 16.dp).height(38.dp).widthIn(min = 72.dp).clip(RoundedCornerShape(19.dp)).glassClickable { nav.back() },
                contentAlignment = Alignment.Center,
            ) {
                com.nihonlist.app.ui.components.GlassBackdrop(Modifier.matchParentSize(), cornerRadius = 19.dp)
                Text("完成", style = AppType.calloutBold, color = if (palette.isDark) Color.White else Color.Black, modifier = Modifier.padding(horizontal = 14.dp))
            }
        }
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 6.dp)) {
            item {
                SegmentedSwitch(
                    options = listOf("汇总" to "all", "单词" to "words", "语法" to "grammar", "真题" to "exam"),
                    selected = scope,
                    onSelect = { scope = it },
                    modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp),
                )
            }
            if (scope == "all") {
                item {
                    SectionCard {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(if (summary.todayCheckedIn) "今日已打卡" else "今日学习计划", style = AppType.headline, modifier = Modifier.weight(1f))
                            if (summary.todayCheckedIn) {
                                Box(Modifier.size(26.dp).clip(RoundedCornerShape(13.dp)).background(palette.accentFill), contentAlignment = Alignment.Center) {
                                    Text("记", color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                                }
                            }
                        }
                        summary.deferredNotice?.let { Text(it, style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 4.dp)) }
                        if (summary.hasTasks) {
                            StatModuleLine("单词", summary.word, PlanSubject.WORDS.unit)
                            StatModuleLine("语法", summary.grammar, PlanSubject.GRAMMAR.unit)
                        } else {
                            Text("今天没有需要新学或复习的内容", style = AppType.subheadline, color = palette.secondaryText, modifier = Modifier.padding(top = 6.dp))
                        }
                    }
                }
            }
            item {
                Column(Modifier.padding(top = 10.dp)) {
                    cards.chunked(2).forEach { pair ->
                        Row(Modifier.fillMaxWidth().padding(vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            pair.forEach { (title, value, unit) ->
                                Column(Modifier.weight(1f).clip(RoundedCornerShape(14.dp)).background(palette.card).padding(horizontal = 14.dp, vertical = 14.dp)) {
                                    Text(title, fontSize = 14.sp, color = palette.secondaryText)
                                    Row(Modifier.padding(top = 6.dp), verticalAlignment = Alignment.Bottom) {
                                        Text(value, fontSize = 26.sp, fontWeight = FontWeight.SemiBold)
                                        if (unit.isNotEmpty()) Text(unit, fontSize = 14.sp, color = palette.secondaryText, modifier = Modifier.padding(start = 4.dp, bottom = 4.dp))
                                    }
                                }
                            }
                            if (pair.size == 1) Box(Modifier.weight(1f))
                        }
                    }
                }
            }
            if (scope == "all") {
                item {
                    SectionCard(Modifier.padding(top = 12.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text("学习报告", style = AppType.headline, modifier = Modifier.weight(1f))
                            SegmentedSwitch(
                                options = listOf("近 7 天" to "week", "近 30 天" to "month"),
                                selected = reportRange,
                                onSelect = { reportRange = it },
                                modifier = Modifier.width(170.dp),
                            )
                        }
                        Row(Modifier.padding(top = 10.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            ReportTile("总时长", formatDuration(reportSeconds), Modifier.weight(1f))
                            ReportTile("学习天数", "$reportActiveDays 天", Modifier.weight(1f))
                            ReportTile("日均时长", formatDuration(reportAvg), Modifier.weight(1f))
                        }
                    }
                }
            }
            item {
                SectionCard(Modifier.padding(top = 12.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text("测试结果分析", style = AppType.headline, modifier = Modifier.weight(1f))
                        if (scope != "exam") Text("按级别", style = AppType.footnote, color = palette.secondaryText)
                    }
                    if (levelRows.isEmpty()) {
                        Text("暂无测试统计", style = AppType.subheadline, color = palette.secondaryText, modifier = Modifier.padding(top = 8.dp))
                    } else {
                        if (strongest != null && weakest != null && strongest.second.total > 0) {
                            Text(
                                "较强：${strongest.first} ${(strongest.second.accuracy * 100).roundToInt()}%　较弱：${weakest.first} ${(weakest.second.accuracy * 100).roundToInt()}%",
                                style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 8.dp),
                            )
                        }
                        levelRows.forEach { (label, b) ->
                            Row(Modifier.fillMaxWidth().padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                                Text(label, style = AppType.subheadline, modifier = Modifier.width(96.dp))
                                Box(Modifier.weight(1f).height(8.dp).clip(RoundedCornerShape(4.dp)).background(palette.softFill)) {
                                    Box(Modifier.fillMaxWidth(b.accuracy.toFloat().coerceIn(0f, 1f)).height(8.dp).clip(RoundedCornerShape(4.dp)).background(if (b.accuracy >= 0.7) palette.doneGreen else palette.accent))
                                }
                                Text("${(b.accuracy * 100).roundToInt()}% · ${b.correct}/${b.total}", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(start = 8.dp))
                            }
                        }
                    }
                }
            }
            if (scope == "all" || scope == "exam") {
                item {
                    SectionCard(Modifier.padding(top = 12.dp, bottom = 24.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text("最近考试", style = AppType.headline, modifier = Modifier.weight(1f))
                            if (exams.isNotEmpty()) Text("共 ${exams.size} 次", style = AppType.footnote, color = palette.secondaryText)
                        }
                        if (exams.isEmpty()) {
                            Text("暂无考试记录", style = AppType.subheadline, color = palette.secondaryText, modifier = Modifier.padding(top = 8.dp))
                        } else {
                            exams.sortedByDescending { it.finishedAt }.take(6).forEach { rec ->
                                Row(Modifier.fillMaxWidth().padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                                    Column(Modifier.weight(1f)) {
                                        Text("${rec.examTag ?: "JLPT"} · ${rec.examTitle}", style = AppType.subheadline, maxLines = 1)
                                        Text("${Instant.ofEpochMilli(rec.finishedAt).atZone(ZoneId.systemDefault()).toLocalDate()} · ${rec.correct} / ${rec.total} 题", style = AppType.footnote, color = palette.secondaryText)
                                    }
                                    Text("${rec.score} 分", style = AppType.headline, color = palette.accent)
                                }
                            }
                        }
                    }
                }
            }
            item {
                SectionCard(Modifier.padding(top = 10.dp)) {
                    Text("打卡日历", style = AppType.headline)
                    MonthCalendar(today = today, activeDays = checkedDays)
                    Row(Modifier.padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                        LegendDot(palette.accent, "已打卡")
                        LegendDot(palette.doneGreen, "今天")
                        LegendDot(palette.softFill, "未打卡")
                    }
                }
            }
        }
    }
}

@Composable
private fun StatModuleLine(title: String, module: com.nihonlist.app.data.TodayPlanModule?, unit: String) {
    val palette = LocalPalette.current
    if (module == null) return
    Column(Modifier.padding(top = 8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(title, style = AppType.subheadlineBold, modifier = Modifier.width(36.dp))
            Text(module.itemsText.ifEmpty { "无任务" }, style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.weight(1f))
            Text("${module.doneTasks}/${module.totalTasks} 组", style = AppType.footnote, color = if (module.isDone) palette.doneGreen else palette.accent)
        }
        Box(Modifier.fillMaxWidth().padding(top = 5.dp).height(5.dp).clip(RoundedCornerShape(3.dp)).background(palette.softFill)) {
            Box(Modifier.fillMaxWidth(module.progress.toFloat().coerceIn(0f, 1f)).height(5.dp).clip(RoundedCornerShape(3.dp)).background(if (module.isDone) palette.doneGreen else palette.accent))
        }
    }
}

@Composable
private fun LegendDot(color: Color, label: String) {
    val palette = LocalPalette.current
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(8.dp).clip(RoundedCornerShape(4.dp)).background(color))
        Text(label, style = AppType.caption, color = palette.secondaryText, modifier = Modifier.padding(start = 4.dp))
    }
}

@Composable
private fun ReportTile(title: String, value: String, modifier: Modifier = Modifier) {
    val palette = LocalPalette.current
    Column(modifier.clip(RoundedCornerShape(10.dp)).background(palette.softFill).padding(vertical = 10.dp, horizontal = 6.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Text(value, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = palette.accent, textAlign = TextAlign.Center)
        Text(title, style = AppType.caption, color = palette.secondaryText, modifier = Modifier.padding(top = 2.dp))
    }
}

/** 当月打卡日历（周一为一周起点）。 */
@Composable
private fun MonthCalendar(today: LocalDate, activeDays: Set<LocalDate>) {
    val palette = LocalPalette.current
    val ym = YearMonth.from(today)
    val first = ym.atDay(1)
    val firstDow = (first.dayOfWeek.value + 6) % 7 // 周一=0
    val days = ym.lengthOfMonth()
    val cells: List<LocalDate?> = List(firstDow) { null } + (1..days).map { ym.atDay(it) }
    Column(Modifier.padding(top = 8.dp)) {
        Text("${ym.year} 年 ${ym.monthValue} 月", style = AppType.subheadlineBold)
        Row(Modifier.fillMaxWidth().padding(top = 6.dp)) {
            listOf("一", "二", "三", "四", "五", "六", "日").forEach { w ->
                Text(w, style = AppType.caption, color = palette.secondaryText, textAlign = TextAlign.Center, modifier = Modifier.weight(1f))
            }
        }
        cells.chunked(7).forEach { week ->
            Row(Modifier.fillMaxWidth().padding(top = 4.dp)) {
                week.forEach { d ->
                    if (d == null) Box(Modifier.weight(1f).height(34.dp))
                    else {
                        val active = d in activeDays
                        val future = d.isAfter(today)
                        Box(
                            Modifier.weight(1f).padding(horizontal = 2.dp).height(34.dp).clip(RoundedCornerShape(8.dp))
                                .background(
                                    when {
                                        d == today -> palette.doneGreen
                                        active -> palette.accent
                                        else -> palette.softFill.copy(alpha = if (future) 0.4f else 1f)
                                    }
                                ),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(
                                "${d.dayOfMonth}", fontSize = 12.sp,
                                color = when {
                                    d == today || active -> Color.White
                                    future -> palette.tertiaryText
                                    else -> palette.secondaryText
                                },
                                fontWeight = if (active || d == today) FontWeight.SemiBold else FontWeight.Normal,
                            )
                        }
                    }
                }
                repeat(7 - week.size) { Box(Modifier.weight(1f)) }
            }
        }
    }
}

/** 供其他页面使用的“打卡天数”工具（保留未用会触发警告，无碍）。 */
internal fun daysBetweenInclusive(a: LocalDate, b: LocalDate): Long = ChronoUnit.DAYS.between(a, b) + 1