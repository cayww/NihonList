package com.nihonlist.app.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AutoStories
import androidx.compose.material.icons.filled.BarChart
import androidx.compose.material.icons.filled.Bookmarks
import androidx.compose.material.icons.filled.CreateNewFolder
import androidx.compose.material.icons.filled.EditNote
import androidx.compose.material.icons.filled.ErrorOutline
import androidx.compose.material.icons.filled.FactCheck
import androidx.compose.material.icons.filled.ListAlt
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.TextFields
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import androidx.navigation.NavGraph.Companion.findStartDestination
import com.nihonlist.app.AppViewModel
import com.nihonlist.app.data.PlanSubject
import com.nihonlist.app.data.StudyMode
import com.nihonlist.app.data.StudyDayRecord
import com.nihonlist.app.data.TodayPlanModule
import com.nihonlist.app.data.TodayPlanSummary
import com.nihonlist.app.ui.components.CompletionStamp
import com.nihonlist.app.ui.components.GlassIconButton
import com.nihonlist.app.ui.components.GrowingProgressBar
import com.nihonlist.app.ui.components.SectionCard
import com.nihonlist.app.ui.nav.Routes
import com.nihonlist.app.ui.nav.go
import com.nihonlist.app.ui.theme.AppType
import com.nihonlist.app.ui.theme.LocalPalette
import ui.feice.mochi.effect.glass.LocalMochiBackdrop
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import java.time.temporal.TemporalAdjusters

/** 首页（对应 iOS Views/HomeView.swift）：顶部标题、今日计划、本周打卡、学习数据、工具。 */
@Composable
fun HomeScreen(vm: AppViewModel, nav: NavController) {
    val state by vm.state.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val store = vm.store
    val summary = remember(state, state.studyLog, vm.contentVersion.value) { store.todayPlanSummary() }
    val backdrop = LocalMochiBackdrop.current
    val today = LocalDate.now()
    val m by vm.settings.collectAsStateWithLifecycle()

    Column(Modifier.fillMaxSize().statusBarsPadding().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp)) {
        // 顶栏
        Row(Modifier.fillMaxWidth().padding(top = 6.dp, bottom = 10.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text("NihonList", style = AppType.titleBold)
                Text(
                    when (m.studyMode) { StudyMode.WORDS -> "当前学习 · 记单词"; StudyMode.GRAMMAR -> "当前学习 · 记语法"; StudyMode.EXAM -> "当前学习 · 真题" },
                    style = AppType.footnote, color = palette.secondaryText,
                )
            }
            JlptCountdownBadge(today)
            Spacer(Modifier.width(8.dp))
            GlassIconButton(backdrop = backdrop, icon = Icons.Filled.Settings, contentDescription = "设置", onClick = { nav.go(Routes.SETTINGS) })
        }

        // 今日计划
        SectionCard(Modifier.clickable { nav.go(Routes.PLAN_CENTER) }) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text("今日计划", style = AppType.headline)
                    Text(
                        summary.deferredNotice ?: summary.shortText,
                        style = AppType.footnote, color = palette.secondaryText,
                    )
                }
                if (summary.todayCheckedIn) CompletionStamp(size = 28.dp)
            }
            Spacer(Modifier.height(10.dp))
            GrowingProgressBar(progress = if (summary.totalTasks > 0) summary.completedTasks.toFloat() / summary.totalTasks else 0f, modifier = Modifier.fillMaxWidth(), height = 7.dp)
            Spacer(Modifier.height(12.dp))

            if (summary.word != null || store.plan != null) {
                TodayModuleRow(title = "单词", module = summary.word, unit = "词", planTitle = store.plan?.let { store.planTitle(it.config) }, done = summary.word?.isDone == true) {
                    vm.launch { store.updateSettings { it.copy(studyMode = StudyMode.WORDS) } }
                    nav.navigateToTab(Routes.WORDS)
                }
            }
            if (summary.grammar != null || store.grammarPlan != null) {
                Spacer(Modifier.height(8.dp))
                TodayModuleRow(title = "语法", module = summary.grammar, unit = "条", planTitle = store.grammarPlan?.let { store.grammarPlanTitle(it.config) }, done = summary.grammar?.isDone == true) {
                    vm.launch { store.updateSettings { it.copy(studyMode = StudyMode.GRAMMAR) } }
                    nav.navigateToTab(Routes.GRAMMAR)
                }
            }
            if (!summary.hasPlan) {
                Text("还没有学习计划，先制定一个单词或语法计划吧。", style = AppType.footnote, color = palette.secondaryText)
                Spacer(Modifier.height(10.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    PrimarySmallButton("新建单词计划") { nav.go(Routes.newPlan(PlanSubject.WORDS.name)) }
                    SecondarySmallButton("新建语法计划") { nav.go(Routes.newPlan(PlanSubject.GRAMMAR.name)) }
                }
            }
        }

        Spacer(Modifier.height(14.dp))

        // 本周打卡
        SectionCard {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("本周打卡", style = AppType.headline, modifier = Modifier.weight(1f))
                Text("查看统计", style = AppType.subheadline, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable { nav.go(Routes.STATS) })
            }
            Spacer(Modifier.height(12.dp))
            WeekCheckInRow(today = today, log = state.studyLog)
        }

        Spacer(Modifier.height(14.dp))

        // 学习数据（生词本 / 语法本 / 错题本 / 收藏本 / 笔记 / 已掌握）
        SectionCard {
            Text("学习数据", style = AppType.headline)
            Spacer(Modifier.height(10.dp))
            val starredWords = state.wordStates.count { it.value.starredAt != null }
            val starredGrammar = state.grammarStates.count { it.value.starred }
            val wrongCount = state.wrongBook.count { !it.isFavorite }
            val favCount = state.wrongBook.count { it.isFavorite }
            val noteCount = state.notes.size
            val knownCount = store.knownWordIDs().size
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                BookTile("生词本", "$starredWords", Icons.Filled.Star, Color(0xFFF59E0B), Modifier.weight(1f)) { nav.go(Routes.WORDBOOK) }
                BookTile("语法本", "$starredGrammar", Icons.Filled.AutoStories, Color(0xFF22A06B), Modifier.weight(1f)) { nav.go(Routes.GRAMMARBOOK) }
            }
            Spacer(Modifier.height(8.dp))
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                BookTile("错题本", "$wrongCount", Icons.Filled.ErrorOutline, Color(0xFFEF4444), Modifier.weight(1f)) { nav.go(Routes.WRONGBOOK) }
                BookTile("收藏本", "$favCount", Icons.Filled.Bookmarks, Color(0xFF8B5CF6), Modifier.weight(1f)) { nav.go(Routes.WRONGBOOK) }
            }
            Spacer(Modifier.height(8.dp))
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                BookTile("笔记", "$noteCount", Icons.Filled.EditNote, Color(0xFF0EA5E9), Modifier.weight(1f)) { nav.go(Routes.SEARCH) }
                BookTile("已掌握", "$knownCount", Icons.Filled.FactCheck, Color(0xFF2F7D4F), Modifier.weight(1f)) { nav.go(Routes.knownList(null)) }
            }
        }

        Spacer(Modifier.height(14.dp))

        // 工具
        SectionCard {
            Text("工具", style = AppType.headline)
            Spacer(Modifier.height(4.dp))
            ToolRow("全局搜索", "搜索词库、语法与笔记", Icons.Filled.Search) { nav.go(Routes.SEARCH) }
            ToolRow("学习统计", "打卡日历、时长与测试强弱项", Icons.Filled.BarChart) { nav.go(Routes.STATS) }
            ToolRow("五十音图", "清音、浊音、拗音与真人发音", Icons.Filled.TextFields) { nav.go(Routes.KANA) }
            ToolRow("学习计划", "全部单词 / 语法计划", Icons.Filled.ListAlt) { nav.go(Routes.PLAN_CENTER) }
            ToolRow("真题记录", "历次真题成绩", Icons.Filled.CreateNewFolder) { nav.go(Routes.EXAM_RECORDS) }
            ToolRow("句法解析", "AI 拆解日语句子结构与修饰关系", Icons.Filled.ListAlt) { nav.go(Routes.SENTENCE_ANALYSIS) }
        }

        Spacer(Modifier.height(110.dp))
    }
}

private fun NavController.navigateToTab(route: String) {
    navigate(route) {
        popUpTo(graph.findStartDestination().id) { saveState = true }
        launchSingleTop = true
        restoreState = true
    }
}

@Composable
private fun JlptCountdownBadge(today: LocalDate) {
    val palette = LocalPalette.current
    val next = nextJlptDate(today)
    val days = ChronoUnit.DAYS.between(today, next)
    Column(
        Modifier.clip(RoundedCornerShape(10.dp)).background(palette.softFill).padding(horizontal = 10.dp, vertical = 5.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text("JLPT", style = AppType.small, color = palette.secondaryText)
        Text(if (days <= 0) "今天" else "$days 天", style = AppType.footnoteMedium, color = palette.accent)
    }
}

/** 下一次 JLPT 考试：7 月 / 12 月的第一个星期日。 */
fun nextJlptDate(today: LocalDate): LocalDate {
    for (year in listOf(today.year, today.year + 1)) {
        for (month in listOf(7, 12)) {
            val date = LocalDate.of(year, month, 1).with(TemporalAdjusters.firstInMonth(DayOfWeek.SUNDAY))
            if (!date.isBefore(today)) return date
        }
    }
    return today
}

@Composable
private fun TodayModuleRow(title: String, module: TodayPlanModule?, unit: String, planTitle: String?, done: Boolean, onClick: () -> Unit) {
    val palette = LocalPalette.current
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).background(palette.background.copy(alpha = 0.6f)).clickable(onClick = onClick).padding(horizontal = 12.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(title, style = AppType.subheadlineBold)
                if (!planTitle.isNullOrEmpty()) {
                    Spacer(Modifier.width(6.dp))
                    Text(planTitle, style = AppType.footnote, color = palette.secondaryText)
                }
            }
            Text(
                when {
                    module == null -> "今天没有需要新学或复习的$title"
                    module.itemsText.isEmpty() -> "无任务"
                    else -> module.itemsText
                },
                style = AppType.footnote, color = palette.secondaryText,
            )
        }
        if (module != null) {
            if (done) CompletionStamp()
            else {
                Text("${module.doneTasks}/${module.totalTasks}", style = AppType.subheadlineMedium, color = palette.secondaryText)
                Spacer(Modifier.width(8.dp))
                GrowingProgressBar(progress = module.progress.toFloat(), modifier = Modifier.width(56.dp), height = 5.dp)
            }
        }
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = null, tint = palette.tertiaryText, modifier = Modifier.padding(start = 6.dp).size(16.dp))
    }
}

@Composable
private fun WeekCheckInRow(today: LocalDate, log: Map<String, StudyDayRecord>) {
    val palette = LocalPalette.current
    val monday = today.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        for (i in 0 until 7) {
            val date = monday.plusDays(i.toLong())
            val rec = log[date.toString()]
            val checked = rec?.let { it.planCheckedIn || it.wordCheckedIn || it.grammarCheckedIn } ?: false
            val isToday = date == today
            Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.weight(1f)) {
                Text(listOf("一", "二", "三", "四", "五", "六", "日")[i], style = AppType.small, color = palette.secondaryText)
                Spacer(Modifier.height(4.dp))
                Box(
                    Modifier.size(32.dp).clip(CircleShape)
                        .background(if (checked) palette.doneGreen.copy(alpha = 0.16f) else palette.softFill)
                        .then(if (isToday) Modifier.background(palette.accent.copy(alpha = 0.12f)) else Modifier),
                    contentAlignment = Alignment.Center,
                ) {
                    if (checked) Text("记", style = AppType.captionBold, color = palette.doneGreen)
                    else Text("${date.dayOfMonth}", style = AppType.caption, color = if (isToday) palette.accent else palette.secondaryText)
                }
                Spacer(Modifier.height(2.dp))
                Text("${date.dayOfMonth}", style = AppType.small, color = if (isToday) palette.accent else palette.tertiaryText)
            }
        }
    }
}

@Composable
private fun BookTile(title: String, count: String, icon: ImageVector, color: Color, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val palette = LocalPalette.current
    Row(
        modifier.clip(RoundedCornerShape(12.dp)).background(palette.background.copy(alpha = 0.6f)).clickable(onClick = onClick).padding(horizontal = 10.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(28.dp).clip(RoundedCornerShape(7.dp)).background(color), contentAlignment = Alignment.Center) {
            Icon(icon, contentDescription = null, tint = Color.White, modifier = Modifier.size(16.dp))
        }
        Spacer(Modifier.width(8.dp))
        Column(Modifier.weight(1f)) {
            Text(title, style = AppType.footnote, color = palette.secondaryText)
            Text(count, style = AppType.headline)
        }
    }
}

@Composable
private fun ToolRow(title: String, subtitle: String, icon: ImageVector, onClick: () -> Unit) {
    val palette = LocalPalette.current
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(8.dp)).clickable(onClick = onClick).padding(vertical = 9.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, contentDescription = null, tint = palette.accent, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(title, style = AppType.body)
            Text(subtitle, style = AppType.footnote, color = palette.secondaryText)
        }
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = null, tint = palette.tertiaryText, modifier = Modifier.size(18.dp))
    }
}

@Composable
fun PrimarySmallButton(text: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val palette = LocalPalette.current
    Box(
        modifier.clip(RoundedCornerShape(10.dp)).background(palette.accentFill).clickable(onClick = onClick).padding(horizontal = 14.dp, vertical = 9.dp),
        contentAlignment = Alignment.Center,
    ) { Text(text, color = Color.White, style = AppType.subheadlineBold) }
}

@Composable
fun SecondarySmallButton(text: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val palette = LocalPalette.current
    Box(
        modifier.clip(RoundedCornerShape(10.dp)).background(palette.softFill).clickable(onClick = onClick).padding(horizontal = 14.dp, vertical = 9.dp),
        contentAlignment = Alignment.Center,
    ) { Text(text, color = palette.accent, style = AppType.subheadlineBold) }
}