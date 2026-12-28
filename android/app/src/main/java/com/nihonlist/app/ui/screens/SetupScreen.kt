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
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.AutoStories
import androidx.compose.material.icons.filled.MenuBook
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.nihonlist.app.AppViewModel
import com.nihonlist.app.data.PlanSourceOption
import com.nihonlist.app.data.PlanSubject
import com.nihonlist.app.data.ReviewPreset
import com.nihonlist.app.data.importer.PlanSources
import com.nihonlist.app.ui.components.ChoiceDialog
import com.nihonlist.app.ui.components.ChoiceOption
import com.nihonlist.app.ui.components.DividerLine
import com.nihonlist.app.ui.components.SectionCard
import com.nihonlist.app.ui.nav.Routes
import com.nihonlist.app.ui.nav.resetTo
import com.nihonlist.app.ui.theme.AppType
import com.nihonlist.app.ui.theme.LocalPalette
import kotlinx.coroutines.launch
import kotlin.math.ceil

/** 首次启动 / 重置后的设置向导（对应 iOS Views/SetupView.swift）。 */
@Composable
fun SetupScreen(vm: AppViewModel, nav: NavController) {
    val palette = LocalPalette.current
    val scope = rememberCoroutineScope()
    val contentVersion by vm.contentVersion.collectAsStateWithLifecycle()
    var sources by remember { mutableStateOf<List<PlanSourceOption>>(emptyList()) }
    LaunchedEffect(contentVersion) { sources = PlanSources.all(vm.content) }

    var wordEnabled by rememberSaveable { mutableStateOf(true) }
    var grammarEnabled by rememberSaveable { mutableStateOf(false) }
    var wordSourceId by rememberSaveable { mutableStateOf<String?>(null) }
    var grammarSourceId by rememberSaveable { mutableStateOf<String?>(null) }
    var wordListCount by rememberSaveable { mutableIntStateOf(15) }
    var grammarListCount by rememberSaveable { mutableIntStateOf(15) }
    var wordSequential by rememberSaveable { mutableStateOf(false) }
    var grammarSequential by rememberSaveable { mutableStateOf(false) }
    var wordPreset by rememberSaveable { mutableStateOf(ReviewPreset.STANDARD.name) }
    var grammarPreset by rememberSaveable { mutableStateOf(ReviewPreset.STANDARD.name) }
    var pickerFor by rememberSaveable { mutableStateOf<String?>(null) }

    val wordSource = sources.firstOrNull { it.id == wordSourceId && it.subject == PlanSubject.WORDS } ?: sources.firstOrNull { it.subject == PlanSubject.WORDS }
    val grammarSource = sources.firstOrNull { it.id == grammarSourceId && it.subject == PlanSubject.GRAMMAR } ?: sources.firstOrNull { it.subject == PlanSubject.GRAMMAR }

    Column(
        Modifier.fillMaxSize().statusBarsPadding().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).navigationBarsPadding(),
    ) {
        Spacer(Modifier.height(24.dp))
        Text("NihonList", style = AppType.largeTitle)
        Text("先选要学的内容和安排，之后随时可以在首页调整。", style = AppType.subheadline, color = palette.secondaryText, modifier = Modifier.padding(top = 4.dp))
        Spacer(Modifier.height(20.dp))

        SectionCard {
            ModuleToggleRow(Icons.Filled.MenuBook, Color(0xFF3B82F6), "记单词", "按词单新学，并按艾宾浩斯间隔复习", wordEnabled) { wordEnabled = it }
            if (wordEnabled || grammarEnabled) DividerLine(Modifier.padding(vertical = 10.dp))
            ModuleToggleRow(Icons.Filled.AutoStories, Color(0xFF22A06B), "记语法", "按语法分组学习与复习", grammarEnabled) { grammarEnabled = it }
        }

        if (wordEnabled && wordSource != null) {
            Spacer(Modifier.height(14.dp))
            PlanConfigCard(
                subject = PlanSubject.WORDS,
                source = wordSource,
                listCount = wordListCount,
                onListCount = { wordListCount = it.coerceIn(1, 60) },
                sequential = wordSequential,
                onSequential = { wordSequential = it },
                preset = ReviewPreset.valueOf(wordPreset),
                onPreset = { wordPreset = it.name },
                onPickSource = { pickerFor = PlanSubject.WORDS.name },
            )
        }
        if (grammarEnabled && grammarSource != null) {
            Spacer(Modifier.height(14.dp))
            PlanConfigCard(
                subject = PlanSubject.GRAMMAR,
                source = grammarSource,
                listCount = grammarListCount,
                onListCount = { grammarListCount = it.coerceIn(1, 40) },
                sequential = grammarSequential,
                onSequential = { grammarSequential = it },
                preset = ReviewPreset.valueOf(grammarPreset),
                onPreset = { grammarPreset = it.name },
                onPickSource = { pickerFor = PlanSubject.GRAMMAR.name },
            )
        }

        Spacer(Modifier.height(22.dp))
        val canStart = (wordEnabled && wordSource != null) || (grammarEnabled && grammarSource != null)
        Box(
            Modifier.fillMaxWidth().height(50.dp).clip(RoundedCornerShape(14.dp))
                .background(if (canStart) palette.accentFill else palette.softFill)
                .clickable(enabled = canStart) {
                    scope.launch {
                        val offsets = ReviewPreset.valueOf(wordPreset).offsets
                        val gOffsets = ReviewPreset.valueOf(grammarPreset).offsets
                        if (wordEnabled && wordSource != null) {
                            vm.store.startPlanFromSource(wordSource, wordListCount, wordSequential, offsets)
                        }
                        if (grammarEnabled && grammarSource != null) {
                            vm.store.startPlanFromSource(grammarSource, grammarListCount, grammarSequential, gOffsets)
                        }
                        if (wordEnabled && wordSource != null) vm.store.updateSettings { it.copy(studyMode = com.nihonlist.app.data.StudyMode.WORDS) }
                        else vm.store.updateSettings { it.copy(studyMode = com.nihonlist.app.data.StudyMode.GRAMMAR) }
                        nav.resetTo(if (wordEnabled && wordSource != null) Routes.WORDS else Routes.GRAMMAR)
                    }
                },
            contentAlignment = Alignment.Center,
        ) {
            Text("开始学习", color = Color.White, style = AppType.calloutBold)
        }
        TextButton(
            onClick = { scope.launch { vm.store.skipSetup(); nav.resetTo(Routes.HOME) } },
            modifier = Modifier.fillMaxWidth().padding(top = 4.dp),
        ) { Text("暂不设置，先随便看看", color = palette.secondaryText, style = AppType.subheadline) }
        Spacer(Modifier.height(16.dp))
    }

    val pickerSubject = pickerFor?.let { runCatching { PlanSubject.valueOf(it) }.getOrNull() }
    if (pickerSubject != null) {
        SourcePickerDialog(
            subject = pickerSubject,
            sources = sources.filter { it.subject == pickerSubject },
            selectedId = (if (pickerSubject == PlanSubject.WORDS) wordSource?.id else grammarSource?.id),
            onDismiss = { pickerFor = null },
            onSelect = { s ->
                if (pickerSubject == PlanSubject.WORDS) wordSourceId = s.id else grammarSourceId = s.id
                pickerFor = null
            },
        )
    }
}

@Composable
private fun ModuleToggleRow(icon: androidx.compose.ui.graphics.vector.ImageVector, color: Color, title: String, subtitle: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    val palette = LocalPalette.current
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(8.dp)).clickable { onChange(!checked) }.padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(34.dp).clip(RoundedCornerShape(8.dp)).background(color), contentAlignment = Alignment.Center) {
            Icon(icon, contentDescription = null, tint = Color.White, modifier = Modifier.size(20.dp))
        }
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(title, style = AppType.body.copy(fontWeight = FontWeight.SemiBold))
            Text(subtitle, style = AppType.footnote, color = palette.secondaryText)
        }
        androidx.compose.material3.Checkbox(
            checked = checked,
            onCheckedChange = { onChange(it) },
            colors = androidx.compose.material3.CheckboxDefaults.colors(checkedColor = palette.accent),
        )
    }
}

/** 计划配置卡片（对应 iOS PlanConfigSections）：来源、词单数量、排序、复习间隔。 */
@Composable
fun PlanConfigCard(
    subject: PlanSubject,
    source: PlanSourceOption,
    listCount: Int,
    onListCount: (Int) -> Unit,
    sequential: Boolean,
    onSequential: (Boolean) -> Unit,
    preset: ReviewPreset,
    onPreset: (ReviewPreset) -> Unit,
    onPickSource: () -> Unit,
    extraBottom: (@Composable () -> Unit)? = null,
) {
    val palette = LocalPalette.current
    var showPreset by rememberSaveable { mutableStateOf(false) }
    val effectiveLists = listCount.coerceAtMost(maxOf(1, source.total))
    val per = if (effectiveLists > 0) ceil(source.total.toDouble() / effectiveLists.toDouble()).toInt() else 0

    SectionCard {
        // 来源
        Row(Modifier.fillMaxWidth().clickable(onClick = onPickSource).padding(vertical = 2.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(source.title, style = AppType.body.copy(fontWeight = FontWeight.Medium), maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(source.note, style = AppType.footnote, color = palette.secondaryText)
            }
            Spacer(Modifier.width(8.dp))
            Text(source.countText, style = AppType.subheadline, color = palette.secondaryText)
            Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = null, tint = palette.tertiaryText, modifier = Modifier.padding(start = 2.dp).size(18.dp))
        }
        DividerLine(Modifier.padding(vertical = 10.dp))

        // 词单数量
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(subject.countLabel, style = AppType.body, modifier = Modifier.weight(1f))
            StepperButton(Icons.Filled.Remove, enabled = listCount > 1) { onListCount(listCount - 1) }
            Text("$listCount", style = AppType.headline, textAlign = TextAlign.Center, modifier = Modifier.width(44.dp))
            StepperButton(Icons.Filled.Add, enabled = listCount < 60) { onListCount(listCount + 1) }
        }
        Text(
            if (subject == PlanSubject.WORDS) "约每词单 $per 词 · 共 $effectiveLists 个词单"
            else "约每组 $per 条 · 共 $effectiveLists 组",
            style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 2.dp),
        )
        DividerLine(Modifier.padding(vertical = 10.dp))

        // 排序版本
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("排序版本", style = AppType.body, modifier = Modifier.weight(1f))
            SegmentedSwitch(
                options = listOf("乱序版" to false, "正序版" to true),
                selected = sequential,
                onSelect = onSequential,
            )
        }
        DividerLine(Modifier.padding(vertical = 10.dp))

        // 复习间隔
        Row(Modifier.fillMaxWidth().clickable { showPreset = true }.padding(vertical = 2.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("复习间隔", style = AppType.body, modifier = Modifier.weight(1f))
            Text(preset.title, style = AppType.subheadline, color = palette.secondaryText, maxLines = 1)
            Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = null, tint = palette.tertiaryText, modifier = Modifier.padding(start = 2.dp).size(18.dp))
        }
        extraBottom?.invoke()
    }

    if (showPreset) {
        ChoiceDialog(
            title = "复习间隔",
            options = ReviewPreset.entries.map { ChoiceOption(it.name, it.title, "记忆后第 ${it.offsets.sorted().joinToString("/")} 天复习", it == preset) },
            onDismiss = { showPreset = false },
            onSelect = { value -> onPreset(ReviewPreset.valueOf(value)); showPreset = false },
            footer = "复习间隔表示：某天记忆的词单，会在之后的第 N 天再次出现复习。",
        )
    }
}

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

/** iOS 风格分段控件（乱序版 / 正序版）。 */
@Composable
fun <T> SegmentedSwitch(options: List<Pair<String, T>>, selected: T, onSelect: (T) -> Unit, modifier: Modifier = Modifier) {
    val palette = LocalPalette.current
    Row(modifier.clip(RoundedCornerShape(8.dp)).background(palette.softFill).padding(2.dp)) {
        options.forEach { (title, value) ->
            val isSelected = value == selected
            Box(
                Modifier.clip(RoundedCornerShape(6.dp))
                    .background(if (isSelected) palette.card else Color.Transparent)
                    .clickable { onSelect(value) }
                    .padding(horizontal = 12.dp, vertical = 5.dp),
            ) {
                Text(title, style = if (isSelected) AppType.subheadlineBold else AppType.subheadline, color = if (isSelected) palette.accent else palette.secondaryText)
            }
        }
    }
}

/** 统一来源选择器（词书与合集 / JLPT 分级，分「标准库 / 扩展库」）。 */
@Composable
fun SourcePickerDialog(
    subject: PlanSubject,
    sources: List<PlanSourceOption>,
    selectedId: String?,
    onDismiss: () -> Unit,
    onSelect: (PlanSourceOption) -> Unit,
    allowExtended: Boolean = true,
) {
    val palette = LocalPalette.current
    Dialog(onDismissRequest = onDismiss) {
        Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(palette.card).padding(vertical = 14.dp)) {
            Text(subject.collectionSectionTitle, style = AppType.headline, modifier = Modifier.padding(horizontal = 18.dp))
            Text("按 JLPT 分级或词书合集选择学习范围", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(horizontal = 18.dp, vertical = 2.dp))
            LazyColumn(Modifier.fillMaxWidth().height(420.dp).padding(top = 6.dp)) {
                val shown = if (allowExtended) sources else sources.filter { !it.extended }
                listOf("标准库", "扩展库").forEach { groupTitle ->
                    val group = shown.filter { it.extended == (groupTitle == "扩展库") }
                    if (group.isNotEmpty()) {
                        item(key = "h-$groupTitle") {
                            Text(groupTitle, style = AppType.small, color = palette.secondaryText, modifier = Modifier.padding(horizontal = 18.dp, vertical = 6.dp))
                        }
                        items(group, key = { it.id }) { option ->
                            val isSelected = option.id == selectedId
                            Row(
                                Modifier.fillMaxWidth().clickable { onSelect(option) }.padding(horizontal = 18.dp, vertical = 9.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Column(Modifier.weight(1f)) {
                                    Text(option.title, style = if (isSelected) AppType.body.copy(fontWeight = FontWeight.SemiBold) else AppType.body, color = if (isSelected) palette.accent else Color.Unspecified)
                                    Text(option.note, style = AppType.footnote, color = palette.secondaryText)
                                }
                                Text(option.countText, style = AppType.footnote, color = palette.secondaryText)
                                if (isSelected) {
                                    Icon(Icons.Filled.Add, contentDescription = null, tint = palette.accent, modifier = Modifier.padding(start = 6.dp).size(14.dp))
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
