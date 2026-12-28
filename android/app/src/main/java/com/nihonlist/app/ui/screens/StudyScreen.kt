package com.nihonlist.app.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.SnapshotStateMap
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.nihonlist.app.AppViewModel
import com.nihonlist.app.data.DisplayMode
import com.nihonlist.app.data.GrammarTapBehavior
import com.nihonlist.app.data.PlanSubject
import com.nihonlist.app.data.SingleStyle
import com.nihonlist.app.data.SortMode
import com.nihonlist.app.data.StudyTask
import com.nihonlist.app.data.TapBehavior
import com.nihonlist.app.data.TaskKind
import com.nihonlist.app.data.VocabWord
import com.nihonlist.app.data.prefs.AppSettings
import com.nihonlist.app.domain.PlanScheduler
import com.nihonlist.app.ui.components.ChoiceDialog
import com.nihonlist.app.ui.components.ChoiceOption
import com.nihonlist.app.ui.components.CompletionStamp
import com.nihonlist.app.ui.components.GlassIconButton
import com.nihonlist.app.ui.components.GrowingProgressBar
import com.nihonlist.app.ui.components.HardnessBar
import com.nihonlist.app.ui.components.SelectChip
import com.nihonlist.app.ui.nav.Routes
import com.nihonlist.app.ui.nav.go
import com.nihonlist.app.ui.theme.AppType
import com.nihonlist.app.ui.theme.LocalPalette
import kotlinx.coroutines.launch
import ui.feice.mochi.effect.glass.LocalMochiBackdrop

// ---------------------------------------------------------------------------
// 词单筛选（对应 iOS WordFilter）
// ---------------------------------------------------------------------------

enum class WordFilter(val title: String) {
    ALL("全部"), STARRED("生词本"), HARD("不会程度 ≥ 3"), UNMARKED("未标记");

    fun matches(word: VocabWord, starred: Boolean, hardness: Int): Boolean = when (this) {
        ALL -> true
        STARRED -> starred
        HARD -> hardness >= 3
        UNMARKED -> !starred && hardness == 0
    }
}

/** 记单词页（对应 iOS Views/StudyView.swift）：日切换、当日任务、词单列表、打卡。 */
@Composable
fun WordsScreen(vm: AppViewModel, nav: NavController) {
    val state by vm.state.collectAsStateWithLifecycle()
    val ui by vm.ui.collectAsStateWithLifecycle()
    val settings by vm.settings.collectAsStateWithLifecycle()
    val contentVersion by vm.contentVersion.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val backdrop = LocalMochiBackdrop.current
    val scope = rememberCoroutineScope()
    val store = vm.store
    val plan = store.plan

    var wordFilterName by rememberSaveable { mutableStateOf(WordFilter.ALL.name) }
    val wordFilter = WordFilter.valueOf(wordFilterName)
    var dialog by rememberSaveable { mutableStateOf<String?>(null) }
    var menuOpen by rememberSaveable { mutableStateOf(false) }
    var revealed by remember { mutableStateOf(setOf<String>()) }
    var knownListIndex by rememberSaveable { mutableStateOf<Int?>(null) }

    // 内容 / 计划变化时刷新派生数据
    val planRevision = plan?.let { it.currentDay to it.dayDone } ?: (0 to emptyMap())
    val tasks = remember(state, ui.wordViewDay, planRevision) { store.tasksFor(ui.wordViewDay) }
    val currentTask = remember(tasks, ui.wordSelectedTaskId) { tasks.firstOrNull { it.id == ui.wordSelectedTaskId } ?: tasks.firstOrNull() }
    val visibleWords = remember(state, planRevision, currentTask?.listIndex, wordFilterName, settings.displayMode, contentVersion) {
        val list = currentTask?.listIndex?.let { store.visibleWords(it) } ?: emptyList()
        list.filter { wordFilter.matches(it, store.isStarred(it.id), store.hardness(it.id)) }
    }

    if (plan == null) {
        NewPlanPickerScreen(vm = vm, nav = nav, subject = PlanSubject.WORDS) { option -> nav.go(Routes.planConfig(option.id)) }
        return
    }

    val viewDay = ui.wordViewDay
    val dayTasks = tasks
    val doneCount = dayTasks.count { it.done }
    val progress = if (dayTasks.isNotEmpty()) doneCount.toFloat() / dayTasks.size else 0f

    val isWide = androidx.compose.ui.platform.LocalConfiguration.current.screenWidthDp >= 600
    Row(Modifier.fillMaxSize().statusBarsPadding()) {
      if (isWide) {
        Column(Modifier.width(300.dp).fillMaxSize().padding(horizontal = 12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
          Spacer(Modifier.height(4.dp))
        // 日切换 + 进度
          Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
              DayNavButton(Icons.AutoMirrored.Filled.KeyboardArrowLeft, enabled = viewDay > 1, description = "上一天") { vm.launch { store.goPrevWordDay() } }
              Column(Modifier.weight(1f).padding(horizontal = 4.dp)) {
                  if (store.isViewingNextWordDay()) {
                      Text("下一天内容 · 可继续学习", style = AppType.footnote, color = palette.accent)
                  } else {
                      Text(progressTitle(doneCount, dayTasks.size, dayTasks), style = AppType.subheadline, color = palette.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
                  }
                  Spacer(Modifier.height(5.dp))
                  GrowingProgressBar(progress = progress, modifier = Modifier.fillMaxWidth())
              }
              DayNavButton(Icons.AutoMirrored.Filled.KeyboardArrowRight, enabled = store.canGoNextWordDay(), description = "下一天") { vm.launch { store.goNextWordDay() } }
          }
          Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            dayTasks.forEach { t ->
              val selected = currentTask?.id == t.id
              TaskChip(task = t, selected = selected) {
                vm.launch { store.selectWordTask(t.id) }
                revealed = emptySet()
              }
            }
          }
        }
        Box(Modifier.width(1.dp).fillMaxSize().background(palette.separator))
      }
      Column(Modifier.weight(1f).fillMaxSize()) {
        // 标题栏
        Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text("第 $viewDay 天", style = AppType.largeTitle)
                Text(store.planTitle(plan.config), style = AppType.subheadline, color = palette.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            GlassIconButton(backdrop, Icons.Filled.Search, "搜索", { nav.go(Routes.SEARCH) })
            Spacer(Modifier.width(6.dp))
            GlassIconButton(backdrop, Icons.Filled.CalendarMonth, "词单日历", { dialog = "calendar" })
            Spacer(Modifier.width(6.dp))
            Box {
                GlassIconButton(backdrop, Icons.Filled.MoreHoriz, "更多", { menuOpen = true })
                StudyMoreMenu(
                    expanded = menuOpen, onDismiss = { menuOpen = false },
                    onAction = { action ->
                        menuOpen = false
                        when (action) {
                            "plan" -> nav.go(Routes.PLAN_CENTER)
                            "wordSettings" -> nav.go(Routes.WORD_SETTINGS)
                            "display" -> dialog = "display"
                            "filter" -> dialog = "filter"
                            "sort" -> dialog = "sort"
                            "quiz" -> nav.go(Routes.quiz(QUIZ_SCOPE_LIST, QUIZ_MODE_WORD_TO_MEANING))
                            "dictation" -> nav.go(Routes.DICTATION)
                            "spelling" -> nav.go(Routes.SPELLING)
                            "wordbook" -> nav.go(Routes.WORDBOOK)
                            "wrongbook" -> nav.go(Routes.WRONGBOOK)
                            "newPlan" -> nav.go(Routes.newPlan(PlanSubject.WORDS.name))
                        }
                    },
                )
            }
        }

        if (!isWide) {
        // 日切换 + 进度
        Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            DayNavButton(Icons.AutoMirrored.Filled.KeyboardArrowLeft, enabled = viewDay > 1, description = "上一天") { vm.launch { store.goPrevWordDay() } }
            Column(Modifier.weight(1f).padding(horizontal = 4.dp)) {
                if (store.isViewingNextWordDay()) {
                    Text("下一天内容 · 可继续学习", style = AppType.footnote, color = palette.accent)
                } else {
                    Text(progressTitle(doneCount, dayTasks.size, dayTasks), style = AppType.subheadline, color = palette.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                Spacer(Modifier.height(5.dp))
                GrowingProgressBar(progress = progress, modifier = Modifier.fillMaxWidth())
            }
            DayNavButton(Icons.AutoMirrored.Filled.KeyboardArrowRight, enabled = store.canGoNextWordDay(), description = "下一天") { vm.launch { store.goNextWordDay() } }
        }

        // 任务胶囊
        if (dayTasks.isNotEmpty()) {
            Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                dayTasks.forEach { t ->
                    val selected = currentTask?.id == t.id
                    TaskChip(task = t, selected = selected) {
                        vm.launch { store.selectWordTask(t.id) }
                        revealed = emptySet()
                    }
                }
            }
        }

        }
        // 词单列表
        if (currentTask == null) {
            Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                Text("今天没有需要新学或复习的单词", style = AppType.subheadline, color = palette.secondaryText)
            }
        } else {
            val listIndex = currentTask.listIndex
            val knownCount = store.knownIDs(listIndex).size
            LazyColumn(Modifier.weight(1f).fillMaxWidth(), contentPadding = androidx.compose.foundation.layout.PaddingValues(bottom = 120.dp)) {
                if (currentTask.done) {
                    item(key = "done-${currentTask.id}") {
                        Column(Modifier.fillMaxWidth().padding(vertical = 14.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                            Icon(Icons.Filled.CheckCircle, contentDescription = null, tint = palette.doneGreen, modifier = Modifier.size(26.dp))
                            Text("已完成${currentTask.displayName}的${currentTask.kind.title}", style = AppType.subheadline, color = palette.secondaryText, modifier = Modifier.padding(top = 6.dp))
                        }
                    }
                }
                itemsIndexed(visibleWords, key = { _, w -> w.id }) { index, word ->
                    val display = store.meaning(word)
                    val hardness = store.hardness(word.id)
                    WordRow(
                        index = index + 1,
                        word = word,
                        display = display,
                        hardness = hardness,
                        mode = settings.displayMode,
                        singleStyle = settings.singleStyle,
                        revealed = word.id in revealed,
                        onTap = { isLeft ->
                            val behavior = settings.tapBehavior
                            val bump = when (behavior) {
                                TapBehavior.DEFAULT -> true
                                TapBehavior.LEFT_SPEAK_ONLY -> !isLeft
                                TapBehavior.RIGHT_SPEAK_ONLY -> isLeft
                                TapBehavior.SPEAK_ONLY -> false
                            }
                            vm.speech.speakWord(word, settings.vocabLibrary, settings.speechRate)
                            if (bump) vm.launch { store.addHardness(word.id) }
                        },
                        onLongPress = { nav.go(Routes.wordDetail(word.id)) },
                        onRevealToggle = { revealed = if (word.id in revealed) revealed - word.id else revealed + word.id },
                    )
                }
                if (knownCount > 0) {
                    item(key = "known") {
                        Row(
                            Modifier.fillMaxWidth().clickable { knownListIndex = listIndex }.padding(horizontal = 16.dp, vertical = 12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Icon(Icons.Filled.CheckCircle, contentDescription = null, tint = palette.doneGreen, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.width(8.dp))
                            Text("已掌握 $knownCount 词", style = AppType.subheadline, modifier = Modifier.weight(1f))
                            Text("查看", style = AppType.subheadline, color = palette.accent)
                        }
                    }
                }
                if (!currentTask.done) {
                    item(key = "cta") {
                        Column(Modifier.padding(horizontal = 16.dp, vertical = 10.dp)) {
                            Box(
                                Modifier.fillMaxWidth().height(50.dp).clip(RoundedCornerShape(12.dp)).background(palette.accentFill)
                                    .clickable { scope.launch { store.checkIn(currentTask) } },
                                contentAlignment = Alignment.Center,
                            ) { Text(currentTask.actionTitle, color = Color.White, style = AppType.calloutBold) }
                            val remaining = dayTasks.count { !it.done }
                            Text(
                                if (remaining <= 1) "完成后自动进入下一天" else "还有 $remaining 个任务未完成",
                                style = AppType.footnote, color = palette.secondaryText, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth().padding(top = 8.dp),
                            )
                        }
                    }
                }
            }
        }
    }

    // 对话框
    when (dialog) {
        "display" -> DisplayClickDialog(
            displayMode = settings.displayMode, singleStyle = settings.singleStyle, tapBehavior = settings.tapBehavior, grammar = false,
            onDismiss = { dialog = null },
            onDisplay = { v -> vm.store.updateSettings { it.copy(displayMode = v) }; revealed = emptySet() },
            onSingle = { v -> vm.store.updateSettings { it.copy(singleStyle = v) }; revealed = emptySet() },
            onTap = { v -> vm.store.updateSettings { it.copy(tapBehavior = v) }; revealed = emptySet() },
        )
        "filter" -> ChoiceDialog(
            title = "筛选当前词单",
            options = WordFilter.entries.map { ChoiceOption(it.name, it.title, null, it == wordFilter) },
            onDismiss = { dialog = null },
            onSelect = { v -> wordFilterName = v; dialog = null; revealed = emptySet() },
        )
        "sort" -> ChoiceDialog(
            title = "排序",
            options = SortMode.entries.map { ChoiceOption(it.name, it.title, null, it == plan.sortMode) },
            onDismiss = { dialog = null },
            onSelect = { v -> vm.launch { store.setWordSortMode(SortMode.valueOf(v)) }; dialog = null; revealed = emptySet() },
        )
        "calendar" -> PlanCalendarDialog(
            title = "词单日历",
            maxDay = PlanScheduler.maxDay(plan),
            currentDay = plan.currentDay,
            viewDay = viewDay,
            dayDoneCount = { d -> PlanScheduler.tasks(plan, d).let { list -> list.count { it.done } to list.size } },
            canJump = { store.canJumpWordDay(it) },
            onJump = { vm.launch { store.jumpWordDay(it) }; dialog = null; revealed = emptySet() },
            onDismiss = { dialog = null },
        )
    }

    knownListIndex?.let { idx ->
        KnownListDialog(words = store.knownWords(idx), onDismiss = { knownListIndex = null }, onRestore = { id -> vm.launch { store.restoreKnown(id, idx) } })
    }
    }
}

const val QUIZ_SCOPE_LIST = "list"
const val QUIZ_MODE_WORD_TO_MEANING = "w2m"
const val QUIZ_MODE_MEANING_TO_WORD = "m2w"
const val QUIZ_MODE_AUDIO_TO_MEANING = "a2m"

@Composable
fun NoPlanView(title: String = "还没有学习计划", onCreate: () -> Unit, onSetup: () -> Unit) {
    val palette = LocalPalette.current
    Column(Modifier.fillMaxSize().statusBarsPadding().padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        Text(title, style = AppType.title)
        Text("先选择要学的级别或词书，生成词单后即可开始学习。", style = AppType.subheadline, color = palette.secondaryText, textAlign = TextAlign.Center, modifier = Modifier.padding(top = 8.dp))
        Spacer(Modifier.height(20.dp))
        PrimarySmallButton("制定学习计划", Modifier.fillMaxWidth().height(46.dp), onCreate)
        Spacer(Modifier.height(10.dp))
        SecondarySmallButton("打开计划库", Modifier.fillMaxWidth().height(46.dp), onSetup)
    }
}

@Composable
fun DayNavButton(icon: androidx.compose.ui.graphics.vector.ImageVector, enabled: Boolean, description: String, onClick: () -> Unit) {
    val palette = LocalPalette.current
    Box(Modifier.size(40.dp).clip(CircleShape).clickable(enabled = enabled, onClick = onClick), contentAlignment = Alignment.Center) {
        Icon(icon, contentDescription = description, tint = if (enabled) palette.accent else palette.tertiaryText.copy(alpha = 0.4f), modifier = Modifier.size(24.dp))
    }
}

fun progressTitle(done: Int, total: Int, tasks: List<StudyTask>): String {
    val learn = tasks.filter { it.kind == TaskKind.LEARN }.sumOf { 1 }
    val review = total - learn
    return "已完成 $done/$total 项" + if (review > 0) " · 含 $review 个复习词单" else ""
}

@Composable
fun TaskChip(task: StudyTask, selected: Boolean, onClick: () -> Unit) {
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
    Row(
        Modifier.clip(RoundedCornerShape(18.dp)).background(bg).clickable(onClick = onClick).padding(horizontal = 12.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (task.done) {
            Icon(Icons.Filled.Check, contentDescription = null, tint = palette.doneGreen, modifier = Modifier.size(13.dp))
            Spacer(Modifier.width(3.dp))
        }
        Text(task.displayName, style = if (selected) AppType.subheadlineBold else AppType.subheadline, color = fg)
        Spacer(Modifier.width(5.dp))
        Text(
            if (task.kind == TaskKind.LEARN) "新学" else "复习",
            style = AppType.small, color = if (task.done) palette.doneGreen else palette.secondaryText,
            modifier = Modifier.clip(RoundedCornerShape(4.dp)).background(palette.card.copy(alpha = 0.7f)).padding(horizontal = 4.dp, vertical = 1.dp),
        )
    }
}

@Composable
private fun StudyMoreMenu(expanded: Boolean, onDismiss: () -> Unit, onAction: (String) -> Unit) {
    val palette = LocalPalette.current
    DropdownMenu(expanded = expanded, onDismissRequest = onDismiss, containerColor = palette.card) {
        DropdownMenuItem(text = { Text("单词测验") }, onClick = { onAction("quiz") })
        DropdownMenuItem(text = { Text("听写模式") }, onClick = { onAction("dictation") })
        DropdownMenuItem(text = { Text("拼词模式") }, onClick = { onAction("spelling") })
        DropdownMenuItem(text = { Text("显示与点击") }, onClick = { onAction("display") })
        DropdownMenuItem(text = { Text("筛选当前词单") }, onClick = { onAction("filter") })
        DropdownMenuItem(text = { Text("排序") }, onClick = { onAction("sort") })
        DropdownMenuItem(text = { Text("生词本") }, onClick = { onAction("wordbook") })
        DropdownMenuItem(text = { Text("错题本") }, onClick = { onAction("wrongbook") })
        DropdownMenuItem(text = { Text("学习计划") }, onClick = { onAction("plan") })
        DropdownMenuItem(text = { Text("单词设置") }, onClick = { onAction("wordSettings") })
        DropdownMenuItem(text = { Text("新建单词计划") }, onClick = { onAction("newPlan") })
    }
}

/** 单词行（对应 iOS StudyView.swift 的 WordRow）。 */
@Composable
fun WordRow(
    index: Int,
    word: VocabWord,
    display: String,
    hardness: Int,
    mode: DisplayMode,
    singleStyle: SingleStyle,
    revealed: Boolean,
    onTap: (isLeft: Boolean) -> Unit,
    onLongPress: () -> Unit,
    onRevealToggle: () -> Unit,
) {
    val palette = LocalPalette.current
    var rowWidth by remember { mutableStateOf(1) }
    val showWord = mode != DisplayMode.CHINESE_ONLY || revealed
    val showMeaning = mode != DisplayMode.JAPANESE_ONLY || revealed
    val wordMasked = singleStyle == SingleStyle.HIDDEN && mode == DisplayMode.CHINESE_ONLY && !revealed
    val meaningMasked = singleStyle == SingleStyle.HIDDEN && mode == DisplayMode.JAPANESE_ONLY && !revealed
    val showWordColumn = showWord || wordMasked
    val showMeaningColumn = showMeaning || meaningMasked

    Row(
        Modifier.fillMaxWidth().heightIn(min = 60.dp).padding(vertical = 10.dp)
            .onSizeChanged { rowWidth = maxOf(1, it.width) }
            .pointerInput(word.id, wordMasked, meaningMasked, revealed) {
                detectTapGestures(
                    onTap = { offset ->
                        val wordAreaPx = with(density) { (10 + 26 + 112 + 4).dp.toPx() }
                        when {
                            wordMasked -> onRevealToggle()
                            meaningMasked && offset.x > wordAreaPx -> onRevealToggle()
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
            showWordColumn && showMeaningColumn -> {
                Box(Modifier.width(112.dp).padding(horizontal = 2.dp), contentAlignment = Alignment.Center) {
                    WordColumn(word = word, masked = wordMasked, accent = palette.accent, secondary = palette.secondaryText, softFill = palette.softFill)
                }
                Box(Modifier.weight(1f).padding(horizontal = 6.dp), contentAlignment = Alignment.Center) {
                    MeaningColumn(display = display, masked = meaningMasked, accent = palette.accent, softFill = palette.softFill)
                }
            }
            showWordColumn -> Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                WordColumn(word = word, masked = wordMasked, accent = palette.accent, secondary = palette.secondaryText, softFill = palette.softFill)
            }
            else -> Box(Modifier.weight(1f).padding(horizontal = 6.dp), contentAlignment = Alignment.Center) {
                MeaningColumn(display = display, masked = meaningMasked, accent = palette.accent, softFill = palette.softFill)
            }
        }
    }
}

@Composable
fun WordColumn(word: VocabWord, masked: Boolean, accent: Color, secondary: Color, softFill: Color) {
    if (masked) {
        Text("点按显示单词", fontSize = 14.sp, fontWeight = FontWeight.Medium, color = accent, maxLines = 1, modifier = Modifier.clip(RoundedCornerShape(8.dp)).background(softFill).padding(horizontal = 10.dp, vertical = 6.dp))
        return
    }
    val hasKana = word.k != word.w
    val acc = word.a?.trim()?.takeIf { it.isNotEmpty() }
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(3.dp), modifier = Modifier.heightIn(min = 42.dp), content = {
        Text(word.w, fontSize = 20.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (hasKana || acc != null) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                if (hasKana) Text(word.k, fontSize = 13.sp, color = secondary, maxLines = 1)
                if (acc != null) Text(acc, fontSize = 13.sp, fontWeight = FontWeight.Medium, color = accent, maxLines = 1)
            }
        }
    })
}

@Composable
fun MeaningColumn(display: String, masked: Boolean, accent: Color, softFill: Color) {
    if (masked) {
        Text("点按显示释义", fontSize = 14.sp, fontWeight = FontWeight.Medium, color = accent, modifier = Modifier.clip(RoundedCornerShape(8.dp)).background(softFill).padding(horizontal = 12.dp, vertical = 6.dp))
    } else {
        Text(display, fontSize = 15.sp, textAlign = TextAlign.Center, maxLines = 4, overflow = TextOverflow.Ellipsis)
    }
}

/** 显示模式 / 单样式 / 点击行为设置对话框（单词与语法共用）。 */
@Composable
fun DisplayClickDialog(
    displayMode: DisplayMode,
    singleStyle: SingleStyle,
    tapBehavior: TapBehavior,
    grammar: Boolean,
    onDismiss: () -> Unit,
    onDisplay: (DisplayMode) -> Unit,
    onSingle: (SingleStyle) -> Unit,
    onTap: (TapBehavior) -> Unit,
) {
    val palette = LocalPalette.current
    Dialog(onDismissRequest = onDismiss) {
    Column(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(palette.card).padding(18.dp),
    ) {
        Text(if (grammar) "语法显示与点击" else "显示与点击", style = AppType.headline)
        Spacer(Modifier.height(10.dp))
        Text("显示模式", style = AppType.footnote, color = palette.secondaryText)
        Row(Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            DisplayMode.entries.forEach { m -> SelectChip(m.title, m == displayMode) { onDisplay(m) } }
        }
        if (displayMode != DisplayMode.BILINGUAL) {
            Spacer(Modifier.height(10.dp))
            Text(if (grammar) "单语样式（语法）" else "单语样式", style = AppType.footnote, color = palette.secondaryText)
            Row(Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                SingleStyle.entries.forEach { s -> SelectChip(s.title, s == singleStyle) { onSingle(s) } }
            }
        }
        Spacer(Modifier.height(10.dp))
        Text(if (grammar) "点击行为（语法）" else "点击行为", style = AppType.footnote, color = palette.secondaryText)
        Column(Modifier.padding(top = 4.dp)) {
            TapBehavior.entries.forEach { b ->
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

/** 词单日历：1..maxDay 的方块网格，已完成 / 当前 / 可回看 / 未解锁。 */
@Composable
fun PlanCalendarDialog(
    title: String,
    maxDay: Int,
    currentDay: Int,
    viewDay: Int,
    dayDoneCount: (Int) -> Pair<Int, Int>,
    canJump: (Int) -> Boolean,
    onJump: (Int) -> Unit,
    onDismiss: () -> Unit,
) {
    val palette = LocalPalette.current
    androidx.compose.material3.AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = palette.card,
        title = { Text(title, style = AppType.headline) },
        text = {
            Column {
                Text("共 ${maxDay} 天（含复习日）· 绿=已完成 · 红框=当前 · 可点击回看已完成的日子", style = AppType.footnote, color = palette.secondaryText)
                Spacer(Modifier.height(10.dp))
                LazyColumn(Modifier.height(320.dp)) {
                    items((1..maxDay).chunked(7).toList()) { rowDays ->
                        Row(Modifier.fillMaxWidth().padding(vertical = 2.dp)) {
                            rowDays.forEach { d ->
                                val (done, total) = dayDoneCount(d)
                                val complete = total > 0 && done >= total
                                val jumpable = canJump(d)
                                val isCurrent = d == currentDay
                                val isView = d == viewDay
                                Box(
                                    Modifier.weight(1f).padding(2.dp).height(34.dp).clip(RoundedCornerShape(8.dp))
                                        .background(if (complete) palette.doneGreen.copy(alpha = 0.18f) else if (isCurrent) palette.accent.copy(alpha = 0.10f) else palette.softFill.copy(alpha = 0.6f))
                                        .then(if (isCurrent) Modifier.border(1.dp, palette.accent, RoundedCornerShape(8.dp)) else if (isView) Modifier.border(1.dp, palette.accent.copy(alpha = 0.5f), RoundedCornerShape(8.dp)) else Modifier)
                                        .clickable(enabled = jumpable) { onJump(d) },
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Text(
                                        "$d",
                                        style = AppType.footnote,
                                        color = when {
                                            !jumpable && !isCurrent -> palette.tertiaryText
                                            complete -> palette.doneGreen
                                            isCurrent -> palette.accent
                                            else -> Color.Unspecified
                                        },
                                        fontWeight = if (isCurrent) FontWeight.Bold else FontWeight.Normal,
                                    )
                                }
                            }
                            repeat(7 - rowDays.size) { Spacer(Modifier.weight(1f)) }
                        }
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text("关闭", color = palette.accent) } },
    )
}

/** 今日已掌握词单的简表（点击「查看」时弹出）。 */
@Composable
fun KnownListDialog(words: List<VocabWord>, onDismiss: () -> Unit, onRestore: (String) -> Unit) {
    val palette = LocalPalette.current
    androidx.compose.material3.AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = palette.card,
        title = { Text("已掌握（本词单 ${words.size} 词）", style = AppType.headline) },
        text = {
            if (words.isEmpty()) Text("暂无已掌握单词", style = AppType.subheadline, color = palette.secondaryText)
            else LazyColumn(Modifier.height(320.dp)) {
                items(words, key = { it.id }) { w ->
                    Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(w.w, style = AppType.body)
                            Text(w.k + " · " + w.m, style = AppType.footnote, color = palette.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                        Text("恢复", style = AppType.subheadline, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable { onRestore(w.id) }.padding(6.dp))
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text("关闭", color = palette.accent) } },
    )
}