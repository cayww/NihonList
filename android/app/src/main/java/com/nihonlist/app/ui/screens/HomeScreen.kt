package com.nihonlist.app.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.RadioButtonUnchecked
import androidx.compose.material.icons.filled.Timelapse
import androidx.compose.material.icons.outlined.AutoStories
import androidx.compose.material.icons.outlined.BarChart
import androidx.compose.material.icons.outlined.Book
import androidx.compose.material.icons.outlined.BookmarkBorder
import androidx.compose.material.icons.outlined.EditNote
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material.icons.outlined.FormatIndentIncrease
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.TextFields
import androidx.compose.material.icons.outlined.Verified
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import androidx.navigation.NavGraph.Companion.findStartDestination
import com.nihonlist.app.AppViewModel
import com.nihonlist.app.data.StudyDayRecord
import com.nihonlist.app.data.StudyMode
import com.nihonlist.app.data.TodayPlanModule
import com.nihonlist.app.data.TodayPlanSummary
import com.nihonlist.app.ui.components.CompletionStamp
import com.nihonlist.app.ui.components.GlassIconButton
import com.nihonlist.app.ui.components.GrowingProgressBar
import com.nihonlist.app.ui.nav.Routes
import com.nihonlist.app.ui.nav.go
import com.nihonlist.app.ui.theme.AppType
import com.nihonlist.app.ui.theme.LocalPalette
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import java.time.temporal.TemporalAdjusters

/** 首页（对应 iOS Views/HomeView.swift）：固定页头 + 今日计划主卡 + 本周打卡 + 学习本 / 工具箱入口。 */
@Composable
fun HomeScreen(vm: AppViewModel, nav: NavController) {
    val state by vm.state.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val store = vm.store
    val summary = remember(state, state.studyLog, vm.contentVersion.value) { store.todayPlanSummary() }
    val today = LocalDate.now()

    Column(Modifier.fillMaxSize().background(palette.background)) {
        // 固定页头：标题 + 倒计时 + 玻璃设置按钮
        Row(
            Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = 16.dp).heightIn(min = 56.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text("NihonList", fontSize = 28.sp, fontWeight = FontWeight.Bold, color = if (palette.isDark) Color.White else Color.Black, maxLines = 1)
            Spacer(Modifier.weight(1f))
            Text(jlptCountdownText(today), fontSize = 13.sp, fontWeight = FontWeight.Medium, color = palette.secondaryText, maxLines = 1)
            Spacer(Modifier.width(10.dp))
            GlassIconButton(backdrop = null, icon = Icons.Filled.Settings, contentDescription = "设置", onClick = { nav.go(Routes.SETTINGS) }, size = 44.dp)
        }

        // 内容区：单列优先一屏填满（主卡吃剩余高度），小屏回退滚动
        val screenHeightDp = LocalConfiguration.current.screenHeightDp
        val content: @Composable (Boolean) -> Unit = { fill ->
            Column(
                Modifier.fillMaxWidth().padding(horizontal = 16.dp).padding(top = 8.dp, bottom = 96.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                HeroCard(
                    summary = summary,
                    modifier = if (fill) Modifier.fillMaxWidth().weight(1f) else Modifier.fillMaxWidth().heightIn(min = 280.dp),
                    onOpenTab = { route ->
                        nav.navigateToTab(route)
                    },
                )
                WeekCard(today = today, log = state.studyLog)
                BooksCard(
                    starredWords = state.wordStates.count { it.value.starredAt != null },
                    starredGrammar = state.grammarStates.count { it.value.starred },
                    wrong = state.wrongBook.count { !it.isFavorite },
                    favorites = state.wrongBook.count { it.isFavorite },
                    notes = state.notes.size,
                    onOpen = { nav.go(it) },
                )
                ToolsCard(onOpen = { nav.go(it) })
            }
        }
        if (screenHeightDp >= 640) {
            Box(Modifier.weight(1f).fillMaxWidth()) { content(true) }
        } else {
            Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState())) { content(false) }
        }
    }
}

private fun NavController.navigateToTab(route: String) {
    navigate(route) {
        popUpTo(graph.findStartDestination().id) { saveState = true }
        launchSingleTop = true
        restoreState = true
    }
}

/** 距离下一次 JLPT（每年 7 月、12 月第一个周日）的天数文案（对应 iOS jlptCountdownText）。 */
fun jlptCountdownText(today: LocalDate): String {
    val next = nextJlptDate(today)
    val days = ChronoUnit.DAYS.between(today, next)
    return when {
        days <= 0 -> "今日 JLPT 考试"
        else -> "距 JLPT $days 天"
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

// ---------------------------------------------------------------------------
// 今日计划主卡（对应 iOS heroCard）
// ---------------------------------------------------------------------------

@Composable
private fun HeroCard(summary: TodayPlanSummary, modifier: Modifier = Modifier, onOpenTab: (String) -> Unit) {
    val palette = LocalPalette.current
    Column(
        modifier.clip(RoundedCornerShape(24.dp)).background(palette.card).padding(16.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("今日计划", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = if (palette.isDark) Color.White else Color.Black)
            Spacer(Modifier.weight(1f))
            if (summary.hasTasks) {
                if (summary.todayCheckedIn && !summary.allDone) {
                    Text(
                        "今日已打卡", fontSize = 12.sp, fontWeight = FontWeight.Medium, color = palette.doneGreen,
                        modifier = Modifier.clip(RoundedCornerShape(50)).background(palette.doneGreen.copy(alpha = 0.12f)).padding(horizontal = 7.dp, vertical = 2.dp),
                    )
                    Spacer(Modifier.width(6.dp))
                }
                Text("已完成 ${summary.completedTasks} / ${summary.totalTasks} 组", fontSize = 13.sp, color = palette.secondaryText)
            }
        }

        if (!summary.hasPlan) {
            Box(Modifier.fillMaxWidth().weight(1f).heightIn(min = 180.dp), contentAlignment = Alignment.Center) {
                Text("暂时没有学习计划", fontSize = 15.sp, color = palette.secondaryText, textAlign = TextAlign.Center)
            }
            return@Column
        }

        if (summary.hasTasks) {
            Spacer(Modifier.height(10.dp))
            GrowingProgressBar(
                progress = if (summary.totalTasks > 0) summary.completedTasks.toFloat() / summary.totalTasks else 0f,
                modifier = Modifier.fillMaxWidth(),
                color = if (summary.allDone) palette.doneGreen else palette.accent,
                height = 6.dp,
            )
            Spacer(Modifier.height(4.dp))
            summary.word?.let { m ->
                HeroModuleRow(title = "单词", module = m) { onOpenTab(Routes.WORDS) }
            }
            if (summary.word != null && summary.grammar != null) {
                Box(Modifier.fillMaxWidth().padding(start = 46.dp).height(0.5.dp).background(palette.separator.copy(alpha = 0.3f)))
            }
            summary.grammar?.let { m ->
                HeroModuleRow(title = "语法", module = m) { onOpenTab(Routes.GRAMMAR) }
            }
            summary.deferredNotice?.let { notice ->
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(top = 6.dp)) {
                    Icon(Icons.Filled.Timelapse, contentDescription = null, tint = palette.secondaryText, modifier = Modifier.size(15.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(notice, fontSize = 13.sp, color = palette.secondaryText)
                }
            }
            Spacer(Modifier.weight(1f))
            Spacer(Modifier.height(10.dp))
            val next = nextModule(summary)
            if (summary.allDone) {
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
                    CompletionStamp(size = 24.dp)
                    Spacer(Modifier.width(10.dp))
                    Text("今日计划已完成", fontSize = 15.sp, fontWeight = FontWeight.Medium, color = palette.doneGreen)
                }
            } else if (next != null) {
                Box(
                    Modifier.fillMaxWidth().height(50.dp).clip(RoundedCornerShape(14.dp)).background(palette.accentFill)
                        .clickable { onOpenTab(next.first) },
                    contentAlignment = Alignment.Center,
                ) {
                    Text("开始学${next.second}", fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = Color.White)
                }
            }
        } else {
            // 有学习计划但今日无任务：骨架占位 + 延迟提示
            Spacer(Modifier.height(10.dp))
            Box(Modifier.fillMaxWidth().height(6.dp).clip(RoundedCornerShape(3.dp)).background(Color(if (palette.isDark) 0x14FFFFFF else 0x12000000)))
            Spacer(Modifier.height(12.dp))
            val notice = summary.deferredNotice
            if (notice != null) {
                Column(Modifier.fillMaxWidth().weight(1f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                    Icon(Icons.Filled.Timelapse, contentDescription = null, tint = palette.accent, modifier = Modifier.size(22.dp))
                    Spacer(Modifier.height(8.dp))
                    Text("今天暂无学习任务", fontSize = 15.sp, fontWeight = FontWeight.Medium, color = palette.secondaryText)
                    Spacer(Modifier.height(4.dp))
                    Text(notice, fontSize = 13.sp, color = palette.secondaryText, textAlign = TextAlign.Center)
                }
            } else {
                Column(Modifier.fillMaxWidth().weight(1f), verticalArrangement = Arrangement.Center) {
                    SkeletonModuleRow()
                    Box(Modifier.fillMaxWidth().padding(start = 46.dp).height(0.5.dp).background(palette.separator.copy(alpha = 0.2f)))
                    SkeletonModuleRow()
                }
            }
            Spacer(Modifier.height(12.dp))
            Box(
                Modifier.fillMaxWidth().height(50.dp).clip(RoundedCornerShape(14.dp)).background(Color(if (palette.isDark) 0x14FFFFFF else 0x12000000)),
                contentAlignment = Alignment.Center,
            ) {
                Box(Modifier.width(92.dp).height(14.dp).clip(RoundedCornerShape(7.dp)).background(Color(if (palette.isDark) 0x24FFFFFF else 0x1F000000)))
            }
        }
    }
}

private fun nextModule(summary: TodayPlanSummary): Pair<String, String>? {
    summary.word?.let { if (!it.isDone) return Routes.WORDS to "单词" }
    summary.grammar?.let { if (!it.isDone) return Routes.GRAMMAR to "语法" }
    return null
}

@Composable
private fun SkeletonModuleRow() {
    val palette = LocalPalette.current
    val bar = Color(if (palette.isDark) 0x1FFFFFFF else 0x1A000000)
    Row(Modifier.fillMaxWidth().padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(34.dp).clip(CircleShape).background(bar))
        Spacer(Modifier.width(12.dp))
        Column(verticalArrangement = Arrangement.spacedBy(7.dp)) {
            Box(Modifier.width(54.dp).height(14.dp).clip(RoundedCornerShape(5.dp)).background(bar))
            Box(Modifier.width(104.dp).height(11.dp).clip(RoundedCornerShape(4.dp)).background(bar))
        }
        Spacer(Modifier.weight(1f))
        Box(Modifier.width(36.dp).height(12.dp).clip(RoundedCornerShape(5.dp)).background(bar))
    }
}

@Composable
private fun HeroModuleRow(title: String, module: TodayPlanModule, onClick: () -> Unit) {
    val palette = LocalPalette.current
    val status = when {
        module.isDone -> "已完成"
        module.doneTasks > 0 -> "进行中"
        else -> "待学"
    }
    Row(
        Modifier.fillMaxWidth().clickable(onClick = onClick).padding(vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (module.isDone) {
            CompletionStamp(size = 24.dp)
        } else {
            Icon(
                if (module.doneTasks > 0) Icons.Filled.Timelapse else Icons.Filled.RadioButtonUnchecked,
                contentDescription = null,
                tint = if (module.doneTasks > 0) palette.accent else palette.secondaryText.copy(alpha = 0.6f),
                modifier = Modifier.size(24.dp),
            )
        }
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(title, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = if (palette.isDark) Color.White else Color.Black)
            Text(module.itemsText, fontSize = 13.sp, color = palette.secondaryText, maxLines = 2, modifier = Modifier.padding(top = 3.dp))
        }
        Spacer(Modifier.width(8.dp))
        Text(status, fontSize = 13.sp, fontWeight = FontWeight.Medium, color = if (module.isDone) palette.doneGreen else palette.secondaryText)
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = null, tint = palette.secondaryText.copy(alpha = 0.5f), modifier = Modifier.size(16.dp))
    }
}

// ---------------------------------------------------------------------------
// 本周打卡（对应 iOS weekCard）
// ---------------------------------------------------------------------------

@Composable
private fun WeekCard(today: LocalDate, log: Map<String, StudyDayRecord>) {
    val palette = LocalPalette.current
    val monday = today.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))
    val days = (0 until 7).map { monday.plusDays(it.toLong()) }
    val doneCount = days.count { d -> log[d.toString()]?.planCheckedIn == true }
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(palette.card).padding(16.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("本周打卡", fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = if (palette.isDark) Color.White else Color.Black)
            Spacer(Modifier.weight(1f))
            Text("已打卡 $doneCount 天", fontSize = 13.sp, color = palette.secondaryText)
        }
        Spacer(Modifier.height(12.dp))
        Row(Modifier.fillMaxWidth()) {
            days.forEachIndexed { index, date ->
                val rec = log[date.toString()]
                val done = rec?.planCheckedIn == true
                val partial = !done && rec != null
                val isToday = date == today
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(listOf("一", "二", "三", "四", "五", "六", "日")[index], fontSize = 12.sp, color = palette.secondaryText)
                    Spacer(Modifier.height(5.dp))
                    Box(
                        Modifier.size(30.dp).clip(CircleShape).then(
                            if (isToday) Modifier.border(1.5.dp, palette.accent, CircleShape) else Modifier,
                        ),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            "${date.dayOfMonth}",
                            fontSize = 15.sp,
                            fontWeight = if (isToday) FontWeight.Bold else FontWeight.Medium,
                            color = if (isToday) palette.accent else (if (palette.isDark) Color.White else Color.Black),
                        )
                    }
                    if (done || partial) {
                        Spacer(Modifier.height(5.dp))
                        if (done) {
                            Box(Modifier.size(22.dp).border(1.2.dp, palette.accent, RoundedCornerShape(5.dp)), contentAlignment = Alignment.Center) {
                                Text("済", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = palette.accent)
                            }
                        } else {
                            Box(Modifier.height(22.dp), contentAlignment = Alignment.Center) {
                                Box(Modifier.size(11.dp).border(1.5.dp, palette.secondaryText.copy(alpha = 0.55f), CircleShape))
                            }
                        }
                    }
                }
            }
        }
    }
}

// ---------------------------------------------------------------------------
// 学习本 / 工具箱（对应 iOS booksCard / toolsCard compact）
// ---------------------------------------------------------------------------

@Composable
private fun SectionEntryCard(title: String, content: @Composable androidx.compose.foundation.layout.RowScope.() -> Unit) {
    val palette = LocalPalette.current
    Column(Modifier.fillMaxWidth()) {
        Text(title, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = palette.secondaryText, modifier = Modifier.padding(start = 6.dp, bottom = 6.dp))
        Row(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(palette.card).padding(horizontal = 8.dp, vertical = 12.dp),
            horizontalArrangement = Arrangement.spacedBy(4.dp),
            verticalAlignment = Alignment.Top,
        ) { content() }
    }
}

@Composable
private fun CompactEntry(
    modifier: Modifier = Modifier,
    icon: ImageVector? = null,
    iconSlot: (@Composable () -> Unit)? = null,
    title: String,
    count: Int? = null,
    unit: String? = null,
    onClick: () -> Unit,
) {
    val palette = LocalPalette.current
    val fg = if (palette.isDark) Color.White else Color.Black
    Column(
        modifier.heightIn(min = 64.dp).clip(RoundedCornerShape(10.dp)).clickable(onClick = onClick),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        if (iconSlot != null) {
            Box(Modifier.heightIn(min = 22.dp).size(22.dp), contentAlignment = Alignment.Center) { iconSlot() }
        } else if (icon != null) {
            Icon(icon, contentDescription = null, tint = fg, modifier = Modifier.heightIn(min = 22.dp).size(22.dp))
        }
        Text(title, fontSize = 13.sp, fontWeight = FontWeight.Medium, color = if (palette.isDark) Color.White else Color.Black, maxLines = 2, textAlign = TextAlign.Center)
        if (count != null) {
            Text("$count $unit", fontSize = 12.sp, color = palette.secondaryText, maxLines = 2, textAlign = TextAlign.Center)
        }
    }
}

@Composable
private fun BooksCard(starredWords: Int, starredGrammar: Int, wrong: Int, favorites: Int, notes: Int, onOpen: (String) -> Unit) {
    SectionEntryCard("学习本") {
        CompactEntry(modifier = Modifier.weight(1f), icon = Icons.Outlined.Book, title = "生词本", count = starredWords, unit = "个生词") { onOpen(Routes.WORDBOOK) }
        CompactEntry(modifier = Modifier.weight(1f), icon = Icons.Outlined.AutoStories, title = "语法本", count = starredGrammar, unit = "条语法") { onOpen(Routes.GRAMMARBOOK) }
        CompactEntry(modifier = Modifier.weight(1f), icon = Icons.Outlined.BookmarkBorder, title = "错题本", count = wrong, unit = "道错题") { onOpen(Routes.WRONGBOOK) }
        CompactEntry(modifier = Modifier.weight(1f), icon = Icons.Outlined.FavoriteBorder, title = "收藏本", count = favorites, unit = "道收藏") { onOpen(Routes.FAVORITES) }
        CompactEntry(modifier = Modifier.weight(1f), icon = Icons.Outlined.EditNote, title = "笔记本", count = notes, unit = "篇笔记") { onOpen(Routes.NOTES) }
    }
}

@Composable
private fun ToolsCard(onOpen: (String) -> Unit) {
    val palette = LocalPalette.current
    SectionEntryCard("工具箱") {
        CompactEntry(modifier = Modifier.weight(1f), icon = Icons.Outlined.Search, title = "全局搜索") { onOpen(Routes.SEARCH) }
        CompactEntry(modifier = Modifier.weight(1f), icon = Icons.Outlined.BarChart, title = "学习统计") { onOpen(Routes.STATS) }
        CompactEntry(modifier = Modifier.weight(1f), icon = Icons.Outlined.Verified, title = "真题成绩") { onOpen(Routes.EXAM_RECORDS) }
        CompactEntry(modifier = Modifier.weight(1f), iconSlot = {
            Box(Modifier.size(20.dp).border(1.6.dp, if (palette.isDark) Color.White else Color.Black, RoundedCornerShape(4.dp)), contentAlignment = Alignment.Center) {
                Text("A", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = if (palette.isDark) Color.White else Color.Black)
            }
        }, title = "五十音表") { onOpen(Routes.KANA) }
        CompactEntry(modifier = Modifier.weight(1f), icon = Icons.Outlined.FormatIndentIncrease, title = "句法解析") { onOpen(Routes.SENTENCE_ANALYSIS) }
    }
}

// ---------------------------------------------------------------------------
// 兼容保留：空计划页使用的小按钮
// ---------------------------------------------------------------------------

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
