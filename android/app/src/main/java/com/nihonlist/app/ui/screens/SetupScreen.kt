package com.nihonlist.app.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.gestures.snapping.rememberSnapFlingBehavior
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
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
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.nihonlist.app.AppViewModel
import com.nihonlist.app.data.PlanSourceOption
import com.nihonlist.app.data.PlanSubject
import com.nihonlist.app.data.ReviewPreset
import com.nihonlist.app.data.StudyMode
import com.nihonlist.app.data.importer.PlanSources
import com.nihonlist.app.ui.components.GlassBackdrop
import com.nihonlist.app.ui.components.glassClickable
import com.nihonlist.app.ui.components.HorizontalDividerLine
import com.nihonlist.app.ui.nav.Routes
import com.nihonlist.app.ui.nav.go
import com.nihonlist.app.ui.nav.resetTo
import com.nihonlist.app.ui.theme.AppType
import com.nihonlist.app.ui.theme.LocalPalette
import kotlinx.coroutines.launch
import kotlin.math.ceil

// ---------------------------------------------------------------------------
// iOS Form 风格基础件（对应 SwiftUI Form + insetGrouped）
// ---------------------------------------------------------------------------

/** 分组标题：15sp 次级文字，左侧 20dp。 */
@Composable
fun FormSectionHeader(text: String, modifier: Modifier = Modifier) {
    Text(
        text,
        style = AppType.subheadline,
        color = LocalPalette.current.secondaryText,
        modifier = modifier.fillMaxWidth().padding(start = 20.dp, end = 16.dp, top = 22.dp, bottom = 7.dp),
    )
}

/** 分组卡片：白底、12dp 圆角、左右 16dp 边距。 */
@Composable
fun IosFormCard(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    val palette = LocalPalette.current
    Box(
        modifier.fillMaxWidth().padding(horizontal = 16.dp).clip(RoundedCornerShape(12.dp)).background(palette.card),
    ) { content() }
}

/** iOS 风格开关（开：朱红轨道 + 白滑块）。 */
@Composable
fun IosSwitch(checked: Boolean, enabled: Boolean = true, onCheckedChange: (Boolean) -> Unit) {
    val palette = LocalPalette.current
    Switch(
        checked = checked,
        onCheckedChange = onCheckedChange,
        enabled = enabled,
        colors = SwitchDefaults.colors(
            checkedThumbColor = Color.White,
            checkedTrackColor = palette.accentFill,
            checkedBorderColor = Color.Transparent,
            uncheckedThumbColor = Color.White,
            uncheckedTrackColor = if (palette.isDark) Color(0xFF39393D) else Color(0xFFE9E9EA),
            uncheckedBorderColor = Color.Transparent,
        ),
    )
}

/** iOS 风格分段控件：灰底轨道 + 白色选中胶囊。 */
@Composable
fun <T> SegmentedSwitch(options: List<Pair<String, T>>, selected: T, onSelect: (T) -> Unit, modifier: Modifier = Modifier) {
    val palette = LocalPalette.current
    Row(modifier.clip(RoundedCornerShape(9.dp)).background(palette.softFill).padding(2.dp)) {
        options.forEach { (title, value) ->
            val isSelected = value == selected
            Box(
                Modifier.weight(1f).height(28.dp).clip(RoundedCornerShape(7.dp))
                    .background(if (isSelected) palette.card else Color.Transparent)
                    .clickable { onSelect(value) },
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    title,
                    fontSize = 13.sp,
                    fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Normal,
                    color = if (palette.isDark) Color.White else Color.Black,
                    maxLines = 1,
                )
            }
        }
    }
}

/** 表单行：左侧标题 + 右侧内容，高度 44dp。 */
@Composable
private fun FormRow(
    modifier: Modifier = Modifier,
    content: @Composable () -> Unit,
) {
    Box(modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 11.dp), contentAlignment = Alignment.CenterStart) { content() }
}

/** 滚轮数字选择器（对应 iOS Picker .wheelStyle）：3 行可见，中间为选中项。 */
@Composable
fun WheelNumberPicker(
    range: IntRange,
    selected: Int,
    onSelectedChange: (Int) -> Unit,
    modifier: Modifier = Modifier,
    itemHeight: androidx.compose.ui.unit.Dp = 36.dp,
) {
    val palette = LocalPalette.current
    val values = remember(range) { range.toList() }
    val density = LocalDensity.current
    val itemHeightPx = with(density) { itemHeight.toPx() }
    val state = rememberLazyListState(initialFirstVisibleItemIndex = (selected - range.first).coerceIn(0, values.lastIndex))
    val fling = rememberSnapFlingBehavior(lazyListState = state)
    val centeredIndex by remember {
        derivedStateOf {
            val idx = state.firstVisibleItemIndex + if (state.firstVisibleItemScrollOffset > itemHeightPx / 2f) 1 else 0
            idx.coerceIn(0, values.lastIndex)
        }
    }
    LaunchedEffect(centeredIndex) {
        val value = values[centeredIndex]
        if (value != selected) onSelectedChange(value)
    }
    Box(modifier, contentAlignment = Alignment.Center) {
        // 选中高亮胶囊
        Box(Modifier.fillMaxWidth().height(34.dp).clip(RoundedCornerShape(8.dp)).background(palette.softFill))
        LazyColumn(
            state = state,
            flingBehavior = fling,
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(vertical = itemHeight * 1f),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            items(values) { value ->
                val isSelected = value == values[centeredIndex]
                Box(Modifier.height(itemHeight).fillMaxWidth(), contentAlignment = Alignment.Center) {
                    Text(
                        "$value",
                        fontSize = 20.sp,
                        fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Normal,
                        color = if (isSelected) (if (palette.isDark) Color.White else Color.Black) else palette.secondaryText,
                        textAlign = TextAlign.Center,
                    )
                }
            }
        }
    }
}

/** 加载全部计划来源；内容库尚未就绪时短暂重试，避免首次引导早于词库加载而空白。 */
suspend fun loadPlanSources(vm: AppViewModel): List<PlanSourceOption> {
    repeat(40) {
        val list = runCatching { PlanSources.all(vm.content) }.getOrDefault(emptyList())
        if (list.isNotEmpty()) return list
        kotlinx.coroutines.delay(200)
    }
    return emptyList()
}

// ---------------------------------------------------------------------------
// 首次引导（对应 iOS Views/SetupView.swift）
// ---------------------------------------------------------------------------

/** 首次启动 / 重置后的设置向导：选择学习内容、来源与分组设置，底部「开始学习」一次创建计划。 */
@Composable
fun SetupScreen(vm: AppViewModel, nav: NavController) {
    val palette = LocalPalette.current
    val scope = rememberCoroutineScope()
    val contentVersion by vm.contentVersion.collectAsStateWithLifecycle()
    var sources by remember { mutableStateOf<List<PlanSourceOption>>(emptyList()) }
    LaunchedEffect(contentVersion) { sources = loadPlanSources(vm) }

    var wordEnabled by rememberSaveable { mutableStateOf(true) }
    var grammarEnabled by rememberSaveable { mutableStateOf(false) }
    var wordSourceId by rememberSaveable { mutableStateOf<String?>(null) }
    var grammarSourceId by rememberSaveable { mutableStateOf<String?>(null) }
    var wordListCount by rememberSaveable { mutableIntStateOf(15) }
    var grammarListCount by rememberSaveable { mutableIntStateOf(15) }
    var wordSequential by rememberSaveable { mutableStateOf(false) }
    var grammarSequential by rememberSaveable { mutableStateOf(false) }
    var wordPresetName by rememberSaveable { mutableStateOf(ReviewPreset.STANDARD.name) }
    var grammarPresetName by rememberSaveable { mutableStateOf(ReviewPreset.STANDARD.name) }
    var pickerFor by rememberSaveable { mutableStateOf<String?>(null) }

    val wordSources = remember(sources) { sources.filter { it.subject == PlanSubject.WORDS } }
    val grammarSources = remember(sources) { sources.filter { it.subject == PlanSubject.GRAMMAR } }
    val wordSource = remember(wordSources, wordSourceId) {
        wordSources.firstOrNull { it.id == wordSourceId }
            ?: wordSources.firstOrNull { it.levelRaw == "N5" && !it.extended }
            ?: wordSources.firstOrNull { !it.extended }
            ?: wordSources.firstOrNull()
    }
    val grammarSource = remember(grammarSources, grammarSourceId) {
        grammarSources.firstOrNull { it.id == grammarSourceId }
            ?: grammarSources.firstOrNull { it.levelRaw == "N5" && !it.extended }
            ?: grammarSources.firstOrNull { !it.extended }
            ?: grammarSources.firstOrNull()
    }
    val wordPreset = ReviewPreset.entries.firstOrNull { it.name == wordPresetName } ?: ReviewPreset.STANDARD
    val grammarPreset = ReviewPreset.entries.firstOrNull { it.name == grammarPresetName } ?: ReviewPreset.STANDARD

    val canStartNow = (wordEnabled && (wordSource?.total ?: 0) > 0) || (grammarEnabled && (grammarSource?.total ?: 0) > 0)

    Column(Modifier.fillMaxSize().background(palette.background).statusBarsPadding()) {
        // 顶栏：右上角玻璃「跳过」
        Box(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp), contentAlignment = Alignment.CenterEnd) {
            Box(
                Modifier.height(38.dp).widthIn(min = 72.dp).clip(RoundedCornerShape(19.dp)).glassClickable {
                    scope.launch {
                        vm.store.skipSetup()
                        nav.resetTo(Routes.HOME)
                    }
                },
                contentAlignment = Alignment.Center,
            ) {
                GlassBackdrop(Modifier.matchParentSize(), cornerRadius = 19.dp)
                Text("跳过", style = AppType.calloutBold, color = if (palette.isDark) Color.White else Color.Black, modifier = Modifier.padding(horizontal = 14.dp))
            }
        }
        Text("NihonList", style = AppType.largeTitle, modifier = Modifier.padding(horizontal = 16.dp).padding(top = 2.dp, bottom = 6.dp))

        LazyColumn(Modifier.weight(1f).fillMaxWidth(), contentPadding = PaddingValues(bottom = 24.dp)) {
            // 引导说明
            item {
                IosFormCard(Modifier.padding(top = 4.dp)) {
                    Text(
                        "基于艾宾浩斯遗忘曲线：把单词和语法拆成小组，在记忆后的第 1、2、4、7、15 天安排复习，赶在遗忘前及时巩固。",
                        style = AppType.subheadline, color = palette.secondaryText,
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 13.dp),
                    )
                }
            }

            // 学习内容
            item { FormSectionHeader("学习内容") }
            item {
                IosFormCard {
                    Column {
                        Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text("记单词", style = AppType.body, modifier = Modifier.weight(1f))
                            IosSwitch(wordEnabled) { wordEnabled = it }
                        }
                        HorizontalDividerLine(Modifier.padding(start = 16.dp))
                        Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text("记语法", style = AppType.body, modifier = Modifier.weight(1f))
                            IosSwitch(grammarEnabled) { grammarEnabled = it }
                        }
                    }
                }
            }

            if (wordEnabled && wordSource != null) {
                item { FormSectionHeader("单词内容") }
                item { IosFormCard { SourceRow(wordSource) { pickerFor = PlanSubject.WORDS.name } } }
                item {
                    PlanConfigSections(
                        subject = PlanSubject.WORDS,
                        total = wordSource.total,
                        listCount = wordListCount,
                        onListCount = { wordListCount = it },
                        sequential = wordSequential,
                        onSequential = { wordSequential = it },
                        preset = wordPreset,
                        onPreset = { wordPresetName = it.name },
                        reviewHeader = if (grammarEnabled) "单词复习间隔" else "复习间隔",
                    )
                }
            }

            if (grammarEnabled && grammarSource != null) {
                item { FormSectionHeader("语法内容") }
                item { IosFormCard { SourceRow(grammarSource) { pickerFor = PlanSubject.GRAMMAR.name } } }
                item {
                    PlanConfigSections(
                        subject = PlanSubject.GRAMMAR,
                        total = grammarSource.total,
                        listCount = grammarListCount,
                        onListCount = { grammarListCount = it },
                        sequential = grammarSequential,
                        onSequential = { grammarSequential = it },
                        preset = grammarPreset,
                        onPreset = { grammarPresetName = it.name },
                        reviewHeader = if (wordEnabled) "语法复习间隔" else "复习间隔",
                    )
                }
            }
        }

        // 底部固定「开始学习」栏
        Column(Modifier.fillMaxWidth().background(palette.background)) {
            HorizontalDividerLine()
            Box(
                Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp).height(50.dp).clip(RoundedCornerShape(14.dp))
                    .background(if (canStartNow) palette.accentFill else Color(0xFF8E8E93).copy(alpha = 0.45f))
                    .clickable(enabled = canStartNow) {
                        scope.launch {
                            val ws = wordSource
                            val gs = grammarSource
                            var started = false
                            if (wordEnabled && ws != null) {
                                started = vm.store.startPlanFromSource(ws, wordListCount, wordSequential, wordPreset.offsets) || started
                            }
                            if (grammarEnabled && gs != null) {
                                started = vm.store.startPlanFromSource(gs, grammarListCount, grammarSequential, grammarPreset.offsets) || started
                            }
                            if (started) {
                                vm.store.skipSetup()
                                vm.store.updateSettings { it.copy(studyMode = if (wordEnabled) StudyMode.WORDS else StudyMode.GRAMMAR) }
                                nav.resetTo(if (wordEnabled) Routes.WORDS else Routes.GRAMMAR)
                            }
                        }
                    },
                contentAlignment = Alignment.Center,
            ) {
                Text("开始学习", color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
            }
        }
        Spacer(Modifier.navigationBarsPadding())
    }

    val pickerSubject = pickerFor?.let { runCatching { PlanSubject.valueOf(it) }.getOrNull() }
    if (pickerSubject != null) {
        PlanSourcePickerSheet(
            subject = pickerSubject,
            sources = if (pickerSubject == PlanSubject.WORDS) wordSources else grammarSources,
            initialExtended = (if (pickerSubject == PlanSubject.WORDS) wordSource?.extended else grammarSource?.extended) ?: false,
            onDismiss = { pickerFor = null },
            onSelect = { option ->
                if (pickerSubject == PlanSubject.WORDS) wordSourceId = option.id else grammarSourceId = option.id
                pickerFor = null
            },
        )
    }
}

/** 计划来源行：标题 + 说明 + 「更改 >」（对应 iOS SetupView.sourceRow）。 */
@Composable
fun SourceRow(source: PlanSourceOption, onPick: (() -> Unit)? = null) {
    val palette = LocalPalette.current
    Row(
        Modifier.fillMaxWidth().then(if (onPick != null) Modifier.clickable(onClick = onPick) else Modifier).padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Text(source.title, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = if (palette.isDark) Color.White else Color.Black, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text("${source.note} · ${source.countText}", style = AppType.subheadline, color = palette.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 3.dp))
        }
        if (onPick != null) {
            Spacer(Modifier.width(8.dp))
            Text("更改", style = AppType.subheadline, color = palette.accent)
            Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = null, tint = palette.secondaryText.copy(alpha = 0.5f), modifier = Modifier.padding(start = 2.dp).size(18.dp))
        }
    }
}

/**
 * 计划配置分组（对应 iOS PlanSetupViews.swift 的 PlanConfigSections）：
 * 数量滚轮 + 划分摘要 + 排序版本，以及复习间隔菜单。
 */
@Composable
fun PlanConfigSections(
    subject: PlanSubject,
    total: Int,
    listCount: Int,
    onListCount: (Int) -> Unit,
    sequential: Boolean,
    onSequential: (Boolean) -> Unit,
    preset: ReviewPreset,
    onPreset: (ReviewPreset) -> Unit,
    reviewHeader: String = "复习间隔",
) {
    val palette = LocalPalette.current
    val perList = maxOf(1, ceil(total.toDouble() / maxOf(1, listCount)).toInt())
    val actualLists = if (total == 0) 0 else ceil(total.toDouble() / perList).toInt()
    val offsets = preset.offsets
    val totalDays = actualLists + (offsets.maxOrNull() ?: 15)

    FormSectionHeader(subject.groupHeader)
    IosFormCard {
        Column(Modifier.padding(16.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                WheelNumberPicker(
                    range = 10..40,
                    selected = listCount,
                    onSelectedChange = onListCount,
                    modifier = Modifier.width(92.dp).height(110.dp),
                )
                Spacer(Modifier.width(16.dp))
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    SummaryLine(subject.totalTitle, "$total ${subject.unit}")
                    SummaryLine(subject.perListTitle, "约 $perList ${subject.unit}")
                    SummaryLine("实际分为", "$actualLists ${subject.groupUnit}")
                    SummaryLine(subject.timesTitle, "${1 + offsets.size} 次")
                    SummaryLine("计划天数", "$totalDays 天")
                }
            }
            HorizontalDividerLine(Modifier.padding(vertical = 12.dp))
            SegmentedSwitch(
                options = listOf("乱序版" to false, "正序版" to true),
                selected = sequential,
                onSelect = onSequential,
                modifier = Modifier.fillMaxWidth(),
            )
        }
    }

    FormSectionHeader(reviewHeader)
    IosFormCard {
        var expanded by remember { mutableStateOf(false) }
        Box {
            Row(
                Modifier.fillMaxWidth().clickable { expanded = true }.padding(horizontal = 16.dp, vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text("复习间隔", style = AppType.body, modifier = Modifier.weight(1f))
                Text(preset.title, style = AppType.body, color = palette.accent, maxLines = 1)
                Column(Modifier.padding(start = 2.dp)) {
                    Icon(Icons.Filled.KeyboardArrowUp, contentDescription = null, tint = palette.accent, modifier = Modifier.size(11.dp))
                    Icon(Icons.Filled.KeyboardArrowDown, contentDescription = null, tint = palette.accent, modifier = Modifier.size(11.dp).padding(top = 0.dp))
                }
            }
            DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
                ReviewPreset.entries.forEach { p ->
                    DropdownMenuItem(
                        text = { Text(p.title, style = AppType.body, color = if (p == preset) palette.accent else Color.Unspecified) },
                        trailingIcon = { if (p == preset) Icon(Icons.Filled.Check, contentDescription = null, tint = palette.accent, modifier = Modifier.size(18.dp)) },
                        onClick = { onPreset(p); expanded = false },
                    )
                }
            }
        }
    }
}

@Composable
private fun SummaryLine(title: String, value: String) {
    val palette = LocalPalette.current
    Row {
        Text(title, style = AppType.subheadline, color = palette.secondaryText)
        Spacer(Modifier.width(6.dp))
        Text(value, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = if (palette.isDark) Color.White else Color.Black)
    }
}

// ---------------------------------------------------------------------------
// 新建计划：来源选择页（对应 iOS PlanSourcePickerView / NewPlanFlowView）
// ---------------------------------------------------------------------------

/** 新建计划第一步：选择内容库（标准 / 扩展）与 JLPT 级别 / 词书合集。 */
@Composable
fun NewPlanPickerScreen(
    vm: AppViewModel,
    nav: NavController,
    subject: PlanSubject,
    showsCancel: Boolean = false,
    onPicked: (PlanSourceOption) -> Unit,
) {
    val palette = LocalPalette.current
    val contentVersion by vm.contentVersion.collectAsStateWithLifecycle()
    var sources by remember { mutableStateOf<List<PlanSourceOption>>(emptyList()) }
    LaunchedEffect(contentVersion) { sources = loadPlanSources(vm) }
    val subjectSources = remember(sources, subject) { sources.filter { it.subject == subject } }
    var extended by rememberSaveable { mutableStateOf(false) }
    var query by rememberSaveable { mutableStateOf("") }

    PlanSourcePickerContent(
        subject = subject,
        allSources = subjectSources,
        extended = extended,
        onExtendedChange = { extended = it },
        query = query,
        onQueryChange = { query = it },
        onSelect = onPicked,
        modifier = Modifier.fillMaxSize().statusBarsPadding(),
    )
    if (showsCancel) {
        // 取消按钮由调用方在顶栏提供
    }
}

/** 来源选择内容（新建计划页与设置内弹层共用）。 */
@Composable
private fun PlanSourcePickerContent(
    subject: PlanSubject,
    allSources: List<PlanSourceOption>,
    extended: Boolean,
    onExtendedChange: (Boolean) -> Unit,
    query: String,
    onQueryChange: (String) -> Unit,
    onSelect: (PlanSourceOption) -> Unit,
    modifier: Modifier = Modifier,
    showTitle: Boolean = true,
) {
    val palette = LocalPalette.current
    val tokens = remember(query) { query.lowercase().split(' ', '　', '\n').filter { it.isNotBlank() } }
    val librarySources = remember(allSources, extended) { allSources.filter { it.extended == extended } }
    val levelSources = remember(librarySources, tokens) {
        librarySources.filter { it.levelRaw != null && tokens.all { t -> "${it.title} ${it.note}".lowercase().contains(t) } }
    }
    val collectionSources = remember(librarySources, tokens) {
        librarySources.filter { it.collectionId != null && tokens.all { t -> "${it.title} ${it.note}".lowercase().contains(t) } }
    }

    Column(modifier.background(palette.background)) {
        if (showTitle) {
            Text(subject.newPlanTitle, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = if (palette.isDark) Color.White else Color.Black, modifier = Modifier.fillMaxWidth().padding(top = 14.dp, bottom = 10.dp), textAlign = TextAlign.Center)
        }
        // 搜索框
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 16.dp).height(38.dp).clip(RoundedCornerShape(12.dp)).background(palette.card)
                .border(0.5.dp, palette.separator.copy(alpha = 0.25f), RoundedCornerShape(12.dp)).padding(horizontal = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(Icons.Filled.Search, contentDescription = null, tint = palette.secondaryText, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(6.dp))
            Box(Modifier.weight(1f)) {
                if (query.isEmpty()) {
                    Text(
                        if (subject == PlanSubject.WORDS) "搜索级别、词书或合集" else "搜索级别或语法合集",
                        fontSize = 17.sp, color = palette.secondaryText, maxLines = 1,
                    )
                }
                BasicTextField(
                    value = query,
                    onValueChange = onQueryChange,
                    singleLine = true,
                    textStyle = AppType.body.copy(color = if (palette.isDark) Color.White else Color.Black),
                    cursorBrush = SolidColor(palette.accent),
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        }

        LazyColumn(Modifier.weight(1f).fillMaxWidth(), contentPadding = PaddingValues(bottom = 100.dp)) {
            item { FormSectionHeader("内容库") }
            item {
                IosFormCard {
                    Box(Modifier.padding(10.dp)) {
                        SegmentedSwitch(listOf("标准" to false, "扩展" to true), extended, onExtendedChange, Modifier.fillMaxWidth())
                    }
                }
            }
            item {
                Text(
                    if (extended) "扩展库收录更全：JLPT 分级、绿宝书 / 白宝书等扩展词书与全部合集。"
                    else "标准库为精校版：JLPT N5–N1 分级与开源精选合集。",
                    style = AppType.footnote, color = palette.secondaryText,
                    modifier = Modifier.padding(horizontal = 20.dp, vertical = 7.dp),
                )
            }
            if (levelSources.isEmpty() && collectionSources.isEmpty()) {
                item {
                    IosFormCard(Modifier.padding(top = 12.dp)) {
                        Column(Modifier.fillMaxWidth().padding(vertical = 24.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                            Icon(Icons.Filled.Search, contentDescription = null, tint = palette.secondaryText, modifier = Modifier.size(28.dp))
                            Spacer(Modifier.height(10.dp))
                            Text("没有找到匹配的内容", style = AppType.subheadline, color = palette.secondaryText)
                        }
                    }
                }
            } else {
                if (levelSources.isNotEmpty()) {
                    item { FormSectionHeader("JLPT 级别") }
                    item { IosFormCard { SourceOptionRows(levelSources, onSelect) } }
                }
                if (collectionSources.isNotEmpty()) {
                    item { FormSectionHeader("${subject.collectionSectionTitle} · ${collectionSources.size}") }
                    item { IosFormCard { SourceOptionRows(collectionSources, onSelect) } }
                }
            }
        }
    }
}

@Composable
private fun SourceOptionRows(options: List<PlanSourceOption>, onSelect: (PlanSourceOption) -> Unit) {
    val palette = LocalPalette.current
    Column {
        options.forEachIndexed { index, option ->
            Row(
                Modifier.fillMaxWidth().clickable(enabled = option.total > 0) { onSelect(option) }.padding(horizontal = 16.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(Modifier.weight(1f)) {
                    Text(option.title, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = if (palette.isDark) Color.White else Color.Black, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text("${option.note} · ${option.countText}", style = AppType.subheadline, color = palette.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 3.dp))
                }
                Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = null, tint = palette.secondaryText.copy(alpha = 0.5f), modifier = Modifier.size(18.dp))
            }
            if (index < options.lastIndex) HorizontalDividerLine(Modifier.padding(start = 16.dp))
        }
    }
}

/** 来源选择全屏弹层（对应 iOS PlanSourcePickerSheet）：标题「选择单词内容 / 选择语法内容」+ 取消。 */
@Composable
fun PlanSourcePickerSheet(
    subject: PlanSubject,
    sources: List<PlanSourceOption>,
    initialExtended: Boolean,
    onDismiss: () -> Unit,
    onSelect: (PlanSourceOption) -> Unit,
) {
    val palette = LocalPalette.current
    var extended by rememberSaveable { mutableStateOf(initialExtended) }
    var query by rememberSaveable { mutableStateOf("") }
    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false),
    ) {
        Column(Modifier.fillMaxSize().background(palette.background)) {
            Box(Modifier.fillMaxWidth().statusBarsPadding().height(48.dp)) {
                Text("取消", style = AppType.body, color = palette.accent, modifier = Modifier.align(Alignment.CenterStart).clickable(onClick = onDismiss).padding(horizontal = 16.dp, vertical = 8.dp))
                Text("选择${subject.title}内容", fontSize = 17.sp, fontWeight = FontWeight.SemiBold, color = if (palette.isDark) Color.White else Color.Black, modifier = Modifier.align(Alignment.Center))
            }
            PlanSourcePickerContent(
                subject = subject,
                allSources = sources,
                extended = extended,
                onExtendedChange = { extended = it },
                query = query,
                onQueryChange = { query = it },
                onSelect = onSelect,
                modifier = Modifier.fillMaxWidth().weight(1f),
                showTitle = false,
            )
        }
    }
}

// ---------------------------------------------------------------------------
// 兼容保留：数字步进器（听写设置等页面使用）
// ---------------------------------------------------------------------------

@Composable
fun StepperButton(icon: androidx.compose.ui.graphics.vector.ImageVector, enabled: Boolean, onClick: () -> Unit) {
    val palette = LocalPalette.current
    Box(
        Modifier.size(32.dp).clip(RoundedCornerShape(8.dp)).background(palette.softFill)
            .clickable(enabled = enabled, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, contentDescription = null, tint = palette.accent.copy(alpha = if (enabled) 1f else 0.35f), modifier = Modifier.size(18.dp))
    }
}

/** iOS Form 菜单选择行：左侧标签 + 右侧强调色当前值 + 上下箭头，点击弹出菜单。 */
@Composable
fun <T> MenuPickerRow(label: String, value: T, options: List<T>, titleOf: (T) -> String, onSelect: (T) -> Unit, modifier: Modifier = Modifier) {
    val palette = LocalPalette.current
    var expanded by remember { mutableStateOf(false) }
    Box(modifier) {
        Row(
            Modifier.fillMaxWidth().clickable { expanded = true }.padding(horizontal = 16.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(label, style = AppType.body, modifier = Modifier.weight(1f))
            Text(titleOf(value), style = AppType.body, color = palette.accent, maxLines = 1)
            Column(Modifier.padding(start = 2.dp)) {
                Icon(Icons.Filled.KeyboardArrowUp, contentDescription = null, tint = palette.accent, modifier = Modifier.size(11.dp))
                Icon(Icons.Filled.KeyboardArrowDown, contentDescription = null, tint = palette.accent, modifier = Modifier.size(11.dp))
            }
        }
        DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
            options.forEach { opt ->
                DropdownMenuItem(
                    text = { Text(titleOf(opt), style = AppType.body, color = if (opt == value) palette.accent else Color.Unspecified) },
                    trailingIcon = { if (opt == value) Icon(Icons.Filled.Check, contentDescription = null, tint = palette.accent, modifier = Modifier.size(18.dp)) },
                    onClick = { onSelect(opt); expanded = false },
                )
            }
        }
    }
}
