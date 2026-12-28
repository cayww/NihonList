package com.nihonlist.app.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.StarBorder
import androidx.compose.material.icons.filled.VolumeUp
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.nihonlist.app.AppViewModel
import com.nihonlist.app.data.AIService
import com.nihonlist.app.data.DisplayMode
import com.nihonlist.app.data.GrammarExample
import com.nihonlist.app.data.GrammarPoint
import com.nihonlist.app.data.GrammarTapBehavior
import com.nihonlist.app.data.GrammarTask
import com.nihonlist.app.data.PlanSubject
import com.nihonlist.app.data.SingleStyle
import com.nihonlist.app.data.SortMode
import com.nihonlist.app.data.TaskKind
import com.nihonlist.app.domain.PlanScheduler
import com.nihonlist.app.ui.components.ChoiceDialog
import com.nihonlist.app.ui.components.ChoiceOption
import com.nihonlist.app.ui.components.BadgeTag
import com.nihonlist.app.ui.components.EmptyHint
import com.nihonlist.app.ui.components.GlassIconButton
import com.nihonlist.app.ui.components.GrowingProgressBar
import com.nihonlist.app.ui.components.HardnessBar
import com.nihonlist.app.ui.components.SectionCard
import com.nihonlist.app.ui.components.SelectChip
import com.nihonlist.app.ui.components.SubPageBar
import com.nihonlist.app.ui.components.ToggleRow
import com.nihonlist.app.ui.nav.Routes
import com.nihonlist.app.ui.nav.back
import com.nihonlist.app.ui.nav.go
import com.nihonlist.app.ui.theme.AppType
import com.nihonlist.app.ui.theme.LocalPalette
import kotlinx.coroutines.launch
import ui.feice.mochi.effect.glass.LocalMochiBackdrop
import kotlin.random.Random

private enum class GrammarFilter(val title: String) {
    ALL("全部"), STARRED("语法本"), HARD("不熟次数 ≥ 3"), UNMARKED("未标记");
}

/** 记语法页（对应 iOS Views/GrammarPlanView.swift / GrammarView.swift）。 */
@Composable
fun GrammarScreen(vm: AppViewModel, nav: NavController) {
    val state by vm.state.collectAsStateWithLifecycle()
    val ui by vm.ui.collectAsStateWithLifecycle()
    val settings by vm.settings.collectAsStateWithLifecycle()
    val contentVersion by vm.contentVersion.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val backdrop = LocalMochiBackdrop.current
    val scope = rememberCoroutineScope()
    val store = vm.store
    val plan = store.grammarPlan

    var filterName by rememberSaveable { mutableStateOf(GrammarFilter.ALL.name) }
    val filter = GrammarFilter.valueOf(filterName)
    var dialog by rememberSaveable { mutableStateOf<String?>(null) }
    var menuOpen by rememberSaveable { mutableStateOf(false) }
    var revealed by remember { mutableStateOf(setOf<String>()) }

    if (plan == null) {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Row(Modifier.fillMaxWidth().padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
                Text("语法", style = AppType.largeTitle, modifier = Modifier.weight(1f))
                GlassIconButton(backdrop, Icons.Filled.Search, "搜索", { nav.go(Routes.SEARCH) })
            }
            NoPlanView(title = "还没有语法学习计划", onCreate = { nav.go(Routes.newPlan(PlanSubject.GRAMMAR.name)) }, onSetup = { nav.go(Routes.PLAN_CENTER) })
        }
        return
    }

    val planRev = plan.currentDay to plan.dayDone
    val tasks = remember(state, ui.grammarViewDay, planRev) { store.grammarTasksFor(ui.grammarViewDay) }
    val currentTask = remember(tasks, ui.grammarSelectedTaskId) { tasks.firstOrNull { it.id == ui.grammarSelectedTaskId } ?: tasks.firstOrNull() }
    val allVisible = remember(state, planRev, currentTask?.listIndex, contentVersion) { currentTask?.listIndex?.let { store.visibleGrammarPoints(it) } ?: emptyList() }
    val visible = remember(allVisible, filterName, state.grammarStates) {
        allVisible.filter { p ->
            val st = store.grammarState(p.id)
            when (filter) {
                GrammarFilter.ALL -> true
                GrammarFilter.STARRED -> st.starred
                GrammarFilter.HARD -> st.hardness >= 3
                GrammarFilter.UNMARKED -> !st.starred && !st.mastered && st.hardness == 0
            }
        }
    }
    val viewDay = ui.grammarViewDay
    val doneCount = tasks.count { it.done }
    val progress = if (tasks.isNotEmpty()) doneCount.toFloat() / tasks.size else 0f
    val masteredCount = allVisible.count { store.grammarState(it.id).mastered }

    val isWide = androidx.compose.ui.platform.LocalConfiguration.current.screenWidthDp >= 600
    Row(Modifier.fillMaxSize().statusBarsPadding()) {
      if (isWide) {
        Column(Modifier.width(300.dp).fillMaxSize().padding(horizontal = 12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
          Spacer(Modifier.height(4.dp))
        Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            DayNavButton(Icons.AutoMirrored.Filled.KeyboardArrowLeft, enabled = ui.grammarViewDay > 1, description = "上一天") { vm.launch { store.goPrevGrammarDay() } }
            Column(Modifier.weight(1f).padding(horizontal = 4.dp)) {
                if (store.isViewingNextGrammarDay()) Text("下一天内容 · 可继续学习", style = AppType.footnote, color = palette.accent)
                else Text("已完成 $doneCount/${tasks.size} 项", style = AppType.subheadline, color = palette.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Spacer(Modifier.height(5.dp))
                GrowingProgressBar(progress = progress, modifier = Modifier.fillMaxWidth())
            }
            DayNavButton(Icons.AutoMirrored.Filled.KeyboardArrowRight, enabled = store.canGoNextGrammarDay(), description = "下一天") { vm.launch { store.goNextGrammarDay() } }
        }

        if (tasks.isNotEmpty()) {
            Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                tasks.forEach { t ->
                    GrammarTaskChip(t, selected = currentTask?.id == t.id) { vm.launch { store.selectGrammarTask(t.id) }; revealed = emptySet() }
                }
            }
        }


          Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            tasks.forEach { t ->
              GrammarTaskChip(t, selected = currentTask?.id == t.id) { vm.launch { store.selectGrammarTask(t.id) }; revealed = emptySet() }
            }
          }
        }
        Box(Modifier.width(1.dp).fillMaxSize().background(palette.separator))
      }
      Column(Modifier.weight(1f).fillMaxSize()) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text("第 $viewDay 天", style = AppType.largeTitle)
                Text(store.grammarPlanTitle(plan.config), style = AppType.subheadline, color = palette.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            GlassIconButton(backdrop, Icons.Filled.Search, "搜索", { nav.go(Routes.SEARCH) })
            Spacer(Modifier.width(6.dp))
            GlassIconButton(backdrop, Icons.Filled.CalendarMonth, "语法日历", { dialog = "calendar" })
            Spacer(Modifier.width(6.dp))
            Box {
                GlassIconButton(backdrop, Icons.Filled.MoreHoriz, "更多", { menuOpen = true })
                DropdownMenu(expanded = menuOpen, onDismissRequest = { menuOpen = false }, containerColor = palette.card) {
                    val act = { a: String -> menuOpen = false; a }
                    DropdownMenuItem(text = { Text("语法测验") }, onClick = { val a = act("quiz"); if (a == "quiz") nav.go(Routes.GRAMMAR_QUIZ) })
                    DropdownMenuItem(text = { Text("拼句练习") }, onClick = { val a = act("spell"); if (a == "spell") nav.go(Routes.GRAMMAR_SPELLING) })
                    DropdownMenuItem(text = { Text("显示与点击") }, onClick = { dialog = act("display") })
                    DropdownMenuItem(text = { Text("筛选当前语法单") }, onClick = { dialog = act("filter") })
                    DropdownMenuItem(text = { Text("排序") }, onClick = { dialog = act("sort") })
                    DropdownMenuItem(text = { Text("语法本") }, onClick = { val a = act("book"); if (a == "book") nav.go(Routes.GRAMMARBOOK) })
                    DropdownMenuItem(text = { Text("语法设置") }, onClick = { val a = act("settings"); if (a == "settings") nav.go(Routes.GRAMMAR_SETTINGS) })
                    DropdownMenuItem(text = { Text("学习计划") }, onClick = { val a = act("plan"); if (a == "plan") nav.go(Routes.PLAN_CENTER) })
                    DropdownMenuItem(text = { Text("新建语法计划") }, onClick = { val a = act("new"); if (a == "new") nav.go(Routes.newPlan(PlanSubject.GRAMMAR.name)) })
                }
            }
        }

        if (!isWide) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            DayNavButton(Icons.AutoMirrored.Filled.KeyboardArrowLeft, enabled = ui.grammarViewDay > 1, description = "上一天") { vm.launch { store.goPrevGrammarDay() } }
            Column(Modifier.weight(1f).padding(horizontal = 4.dp)) {
                if (store.isViewingNextGrammarDay()) Text("下一天内容 · 可继续学习", style = AppType.footnote, color = palette.accent)
                else Text("已完成 $doneCount/${tasks.size} 项", style = AppType.subheadline, color = palette.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Spacer(Modifier.height(5.dp))
                GrowingProgressBar(progress = progress, modifier = Modifier.fillMaxWidth())
            }
            DayNavButton(Icons.AutoMirrored.Filled.KeyboardArrowRight, enabled = store.canGoNextGrammarDay(), description = "下一天") { vm.launch { store.goNextGrammarDay() } }
        }

        if (tasks.isNotEmpty()) {
            Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                tasks.forEach { t ->
                    GrammarTaskChip(t, selected = currentTask?.id == t.id) { vm.launch { store.selectGrammarTask(t.id) }; revealed = emptySet() }
                }
            }
        }

        }
        if (currentTask == null) {
            Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                Text("今天没有需要新学或复习的语法", style = AppType.subheadline, color = palette.secondaryText)
            }
        } else {
            LazyColumn(Modifier.weight(1f).fillMaxWidth(), contentPadding = PaddingValues(bottom = 120.dp)) {
                if (currentTask.done) {
                    item(key = "done-${currentTask.id}") {
                        Column(Modifier.fillMaxWidth().padding(vertical = 14.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                            Icon(Icons.Filled.CheckCircle, contentDescription = null, tint = palette.doneGreen, modifier = Modifier.size(26.dp))
                            Text("已完成${currentTask.displayName}的${currentTask.kind.title}", style = AppType.subheadline, color = palette.secondaryText, modifier = Modifier.padding(top = 6.dp))
                        }
                    }
                }
                itemsIndexed(visible, key = { _, p -> p.id }) { index, p ->
                    val display = store.grammarMeaning(p)
                    GrammarRow(
                        index = index + 1, point = p, display = display, hardness = store.grammarHardness(p.id),
                        mastered = store.grammarState(p.id).mastered,
                        mode = settings.grammarDisplayMode, singleStyle = settings.grammarSingleStyle,
                        revealed = p.id in revealed,
                        onTap = { isLeft ->
                            val behavior = settings.grammarTapBehavior
                            val bump = when (behavior) {
                                GrammarTapBehavior.DEFAULT -> true
                                GrammarTapBehavior.LEFT_SPEAK_ONLY -> !isLeft
                                GrammarTapBehavior.RIGHT_SPEAK_ONLY -> isLeft
                                GrammarTapBehavior.SPEAK_ONLY -> false
                            }
                            vm.speech.speakExample(p.pattern, com.nihonlist.app.util.GrammarSpeech.patternText(p.pattern), com.nihonlist.app.util.ExampleKind.GRAMMAR, settings.speechRate)
                            if (bump) vm.launch { store.addGrammarHardness(p.id) }
                        },
                        onLongPress = { nav.go(Routes.grammarDetail(p.id)) },
                        onRevealToggle = { revealed = if (p.id in revealed) revealed - p.id else revealed + p.id },
                    )
                }
                if (masteredCount > 0) {
                    item(key = "mastered") {
                        Row(Modifier.fillMaxWidth().clickable { nav.go(Routes.GRAMMARBOOK) }.padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                            Icon(Icons.Filled.CheckCircle, contentDescription = null, tint = palette.doneGreen, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.width(8.dp))
                            Text("已掌握 $masteredCount 条", style = AppType.subheadline, modifier = Modifier.weight(1f))
                            Text("查看", style = AppType.subheadline, color = palette.accent)
                        }
                    }
                }
                if (!currentTask.done) {
                    item(key = "cta") {
                        Column(Modifier.padding(horizontal = 16.dp, vertical = 10.dp)) {
                            Box(
                                Modifier.fillMaxWidth().height(50.dp).clip(RoundedCornerShape(12.dp)).background(palette.accentFill).clickable { scope.launch { store.grammarCheckIn(currentTask) } },
                                contentAlignment = Alignment.Center,
                            ) { Text(currentTask.actionTitle, color = Color.White, style = AppType.calloutBold) }
                            val remaining = tasks.count { !it.done }
                            Text(if (remaining <= 1) "完成后自动进入下一天" else "还有 $remaining 个任务未完成", style = AppType.footnote, color = palette.secondaryText, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth().padding(top = 8.dp))
                        }
                    }
                }
            }
        }
    }

    when (dialog) {
        "calendar" -> PlanCalendarDialog(
            title = "语法日历",
            maxDay = PlanScheduler.grammarMaxDay(plan),
            currentDay = plan.currentDay,
            viewDay = viewDay,
            dayDoneCount = { d -> PlanScheduler.grammarTasks(plan, d).let { list -> list.count { it.done } to list.size } },
            canJump = { store.canJumpGrammarDay(it) },
            onJump = { vm.launch { store.jumpGrammarDay(it) }; dialog = null; revealed = emptySet() },
            onDismiss = { dialog = null },
        )
        "filter" -> ChoiceDialog(
            title = "筛选当前语法单",
            options = GrammarFilter.entries.map { ChoiceOption(it.name, it.title, null, it == filter) },
            onDismiss = { dialog = null },
            onSelect = { v -> filterName = v; dialog = null; revealed = emptySet() },
        )
        "sort" -> ChoiceDialog(
            title = "排序",
            options = SortMode.entries.map { ChoiceOption(it.name, it.title, null, it == plan.sortMode) },
            onDismiss = { dialog = null },
            onSelect = { v -> vm.launch { store.setGrammarSortMode(SortMode.valueOf(v)) }; dialog = null; revealed = emptySet() },
        )
        "display" -> GrammarDisplayClickDialog(
            displayMode = settings.grammarDisplayMode, singleStyle = settings.grammarSingleStyle, tapBehavior = settings.grammarTapBehavior,
            onDismiss = { dialog = null },
            onDisplay = { v -> vm.store.updateSettings { it.copy(grammarDisplayMode = v) }; revealed = emptySet() },
            onSingle = { v -> vm.store.updateSettings { it.copy(grammarSingleStyle = v) }; revealed = emptySet() },
            onTap = { v -> vm.store.updateSettings { it.copy(grammarTapBehavior = v) }; revealed = emptySet() },
        )
    }
    }
}

@Composable
fun GrammarTaskChip(task: GrammarTask, selected: Boolean, onClick: () -> Unit) {
    val palette = LocalPalette.current
    val bg = when {
        selected -> palette.accent.copy(alpha = 0.14f)
        task.done -> palette.doneGreen.copy(alpha = 0.12f)
        else -> palette.softFill
    }
    val fg = when {
        task.done -> palette.doneGreen
        selected -> palette.accent
        else -> Color.Unspecified
    }
    Row(Modifier.clip(RoundedCornerShape(18.dp)).background(bg).clickable(onClick = onClick).padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        if (task.done) {
            Icon(Icons.Filled.Check, contentDescription = null, tint = palette.doneGreen, modifier = Modifier.size(13.dp))
            Spacer(Modifier.width(3.dp))
        }
        Text(task.displayName, style = if (selected) AppType.subheadlineBold else AppType.subheadline, color = fg)
        Spacer(Modifier.width(5.dp))
        Text(
            if (task.kind == TaskKind.LEARN) "新学" else "复习", style = AppType.small,
            color = if (task.done) palette.doneGreen else palette.secondaryText,
            modifier = Modifier.clip(RoundedCornerShape(4.dp)).background(palette.card.copy(alpha = 0.7f)).padding(horizontal = 4.dp, vertical = 1.dp),
        )
    }
}

/** 语法行（对应 iOS GrammarPlanView.swift 的 GrammarRow）。 */
@Composable
fun GrammarRow(
    index: Int,
    point: GrammarPoint,
    display: String,
    hardness: Int,
    mastered: Boolean,
    mode: DisplayMode,
    singleStyle: SingleStyle,
    revealed: Boolean,
    onTap: (isLeft: Boolean) -> Unit,
    onLongPress: () -> Unit,
    onRevealToggle: () -> Unit,
) {
    val palette = LocalPalette.current
    var rowWidth by remember { mutableStateOf(1) }
    val showPattern = mode != DisplayMode.CHINESE_ONLY || revealed
    val showMeaning = mode != DisplayMode.JAPANESE_ONLY || revealed
    val patternMasked = singleStyle == SingleStyle.HIDDEN && mode == DisplayMode.CHINESE_ONLY && !revealed
    val meaningMasked = singleStyle == SingleStyle.HIDDEN && mode == DisplayMode.JAPANESE_ONLY && !revealed
    val showPatternCol = showPattern || patternMasked
    val showMeaningCol = showMeaning || meaningMasked
    Row(
        Modifier.fillMaxWidth().heightIn(min = 60.dp).padding(vertical = 10.dp)
            .onSizeChanged { rowWidth = maxOf(1, it.width) }
            .pointerInput(point.id, patternMasked, meaningMasked, revealed) {
                detectTapGestures(
                    onTap = { offset ->
                        val leftPx = with(density) { (10 + 26 + 130 + 4).dp.toPx() }
                        when {
                            patternMasked -> onRevealToggle()
                            meaningMasked && offset.x > leftPx -> onRevealToggle()
                            else -> onTap(offset.x < rowWidth / 2f)
                        }
                    },
                    onLongPress = { onLongPress() },
                )
            },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        HardnessBar(level = hardness)
        Spacer(Modifier.width(6.dp))
        Text("$index", fontSize = 13.sp, color = palette.secondaryText, textAlign = TextAlign.Center, modifier = Modifier.width(26.dp))
        when {
            showPatternCol && showMeaningCol -> {
                Box(Modifier.width(130.dp).padding(horizontal = 2.dp), contentAlignment = Alignment.Center) {
                    GrammarPatternColumn(point, patternMasked, palette.accent, palette.secondaryText, palette.softFill)
                }
                Box(Modifier.weight(1f).padding(horizontal = 6.dp), contentAlignment = Alignment.Center) {
                    GrammarMeaningColumn(display, meaningMasked, mastered, palette)
                }
            }
            showPatternCol -> Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                GrammarPatternColumn(point, patternMasked, palette.accent, palette.secondaryText, palette.softFill)
            }
            else -> Box(Modifier.weight(1f).padding(horizontal = 6.dp), contentAlignment = Alignment.Center) {
                GrammarMeaningColumn(display, meaningMasked, mastered, palette)
            }
        }
    }
}

@Composable
private fun GrammarPatternColumn(point: GrammarPoint, masked: Boolean, accent: Color, secondary: Color, softFill: Color) {
    if (masked) {
        Text("点按显示句型", fontSize = 14.sp, fontWeight = FontWeight.Medium, color = accent, maxLines = 1, modifier = Modifier.clip(RoundedCornerShape(8.dp)).background(softFill).padding(horizontal = 10.dp, vertical = 6.dp))
        return
    }
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(3.dp), modifier = Modifier.heightIn(min = 42.dp)) {
        Text(point.pattern, fontSize = 19.sp, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
        if (point.kana.isNotEmpty()) Text(point.kana, fontSize = 13.sp, color = secondary, textAlign = TextAlign.Center, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
private fun GrammarMeaningColumn(display: String, masked: Boolean, mastered: Boolean, palette: com.nihonlist.app.ui.theme.AppPalette) {
    if (masked) {
        Text("点按显示含义", fontSize = 14.sp, fontWeight = FontWeight.Medium, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(8.dp)).background(palette.softFill).padding(horizontal = 12.dp, vertical = 6.dp))
        return
    }
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Text(display, fontSize = 15.sp, textAlign = TextAlign.Center, maxLines = 4, overflow = TextOverflow.Ellipsis)
        if (mastered) Text("已掌握", fontSize = 11.sp, color = palette.doneGreen, modifier = Modifier.padding(top = 2.dp))
    }
}

@Composable
fun GrammarDisplayClickDialog(
    displayMode: DisplayMode,
    singleStyle: SingleStyle,
    tapBehavior: GrammarTapBehavior,
    onDismiss: () -> Unit,
    onDisplay: (DisplayMode) -> Unit,
    onSingle: (SingleStyle) -> Unit,
    onTap: (GrammarTapBehavior) -> Unit,
) {
    val palette = LocalPalette.current
    androidx.compose.ui.window.Dialog(onDismissRequest = onDismiss) {
        Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(palette.card).padding(18.dp)) {
            Text("语法显示与点击", style = AppType.headline)
            Spacer(Modifier.height(10.dp))
            Text("显示模式", style = AppType.footnote, color = palette.secondaryText)
            Row(Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                DisplayMode.entries.forEach { m -> SelectChip(m.title, m == displayMode) { onDisplay(m) } }
            }
            if (displayMode != DisplayMode.BILINGUAL) {
                Spacer(Modifier.height(10.dp))
                Text("单语样式（语法）", style = AppType.footnote, color = palette.secondaryText)
                Row(Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    SingleStyle.entries.forEach { s -> SelectChip(s.title, s == singleStyle) { onSingle(s) } }
                }
            }
            Spacer(Modifier.height(10.dp))
            Text("点击行为（语法）", style = AppType.footnote, color = palette.secondaryText)
            Column(Modifier.padding(top = 4.dp)) {
                GrammarTapBehavior.entries.forEach { b ->
                    Column(Modifier.fillMaxWidth().clickable { onTap(b) }.padding(vertical = 6.dp)) {
                        Text(b.title, style = if (b == tapBehavior) AppType.subheadlineBold else AppType.subheadline, color = if (b == tapBehavior) palette.accent else Color.Unspecified)
                        Text(b.detail, style = AppType.caption, color = palette.secondaryText)
                    }
                }
            }
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                TextButton(onClick = onDismiss) { Text("完成", color = palette.accent) }
            }
        }
    }
}

/** 语法详情（对应 iOS Views/GrammarDetailView.swift）。 */
@Composable
fun GrammarDetailScreen(vm: AppViewModel, nav: NavController, pointId: String) {
    val state by vm.state.collectAsStateWithLifecycle()
    val settings by vm.settings.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val backdrop = LocalMochiBackdrop.current
    val scope = rememberCoroutineScope()
    val store = vm.store
    val point = vm.content.pointInAnyLibrary(pointId) ?: vm.content.point(pointId)
    if (point == null) {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            SubPageBar("语法详情", onBack = { nav.back() })
            EmptyHint("未找到该语法")
        }
        return
    }
    val gs = store.grammarState(point.id)
    val meaning = store.grammarMeaning(point)
    var editing by rememberSaveable { mutableStateOf(false) }
    var aiLoading by remember { mutableStateOf(false) }
    var noteEditing by remember { mutableStateOf(false) }
    val key = "grammar:${point.id}"
    val ai = state.aiExplanations[key]
    val note = state.notes[key]

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar(title = "语法详情", onBack = { nav.back() }, actions = {
            GlassIconButton(backdrop, if (gs.starred) Icons.Filled.Star else Icons.Filled.StarBorder, "收藏", { vm.launch { store.toggleGrammarStarred(point.id) } }, tint = if (gs.starred) palette.accent else null, size = 34.dp)
        })
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp)) {
            item(key = "head") {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text(point.pattern, fontSize = 28.sp, fontWeight = FontWeight.Bold)
                        if (point.kana.isNotEmpty()) Text(point.kana, fontSize = 16.sp, color = palette.secondaryText)
                        Row(Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                            if (point.level.isNotEmpty()) BadgeTag(if (point.level == "未分级") "其他语法" else "JLPT ${point.level}", palette.doneGreen)
                            if (point.category.isNotBlank()) BadgeTag(point.category)
                            if (gs.mastered) BadgeTag("已掌握", palette.doneGreen)
                        }
                    }
                    GlassIconButton(backdrop, Icons.Filled.VolumeUp, "朗读", { vm.speech.speakExample(point.pattern, com.nihonlist.app.util.GrammarSpeech.patternText(point.pattern), com.nihonlist.app.util.ExampleKind.GRAMMAR, settings.speechRate) }, size = 44.dp, tint = palette.accent)
                }
                SectionCard(Modifier.padding(top = 10.dp)) {
                    Text("含义", style = AppType.footnote, color = palette.secondaryText)
                    Text(meaning, style = AppType.title, modifier = Modifier.padding(top = 4.dp))
                    if (!gs.meaningOverride.isNullOrEmpty()) Text("（自定义释义）", style = AppType.caption, color = palette.secondaryText)
                    Spacer(Modifier.height(10.dp))
                    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        SelectChip("编辑释义", false) { editing = true }
                        SelectChip(if (gs.mastered) "取消已掌握" else "标记已掌握", gs.mastered) { vm.launch { store.toggleGrammarMastered(point.id) } }
                        SelectChip(if (gs.starred) "移出语法本" else "加入语法本", gs.starred) { vm.launch { store.toggleGrammarStarred(point.id) } }
                        SelectChip(if (aiLoading) "AI 思考中…" else "AI 讲解", ai != null) {
                            if (!aiLoading) {
                                aiLoading = true
                                scope.launch {
                                    AIService.explainGrammar(point, null, store.currentSettings)
                                        .onSuccess { c -> store.putAIExplanation(key, "grammar", point.id, c, store.currentSettings.aiProvider.title, store.currentSettings.aiModel) }
                                        .onFailure { store.showToast(it.message ?: "AI 请求失败") }
                                    aiLoading = false
                                }
                            }
                        }
                    }
                    Spacer(Modifier.height(10.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text("不熟次数 ${gs.hardness}", style = AppType.subheadline, color = palette.secondaryText, modifier = Modifier.weight(1f))
                        SelectChip("−1", false) { vm.launch { store.decreaseGrammarHardness(point.id) } }
                        Spacer(Modifier.width(6.dp))
                        SelectChip("+1", false) { vm.launch { store.addGrammarHardness(point.id) } }
                    }
                }
            }
            if (ai != null) {
                item(key = "ai") {
                    SectionCard(Modifier.padding(top = 12.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(Icons.Filled.AutoAwesome, contentDescription = null, tint = Color(0xFF8B5CF6), modifier = Modifier.size(16.dp))
                            Spacer(Modifier.width(6.dp))
                            Text("AI 讲解", style = AppType.headline, modifier = Modifier.weight(1f))
                            Text("重新生成", style = AppType.footnote, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable {
                                if (!aiLoading) {
                                    aiLoading = true
                                    scope.launch {
                                        AIService.explainGrammar(point, null, store.currentSettings)
                                            .onSuccess { c -> store.putAIExplanation(key, "grammar", point.id, c, store.currentSettings.aiProvider.title, store.currentSettings.aiModel) }
                                            .onFailure { store.showToast(it.message ?: "AI 请求失败") }
                                        aiLoading = false
                                    }
                                }
                            })
                        }
                        Text(ai.content, style = AppType.subheadline, modifier = Modifier.padding(top = 8.dp))
                    }
                }
            }
            item(key = "senses") {
                point.senses.forEachIndexed { si, sense ->
                    SectionCard(Modifier.padding(top = 12.dp)) {
                        val heading = sense.meaning.ifBlank { sense.jpMeaning.ifBlank { if (point.senses.size > 1) "用法 ${si + 1}" else "用法" } }
                        Text(heading, style = AppType.headline)
                        if (sense.jpMeaning.isNotBlank() && sense.jpMeaning != heading) Text("日语释义：${sense.jpMeaning}", style = AppType.subheadline, color = palette.secondaryText, modifier = Modifier.padding(top = 4.dp))
                        if (sense.connection.isNotBlank()) DetailBlock("接续", sense.connection)
                        if (sense.category.isNotBlank()) DetailBlock("类别", sense.category)
                        if (sense.explainCN.isNotBlank()) DetailBlock("说明", sense.explainCN)
                        if (sense.attentionCN.isNotBlank()) DetailBlock("注意", sense.attentionCN, palette.wrong)
                        sense.examples.forEachIndexed { ei, ex ->
                            GrammarExampleRow(ex) { vm.speech.speakExample(ex.jp, com.nihonlist.app.util.GrammarSpeech.exampleText(ex.jp), com.nihonlist.app.util.ExampleKind.GRAMMAR, settings.speechRate) }
                            if (ei != sense.examples.lastIndex) Spacer(Modifier.height(8.dp))
                        }
                    }
                }
            }
            point.comparisons.filter { it.text.isNotBlank() || it.names.isNotEmpty() }.forEachIndexed { ci, cmp ->
                item(key = "cmp-$ci") {
                    SectionCard(Modifier.padding(top = 12.dp)) {
                        Text("辨析" + if (cmp.names.isNotEmpty()) "：${cmp.names.joinToString(" / ")}" else "", style = AppType.headline)
                        if (cmp.text.isNotBlank()) Text(cmp.text, style = AppType.subheadline, modifier = Modifier.padding(top = 6.dp))
                    }
                }
            }
            if (point.similar.isNotEmpty()) {
                item(key = "similar") {
                    SectionCard(Modifier.padding(top = 12.dp)) {
                        Text("相似语法", style = AppType.headline)
                        Row(Modifier.padding(top = 8.dp).horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            point.similar.forEach { name ->
                                val target = remember(name) { vm.content.allPointsAcrossLibraries().firstOrNull { it.pattern == name } ?: vm.content.allPointsAcrossLibraries().firstOrNull { it.pattern.contains(name) } }
                                SelectChip(name, false) { if (target != null) nav.go(Routes.grammarDetail(target.id)) }
                            }
                        }
                    }
                }
            }
            item(key = "note") {
                SectionCard(Modifier.padding(top = 12.dp, bottom = 30.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text("笔记", style = AppType.headline, modifier = Modifier.weight(1f))
                        Text(if (note == null) "添加" else "编辑", style = AppType.footnote, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable { noteEditing = true })
                    }
                    Text(note?.content?.ifEmpty { "（空）" } ?: "还没有笔记，点为该语法添加一条笔记。", style = AppType.subheadline, color = if (note == null) palette.secondaryText else Color.Unspecified, modifier = Modifier.padding(top = 6.dp))
                }
            }
        }
    }

    if (editing) {
        var text by remember { mutableStateOf(gs.meaningOverride ?: "") }
        val base = point.displayMeaning
        AlertDialog(
            onDismissRequest = { editing = false }, containerColor = palette.card,
            title = { Text("编辑释义", style = AppType.headline) },
            text = { Column { Text("原释义：$base", style = AppType.footnote, color = palette.secondaryText); Spacer(Modifier.height(8.dp)); OutlinedTextField(value = text, onValueChange = { text = it }, placeholder = { Text(base) }, minLines = 2) } },
            confirmButton = { TextButton(onClick = { vm.launch { store.setGrammarMeaning(point, text) }; editing = false }) { Text("保存", color = palette.accent) } },
            dismissButton = { TextButton(onClick = { editing = false }) { Text("取消", color = palette.secondaryText) } },
        )
    }
    if (noteEditing) {
        var text by remember { mutableStateOf(note?.content ?: "") }
        AlertDialog(
            onDismissRequest = { noteEditing = false }, containerColor = palette.card,
            title = { Text("笔记 · ${point.pattern}", style = AppType.headline) },
            text = { OutlinedTextField(value = text, onValueChange = { text = it }, minLines = 4, placeholder = { Text("写下接续要点、例句或易混语法…") }) },
            confirmButton = {
                TextButton(onClick = {
                    vm.launch { if (text.isBlank()) store.deleteNote(key) else store.saveNote(key, (note ?: com.nihonlist.app.data.UserNote()).copy(content = text)) }
                    noteEditing = false
                }) { Text("保存", color = palette.accent) }
            },
            dismissButton = { TextButton(onClick = { noteEditing = false }) { Text("取消", color = palette.secondaryText) } },
        )
    }
}

@Composable
private fun DetailBlock(title: String, content: String, contentColor: Color = Color.Unspecified) {
    val palette = LocalPalette.current
    Column(Modifier.padding(top = 10.dp)) {
        Text(title, style = AppType.footnote, color = palette.secondaryText)
        Text(content, style = AppType.subheadline, color = contentColor, modifier = Modifier.padding(top = 2.dp))
    }
}

@Composable
private fun GrammarExampleRow(ex: GrammarExample, onClick: () -> Unit) {
    val palette = LocalPalette.current
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(8.dp)).clickable(onClick = onClick).padding(vertical = 3.dp)) {
        Text(ex.jp, style = AppType.body)
        if (!ex.r.isNullOrEmpty()) Text(ex.r, style = AppType.footnote, color = palette.secondaryText)
        Text(ex.zh, style = AppType.subheadline, color = palette.secondaryText)
    }
}

/** 语法本（对应 iOS Views/GrammarBookView.swift）：收藏的语法，支持筛选、进入详情、移出。 */
@Composable
fun GrammarBookScreen(vm: AppViewModel, nav: NavController) {
    val state by vm.state.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val store = vm.store
    val ids = remember(state.grammarStates) { store.starredGrammarIDs() }
    val points = remember(state.grammarStates, vm.contentVersion.value) { ids.mapNotNull { vm.content.pointInAnyLibrary(it) } }
    var levelFilter by rememberSaveable { mutableStateOf("全部") }
    val levels = remember(points) { listOf("全部") + points.map { it.level.ifEmpty { "未分级" } }.distinct() }
    val visible = points.filter { levelFilter == "全部" || it.level.ifEmpty { "未分级" } == levelFilter }

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar(title = "语法本（${points.size}）", onBack = { nav.back() })
        if (points.isEmpty()) {
            EmptyHint("语法本为空。\n在语法详情里点 ☆ 即可把语法加入语法本。")
        } else {
            Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                levels.forEach { l -> SelectChip(if (l == "未分级") "其他语法" else l, l == levelFilter) { levelFilter = l } }
            }
            LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 6.dp)) {
                items(visible, key = { it.id }) { p ->
                    val gs = store.grammarState(p.id)
                    SectionCard(Modifier.padding(vertical = 5.dp).clickable { nav.go(Routes.grammarDetail(p.id)) }) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                Text(p.pattern, style = AppType.bodyBold)
                                if (p.kana.isNotEmpty()) Text(p.kana, style = AppType.footnote, color = palette.secondaryText)
                                Text(store.grammarMeaning(p), style = AppType.subheadline, color = palette.secondaryText, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 3.dp))
                            }
                            Icon(Icons.Filled.Star, contentDescription = "移出语法本", tint = palette.accent, modifier = Modifier.size(30.dp).clip(RoundedCornerShape(8.dp)).clickable { vm.launch { store.unstarGrammar(p.id) } }.padding(5.dp))
                        }
                        Row(Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                            BadgeTag(if (p.level.isEmpty()) "未分级" else "JLPT ${p.level}")
                            if (p.category.isNotBlank()) BadgeTag(p.category)
                            if (gs.mastered) BadgeTag("已掌握", palette.doneGreen)
                            if (gs.hardness > 0) Text("不熟 ${gs.hardness}", style = AppType.caption, color = palette.secondaryText)
                        }
                    }
                }
            }
        }
    }
}

// ---------------------------------------------------------------------------
// 语法测验与拼句练习
// ---------------------------------------------------------------------------

private data class GqQuestion(val point: GrammarPoint, val prompt: String, val answer: String, val options: List<String>, val answerIndex: Int, val patternToMeaning: Boolean)

private fun buildGrammarQuestions(points: List<GrammarPoint>, display: (GrammarPoint) -> String, patternToMeaning: Boolean, pool: List<GrammarPoint>, count: Int = 10): List<GqQuestion> {
    val rng = Random(System.nanoTime())
    val chosen = points.shuffled(rng).take(count)
    return chosen.map { p ->
        val correct = if (patternToMeaning) display(p) else p.pattern
        val distractorPool = (pool.filter { it.id != p.id }.map { if (patternToMeaning) display(it) else it.pattern }.distinct() - correct).filter { it.isNotBlank() }.shuffled(rng)
        val distractors = distractorPool.take(3)
        val options = (listOf(correct) + distractors).shuffled(rng)
        GqQuestion(
            point = p,
            prompt = if (patternToMeaning) p.pattern else display(p),
            answer = correct,
            options = options,
            answerIndex = options.indexOf(correct),
            patternToMeaning = patternToMeaning,
        )
    }
}

/** 语法测验（对应 iOS Views/GrammarQuizView.swift）：范围（弱项/语法本/当前任务）× 题型（看句型选含义/看含义选句型）。 */
@Composable
fun GrammarQuizScreen(vm: AppViewModel, nav: NavController) {
    val state by vm.state.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val scope = rememberCoroutineScope()
    val store = vm.store
    var scopeKey by rememberSaveable { mutableStateOf("weak") }
    var patternToMeaning by rememberSaveable { mutableStateOf(true) }
    var started by rememberSaveable { mutableStateOf(false) }
    var questionSeed by rememberSaveable { mutableStateOf(0) }
    var index by rememberSaveable { mutableStateOf(0) }
    var correctCount by rememberSaveable { mutableStateOf(0) }
    var selectedIndex by rememberSaveable { mutableStateOf(-1) }
    val wrongIds = remember { mutableStateListOf<String>() }
    var finished by rememberSaveable { mutableStateOf(false) }

    val pool = remember(vm.contentVersion.value) { vm.content.allPointsAcrossLibraries() }
    val scopePoints: List<GrammarPoint> = remember(scopeKey, state, vm.contentVersion.value) {
        when (scopeKey) {
            "starred" -> pool.filter { store.grammarState(it.id).starred }
            "current" -> store.grammarPlan?.let { p -> p.lists.flatten().mapNotNull { vm.content.pointInAnyLibrary(it) } } ?: emptyList()
            else -> pool.filter { store.grammarHardness(it.id) >= 2 }
        }
    }
    val questions = remember(started, questionSeed) {
        if (!started) emptyList()
        else buildGrammarQuestions(scopePoints, { store.grammarMeaning(it) }, patternToMeaning, pool)
    }

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar("语法测验", onBack = { nav.back() })
        if (!started || questions.isEmpty()) {
            Column(Modifier.fillMaxSize().padding(16.dp)) {
                Text("范围", style = AppType.footnote, color = palette.secondaryText)
                Row(Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    SelectChip("弱项语法", scopeKey == "weak") { scopeKey = "weak" }
                    SelectChip("语法本", scopeKey == "starred") { scopeKey = "starred" }
                    SelectChip("当前任务", scopeKey == "current") { scopeKey = "current" }
                }
                Text(
                    when (scopeKey) {
                        "starred" -> if (scopePoints.isEmpty()) "语法本还是空的。" else "语法本：${scopePoints.size} 条语法"
                        "current" -> if (scopePoints.isEmpty()) "当前语法任务暂无可用语法。" else "当前任务：${scopePoints.size} 条语法"
                        else -> if (scopePoints.isEmpty()) "先在语法行多点几次，把不熟次数提到 2 以上。" else "弱项语法：${scopePoints.size} 条语法"
                    },
                    style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 8.dp),
                )
                Spacer(Modifier.height(14.dp))
                Text("题型", style = AppType.footnote, color = palette.secondaryText)
                Row(Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    SelectChip("看句型选含义", patternToMeaning) { patternToMeaning = true }
                    SelectChip("看含义选句型", !patternToMeaning) { patternToMeaning = false }
                }
                Spacer(Modifier.height(14.dp))
                Text("可用语法：${scopePoints.size} 条", style = AppType.footnote, color = palette.secondaryText)
                Spacer(Modifier.height(18.dp))
                Box(
                    Modifier.fillMaxWidth().height(48.dp).clip(RoundedCornerShape(12.dp)).background(if (scopePoints.isEmpty()) palette.softFill else palette.accentFill),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        "开始测试", color = if (scopePoints.isEmpty()) palette.secondaryText else Color.White, style = AppType.calloutBold,
                        modifier = Modifier.fillMaxSize().clickable(enabled = scopePoints.isNotEmpty()) {
                            index = 0; correctCount = 0; selectedIndex = -1; wrongIds.clear(); finished = false; questionSeed++; started = true
                        },
                    )
                }
            }
            return@Column
        }
        if (finished) {
            LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp)) {
                item {
                    Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                        Text("$correctCount / ${questions.size}", fontSize = 44.sp, fontWeight = FontWeight.Bold, color = palette.accent)
                        Text("答对 $correctCount 题", style = AppType.headline, modifier = Modifier.padding(top = 4.dp))
                        Spacer(Modifier.height(16.dp))
                    }
                }
                if (wrongIds.isNotEmpty()) {
                    item { Text("错题（${wrongIds.size}）", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(vertical = 6.dp)) }
                    items(wrongIds.toList(), key = { "w-$it" }) { id ->
                        val p = vm.content.pointInAnyLibrary(id)
                        if (p != null) {
                            SectionCard(Modifier.padding(vertical = 5.dp).clickable { nav.go(Routes.grammarDetail(p.id)) }) {
                                Text(p.pattern, style = AppType.bodyBold)
                                Text(store.grammarMeaning(p), style = AppType.subheadline, color = palette.secondaryText, modifier = Modifier.padding(top = 2.dp))
                            }
                        }
                    }
                }
                item {
                    Row(Modifier.fillMaxWidth().padding(top = 14.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Box(Modifier.weight(1f).height(46.dp).clip(RoundedCornerShape(12.dp)).background(palette.accentFill).clickable { index = 0; correctCount = 0; selectedIndex = -1; wrongIds.clear(); finished = false; questionSeed++ }, contentAlignment = Alignment.Center) {
                            Text("再来一组", color = Color.White, style = AppType.calloutBold)
                        }
                        Box(Modifier.weight(1f).height(46.dp).clip(RoundedCornerShape(12.dp)).background(palette.softFill).clickable { started = false; finished = false }, contentAlignment = Alignment.Center) {
                            Text("返回列表", color = palette.accent, style = AppType.calloutBold)
                        }
                    }
                }
            }
            return@Column
        }

        val q = questions[index]
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp)) {
            item {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text("第 ${index + 1} / ${questions.size} 题", style = AppType.subheadline, color = palette.secondaryText, modifier = Modifier.weight(1f))
                    Text("正确 $correctCount", style = AppType.subheadline, color = palette.doneGreen)
                }
                GrowingProgressBar(progress = (index + 1).toFloat() / questions.size, modifier = Modifier.fillMaxWidth().padding(top = 8.dp))
                SectionCard(Modifier.padding(top = 14.dp)) {
                    Text(if (q.patternToMeaning) "看句型选含义" else "看含义选句型", style = AppType.footnote, color = palette.secondaryText)
                    Text(q.prompt, style = AppType.title, modifier = Modifier.padding(top = 6.dp))
                    if (q.patternToMeaning && q.point.kana.isNotEmpty()) Text(q.point.kana, style = AppType.subheadline, color = palette.secondaryText)
                    Row(Modifier.padding(top = 8.dp).clickable { vm.speech.speakExample(q.point.pattern, com.nihonlist.app.util.GrammarSpeech.patternText(q.point.pattern), com.nihonlist.app.util.ExampleKind.GRAMMAR, vm.settings.value.speechRate) }, verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Filled.VolumeUp, contentDescription = "朗读", tint = palette.accent, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(4.dp))
                        Text("朗读句型", style = AppType.footnote, color = palette.accent)
                    }
                }
                q.options.forEachIndexed { i, opt ->
                    val answered = selectedIndex >= 0
                    val bg = when {
                        !answered -> palette.card
                        i == q.answerIndex -> palette.doneGreen.copy(alpha = 0.16f)
                        i == selectedIndex -> palette.wrong.copy(alpha = 0.16f)
                        else -> palette.card
                    }
                    val border = when {
                        !answered -> palette.separator
                        i == q.answerIndex -> palette.doneGreen
                        i == selectedIndex -> palette.wrong
                        else -> palette.separator
                    }
                    Row(
                        Modifier.fillMaxWidth().padding(top = 10.dp).clip(RoundedCornerShape(12.dp)).background(bg).border(1.dp, border, RoundedCornerShape(12.dp)).clickable(enabled = !answered) {
                            selectedIndex = i
                            val ok = i == q.answerIndex
                            if (ok) correctCount++ else wrongIds.add(q.point.id)
                            scope.launch { store.recordGrammarQuizAnswer(q.point.id, ok) }
                        }.padding(horizontal = 14.dp, vertical = 13.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(("ABCD").getOrNull(i)?.toString() ?: "${i + 1}", style = AppType.subheadlineBold, color = palette.accent, modifier = Modifier.width(24.dp))
                        Text(opt, style = AppType.callout, modifier = Modifier.weight(1f))
                    }
                }
                if (selectedIndex >= 0) {
                    val last = index == questions.lastIndex
                    Box(Modifier.fillMaxWidth().padding(top = 18.dp).height(48.dp).clip(RoundedCornerShape(12.dp)).background(palette.accentFill).clickable {
                        if (last) finished = true else { index++; selectedIndex = -1 }
                    }, contentAlignment = Alignment.Center) {
                        Text(if (last) "查看结果" else "下一题", color = Color.White, style = AppType.calloutBold)
                    }
                }
            }
        }
    }
}

private data class SpellItem(val level: String, val prompt: String, val sub: String, val hint: String, val answer: String, val displayAnswer: String)

/** 拼句练习（对应 iOS Views/GrammarSpellingView.swift）：按顺序点选字符拼出语法句型/答案。 */
@Composable
fun GrammarSpellingScreen(vm: AppViewModel, nav: NavController) {
    val palette = LocalPalette.current
    val scope = rememberCoroutineScope()
    val store = vm.store
    val settings by vm.settings.collectAsStateWithLifecycle()
    var bank by remember { mutableStateOf<List<SpellItem>?>(null) }
    var levelFilter by rememberSaveable { mutableStateOf("全部") }
    var started by rememberSaveable { mutableStateOf(false) }
    var round by rememberSaveable { mutableStateOf(0) }
    var index by rememberSaveable { mutableStateOf(0) }
    val picked = remember { mutableStateListOf<Int>() }
    var checked by remember { mutableStateOf(false) }
    var correctCount by rememberSaveable { mutableStateOf(0) }
    var wrongCount by rememberSaveable { mutableStateOf(0) }
    var finished by rememberSaveable { mutableStateOf(false) }
    var showHint by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) {
        if (bank == null) {
            val items = vm.content.spellingBank()
            val mapped = items.mapNotNull { it ->
                val ans = it.answer.ifBlank { it.answerKana }.trim()
                if (ans.isEmpty()) return@mapNotNull null
                SpellItem(
                    level = it.level,
                    prompt = it.question.ifBlank { it.patternPrompt ?: "" },
                    sub = it.context?.takeIf { c -> c.isNotBlank() } ?: it.contextZh.orEmpty(),
                    hint = it.hint,
                    answer = ans,
                    displayAnswer = it.answer.ifBlank { it.answerKana },
                )
            }
            bank = mapped
        }
    }

    val all = bank
    val levels = remember(all) { listOf("全部") + (all.orEmpty().map { it.level.ifEmpty { "其他" } }.distinct()) }
    val filtered = remember(all, levelFilter) { all.orEmpty().filter { levelFilter == "全部" || it.level.ifEmpty { "其他" } == levelFilter } }
    val queue = remember(started, round, levelFilter) { if (started) filtered.shuffled().take(10) else emptyList() }

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar("拼句模式", onBack = { nav.back() })
        if (all == null) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { Text("正在载入题库…", style = AppType.subheadline, color = palette.secondaryText) }
            return@Column
        }
        if (!started || queue.isEmpty()) {
            Column(Modifier.fillMaxSize().padding(16.dp)) {
                SectionCard {
                    Text("拼句模式", style = AppType.headline)
                    Text("按顺序点选字符，拼出与提示相符的日语语法句型或词语。", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 4.dp))
                }
                Spacer(Modifier.height(14.dp))
                Text("范围", style = AppType.footnote, color = palette.secondaryText)
                Row(Modifier.padding(top = 6.dp).horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    levels.forEach { l -> SelectChip(if (l == "其他") "其他" else "JLPT $l", l == levelFilter) { levelFilter = l } }
                }
                Spacer(Modifier.height(14.dp))
                Text("共 ${filtered.size} 题，每轮随机 10 题", style = AppType.footnote, color = palette.secondaryText)
                Spacer(Modifier.height(18.dp))
                Box(
                    Modifier.fillMaxWidth().height(48.dp).clip(RoundedCornerShape(12.dp)).background(if (filtered.isEmpty()) palette.softFill else palette.accentFill),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        "开始拼句", color = if (filtered.isEmpty()) palette.secondaryText else Color.White, style = AppType.calloutBold,
                        modifier = Modifier.fillMaxSize().clickable(enabled = filtered.isNotEmpty()) {
                            started = true; finished = false; index = 0; correctCount = 0; wrongCount = 0; picked.clear(); checked = false; showHint = false; round++
                        },
                    )
                }
            }
            return@Column
        }
        if (finished) {
            Column(Modifier.fillMaxSize().padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                Text("拼句练习完成", style = AppType.title)
                Text("正确 $correctCount 题 · 错误 $wrongCount 次", style = AppType.subheadline, color = palette.secondaryText, modifier = Modifier.padding(top = 6.dp))
                Spacer(Modifier.height(20.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxWidth()) {
                    Box(Modifier.weight(1f).height(46.dp).clip(RoundedCornerShape(12.dp)).background(palette.accentFill).clickable {
                        index = 0; correctCount = 0; wrongCount = 0; picked.clear(); checked = false; showHint = false; finished = false; round++
                    }, contentAlignment = Alignment.Center) { Text("再来一轮", color = Color.White, style = AppType.calloutBold) }
                    Box(Modifier.weight(1f).height(46.dp).clip(RoundedCornerShape(12.dp)).background(palette.softFill).clickable { started = false; finished = false }, contentAlignment = Alignment.Center) { Text("返回列表", color = palette.accent, style = AppType.calloutBold) }
                }
            }
            return@Column
        }

        val item = queue[index]
        val chars = remember(item.answer, index) { item.answer.toList() }
        val poolChars = remember(item.answer, index) {
            val list = chars.toMutableList()
            var guard = 0
            while (list.size < chars.size + 4 && guard < 200) {
                guard++
                val source = filtered.getOrNull(Random.nextInt(filtered.size))?.answer.orEmpty().toList()
                if (source.isNotEmpty()) list.add(source[Random.nextInt(source.size)])
            }
            list.shuffled()
        }
        val pickedText = picked.mapNotNull { poolChars.getOrNull(it) }.joinToString("")

        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp)) {
            item {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text("第 ${index + 1} / ${queue.size} 题", style = AppType.subheadline, color = palette.secondaryText, modifier = Modifier.weight(1f))
                    Text("正确 $correctCount", style = AppType.subheadline, color = palette.doneGreen)
                }
                GrowingProgressBar(progress = (index + 1).toFloat() / queue.size, modifier = Modifier.fillMaxWidth().padding(top = 8.dp))
                SectionCard(Modifier.padding(top = 14.dp)) {
                    if (item.prompt.isNotBlank()) Text(item.prompt, style = AppType.body, modifier = Modifier.padding(bottom = 6.dp))
                    if (item.sub.isNotBlank()) Text(item.sub, style = AppType.subheadline, color = palette.secondaryText, modifier = Modifier.padding(bottom = 6.dp))
                    if (showHint && item.hint.isNotBlank()) Text("提示：${item.hint}", style = AppType.footnote, color = palette.accent)
                    else if (showHint) Text("提示：首字为「${chars.firstOrNull() ?: ""}」，共 ${chars.size} 个字符", style = AppType.footnote, color = palette.accent)
                    if (checked) {
                        val ok = pickedText == item.answer
                        Text(if (ok) "✓ 正确：${item.displayAnswer}" else "✗ 参考答案：${item.displayAnswer}", style = AppType.subheadlineBold, color = if (ok) palette.doneGreen else palette.wrong, modifier = Modifier.padding(top = 8.dp))
                    }
                }
                Text("${chars.count { isKanjiChar(it) }} · 共 ${chars.size} 个字符 · ${pickedText.length}/${chars.size}", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 12.dp))
                // 已选槽位
                Row(Modifier.fillMaxWidth().padding(top = 8.dp).clip(RoundedCornerShape(10.dp)).background(palette.softFill).padding(12.dp), horizontalArrangement = Arrangement.Center) {
                    val slots = chars.indices.map { i -> pickedText.getOrNull(i)?.toString() ?: "＿" }
                    Text(slots.joinToString(" "), fontSize = 22.sp, fontWeight = FontWeight.Medium, color = if (checked) (if (pickedText == item.answer) palette.doneGreen else palette.wrong) else palette.accent)
                }
                if (!checked) {
                    Text("按顺序点选。", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 8.dp))
                    poolChars.forEachIndexed { pi, ch ->
                        // 单行滚动字符池
                    }
                    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        poolChars.forEachIndexed { pi, ch ->
                            val usedCount = picked.count { it == pi }
                            val usedInAnswer = pickedText.count { it == ch }
                            val maxUse = poolChars.count { it == ch } - usedInAnswer
                            Box(
                                Modifier.size(46.dp).clip(RoundedCornerShape(10.dp)).background(if (maxUse <= 0) palette.softFill.copy(alpha = 0.4f) else palette.card)
                                    .border(1.dp, palette.separator, RoundedCornerShape(10.dp))
                                    .clickable(enabled = maxUse > 0) { picked.add(pi) },
                                contentAlignment = Alignment.Center,
                            ) { Text(ch.toString(), fontSize = 22.sp, color = if (maxUse <= 0) palette.tertiaryText else Color.Unspecified) }
                        }
                    }
                    Row(Modifier.fillMaxWidth().padding(top = 12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        SelectChip("删除", false) { if (picked.isNotEmpty()) picked.removeAt(picked.lastIndex) }
                        SelectChip("清空", false) { picked.clear() }
                        SelectChip("提示", showHint) { showHint = true }
                    }
                    Box(Modifier.fillMaxWidth().padding(top = 14.dp).height(48.dp).clip(RoundedCornerShape(12.dp)).background(if (pickedText.length == chars.size) palette.accentFill else palette.softFill).clickable(enabled = pickedText.length == chars.size) {
                        checked = true
                        val ok = pickedText == item.answer
                        if (ok) {
                            correctCount++
                            if (vm.settings.value.animationsEnabled) vm.speech.speakExample(item.answer, com.nihonlist.app.util.GrammarSpeech.exampleText(item.answer), com.nihonlist.app.util.ExampleKind.GRAMMAR, settings.speechRate)
                        } else wrongCount++
                    }, contentAlignment = Alignment.Center) {
                        Text("检查", color = if (pickedText.length == chars.size) Color.White else palette.secondaryText, style = AppType.calloutBold)
                    }
                } else {
                    val ok = pickedText == item.answer
                    Box(Modifier.fillMaxWidth().padding(top = 14.dp).height(48.dp).clip(RoundedCornerShape(12.dp)).background(palette.accentFill).clickable {
                        val last = index == queue.lastIndex
                        if (last) finished = true else { index++; picked.clear(); checked = false; showHint = false }
                    }, contentAlignment = Alignment.Center) {
                        Text(if (index == queue.lastIndex) "查看结果" else if (ok) "下一题" else "继续下一题", color = Color.White, style = AppType.calloutBold)
                    }
                    if (!ok) {
                        Row(Modifier.fillMaxWidth().padding(top = 10.dp), horizontalArrangement = Arrangement.Center) {
                            SelectChip("上一题", false) { if (index > 0) { index--; picked.clear(); checked = false; showHint = false } }
                        }
                    }
                }
            }
        }
    }
}

private fun isKanjiChar(c: Char): Boolean = c in '\u4E00'..'\u9FFF'