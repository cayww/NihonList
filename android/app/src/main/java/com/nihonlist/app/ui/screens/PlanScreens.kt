package com.nihonlist.app.ui.screens

import androidx.compose.foundation.background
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.nihonlist.app.AppViewModel
import com.nihonlist.app.data.GrammarPlanProgress
import com.nihonlist.app.data.PlanProgress
import com.nihonlist.app.data.PlanSourceOption
import com.nihonlist.app.data.PlanSubject
import com.nihonlist.app.data.ReviewPreset
import com.nihonlist.app.data.importer.PlanSources
import com.nihonlist.app.domain.PlanScheduler
import com.nihonlist.app.ui.components.BadgeTag
import com.nihonlist.app.ui.components.EmptyHint
import com.nihonlist.app.ui.components.GrowingProgressBar
import com.nihonlist.app.ui.components.SectionCard
import com.nihonlist.app.ui.components.SelectChip
import com.nihonlist.app.ui.components.SubPageBar
import com.nihonlist.app.ui.components.ToggleRow
import com.nihonlist.app.ui.nav.Routes
import com.nihonlist.app.ui.nav.back
import com.nihonlist.app.ui.nav.go
import com.nihonlist.app.ui.nav.resetTo
import com.nihonlist.app.ui.theme.AppType
import com.nihonlist.app.ui.theme.LocalPalette
import kotlinx.coroutines.launch

/** 学习计划中心（对应 iOS Views/PlanCenterView.swift）：全部单词 / 语法计划，可切换、重开、删除。 */
@Composable
fun PlanCenterScreen(vm: AppViewModel, nav: NavController) {
    val state by vm.state.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val store = vm.store
    var tab by rememberSaveable { mutableStateOf("words") }
    var pendingDelete by remember { mutableStateOf<String?>(null) }
    val grammarMode = tab == "grammar"

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar("学习计划", onBack = { nav.back() })
        Row(Modifier.padding(horizontal = 16.dp, vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            SelectChip("单词计划", !grammarMode) { tab = "words" }
            SelectChip("语法计划", grammarMode) { tab = "grammar" }
        }
        if (!grammarMode) {
            val plans = state.wordPlans.entries.sortedByDescending { it.value.config.createdAt }
            if (plans.isEmpty()) {
                EmptyHint("还没有单词学习计划。\n点下方「新建单词计划」选择 JLPT 级别或词书开始。")
            } else {
                LazyColumn(Modifier.weight(1f).fillMaxWidth(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 4.dp)) {
                    items(plans, key = { it.key }) { (key, plan) ->
                        val active = store.activePlanKey == key
                        val deferred = store.isPlanDeferred(plan.startDate)
                        val maxDay = PlanScheduler.maxDay(plan)
                        PlanCard(
                            title = store.planTitle(plan.config),
                            summary = store.planSummary(plan),
                            detail = "已学至第 ${plan.currentDay} 天 / 共 $maxDay 天（含复习日）",
                            progress = if (maxDay > 0) (plan.currentDay - 1).toFloat() / maxDay else 0f,
                            active = active, deferred = deferred, startDate = plan.startDate,
                            onActivate = {
                                vm.launch {
                                    val ok = if (active && deferred) store.switchWordPlan(key, deferToTomorrow = false) else if (active) false else store.switchWordPlan(key)
                                    if (ok) { store.showToast("已切换到「${store.planTitle(plan.config)}」"); nav.resetTo(Routes.WORDS) }
                                }
                            },
                            onRestart = {
                                vm.launch {
                                    if (!active) store.switchWordPlan(key)
                                    store.restartCurrentPlan()
                                    store.showToast("已重新开始该计划")
                                    nav.resetTo(Routes.WORDS)
                                }
                            },
                            onDelete = { pendingDelete = "words:$key" },
                        )
                    }
                }
            }
        } else {
            val plans = state.grammarPlans.entries.sortedByDescending { it.value.config.createdAt }
            if (plans.isEmpty()) {
                EmptyHint("还没有语法学习计划。\n点下方「新建语法计划」选择 JLPT 级别或语法合集开始。")
            } else {
                LazyColumn(Modifier.weight(1f).fillMaxWidth(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 4.dp)) {
                    items(plans, key = { it.key }) { (key, plan) ->
                        val active = store.grammarActiveKey == key
                        val deferred = store.isPlanDeferred(plan.startDate)
                        val maxDay = PlanScheduler.grammarMaxDay(plan)
                        PlanCard(
                            title = store.grammarPlanTitle(plan.config),
                            summary = store.grammarPlanSummary(plan),
                            detail = "已学至第 ${plan.currentDay} 天 / 共 $maxDay 天（含复习日）",
                            progress = if (maxDay > 0) (plan.currentDay - 1).toFloat() / maxDay else 0f,
                            active = active, deferred = deferred, startDate = plan.startDate,
                            onActivate = {
                                vm.launch {
                                    val wasActive = active && !deferred
                                    store.switchGrammarPlan(key, deferToTomorrow = false)
                                    if (!wasActive) { store.showToast("已切换到「${store.grammarPlanTitle(plan.config)}」"); nav.resetTo(Routes.GRAMMAR) }
                                }
                            },
                            onRestart = {
                                vm.launch {
                                    if (!active) store.switchGrammarPlan(key)
                                    store.restartGrammarPlan()
                                    store.showToast("已重新开始该计划")
                                    nav.resetTo(Routes.GRAMMAR)
                                }
                            },
                            onDelete = { pendingDelete = "grammar:$key" },
                        )
                    }
                }
            }
        }
        Row(Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = 16.dp, vertical = 10.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Box(Modifier.weight(1f).height(46.dp).clip(RoundedCornerShape(12.dp)).background(palette.accentFill).clickable { nav.go(Routes.newPlan(PlanSubject.WORDS.name)) }, contentAlignment = Alignment.Center) {
                Text("新建单词计划", color = Color.White, style = AppType.calloutBold)
            }
            Box(Modifier.weight(1f).height(46.dp).clip(RoundedCornerShape(12.dp)).background(palette.softFill).clickable { nav.go(Routes.newPlan(PlanSubject.GRAMMAR.name)) }, contentAlignment = Alignment.Center) {
                Text("新建语法计划", color = palette.accent, style = AppType.calloutBold)
            }
        }
    }

    pendingDelete?.let { token ->
        val subject = if (token.startsWith("grammar:")) "语法" else "单词"
        AlertDialog(
            onDismissRequest = { pendingDelete = null }, containerColor = palette.card,
            title = { Text("删除$subject 计划", style = AppType.headline) },
            text = { Text("将删除该计划及其打卡进度，不影响词状态、笔记与错题本。此操作不可撤销。", style = AppType.subheadline) },
            confirmButton = {
                TextButton(onClick = {
                    val key = token.substringAfter(":")
                    vm.launch { if (token.startsWith("grammar:")) store.deleteGrammarPlan(key) else store.deleteWordPlan(key); store.showToast("已删除计划") }
                    pendingDelete = null
                }) { Text("删除", color = palette.wrong) }
            },
            dismissButton = { TextButton(onClick = { pendingDelete = null }) { Text("取消", color = palette.secondaryText) } },
        )
    }
}

@Composable
private fun PlanCard(
    title: String, summary: String, detail: String, progress: Float,
    active: Boolean, deferred: Boolean, startDate: String?,
    onActivate: () -> Unit, onRestart: () -> Unit, onDelete: () -> Unit,
) {
    val palette = LocalPalette.current
    SectionCard(Modifier.padding(vertical = 5.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(title, style = AppType.headline, modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (active) BadgeTag("当前", palette.accent)
            if (deferred) BadgeTag("已延后", palette.doneGreen)
        }
        Text(summary, style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 4.dp))
        Text(detail, style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 2.dp))
        GrowingProgressBar(progress = progress, modifier = Modifier.fillMaxWidth().padding(top = 8.dp))
        if (deferred && startDate != null) {
            Text("已延后到 $startDate 开始", style = AppType.footnote, color = palette.doneGreen, modifier = Modifier.padding(top = 6.dp))
        }
        Row(Modifier.padding(top = 10.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            if (!active || deferred) SelectChip(if (deferred) "立即开始" else "设为当前", true) { onActivate() }
            SelectChip("重新开始", false) { onRestart() }
            Spacer(Modifier.weight(1f))
            Icon(Icons.Filled.Delete, contentDescription = "删除", tint = palette.secondaryText, modifier = Modifier.size(20.dp).clip(RoundedCornerShape(6.dp)).clickable { onDelete() }.padding(2.dp))
        }
    }
}

/** 新建计划（对应 iOS Views/PlanSetupViews.swift 的单科目计划配置页）。 */
@Composable
fun NewPlanScreen(vm: AppViewModel, nav: NavController, subjectRaw: String?, sourceId: String? = null) {
    val contentVersion by vm.contentVersion.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val store = vm.store
    var sources by remember { mutableStateOf<List<PlanSourceOption>>(emptyList()) }
    androidx.compose.runtime.LaunchedEffect(contentVersion) {
        sources = loadPlanSources(vm)
    }
    val initial = remember(sources, sourceId) { sources.firstOrNull { it.id == sourceId } }
    val subject = initial?.subject ?: runCatching { PlanSubject.valueOf(subjectRaw ?: "WORDS") }.getOrDefault(PlanSubject.WORDS)
    val subjectSources = remember(sources, subject) { sources.filter { it.subject == subject } }
    var chosenId by rememberSaveable { mutableStateOf<String?>(sourceId) }
    var listCount by rememberSaveable { mutableIntStateOf(15) }
    var sequential by rememberSaveable { mutableStateOf(false) }
    var presetName by rememberSaveable { mutableStateOf(ReviewPreset.STANDARD.name) }
    var showPicker by rememberSaveable { mutableStateOf(false) }
    var showCheckedInDialog by rememberSaveable { mutableStateOf(false) }
    val preset = ReviewPreset.entries.firstOrNull { it.name == presetName } ?: ReviewPreset.STANDARD
    val source: PlanSourceOption? = remember(subjectSources, chosenId, initial) {
        subjectSources.firstOrNull { it.id == chosenId } ?: initial ?: subjectSources.firstOrNull { !it.extended } ?: subjectSources.firstOrNull()
    }
    val checkedToday = store.hasCheckedInToday(subject)
    val summary = remember(source) {
        when {
            source == null -> ""
            source.levelRaw != null -> com.nihonlist.app.data.JLPTLevel.fromRaw(source.levelRaw)?.subtitle ?: if (subject == PlanSubject.GRAMMAR) "按 JLPT 级别划分的语法条目" else ""
            else -> ""
        }
    }

    Column(Modifier.fillMaxSize().background(palette.background).statusBarsPadding()) {
        Box(Modifier.fillMaxWidth().height(48.dp)) {
            com.nihonlist.app.ui.components.GlassIconButton(
                backdrop = null,
                icon = Icons.AutoMirrored.Filled.ArrowBack,
                contentDescription = "返回",
                onClick = { nav.back() },
                modifier = Modifier.align(Alignment.CenterStart).padding(start = 12.dp),
            )
            Text("计划设置", style = AppType.headline, color = if (palette.isDark) Color.White else Color.Black, modifier = Modifier.align(Alignment.Center))
        }
        if (source == null) {
            Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                if (sources.isEmpty()) CircularProgressIndicator(color = palette.accent, modifier = Modifier.size(28.dp))
                else EmptyHint("没有可用的学习来源")
            }
            return@Column
        }
        LazyColumn(Modifier.weight(1f).fillMaxWidth(), contentPadding = PaddingValues(bottom = 24.dp)) {
            item {
                FormSectionHeader("学习内容")
                IosFormCard {
                    Column(Modifier.padding(horizontal = 16.dp, vertical = 10.dp)) {
                        Text(source.title, style = AppType.titleBold, color = if (palette.isDark) Color.White else Color.Black)
                        Text("${source.note} · ${source.countText}", style = AppType.subheadline, color = palette.secondaryText, modifier = Modifier.padding(top = 5.dp))
                        if (summary.isNotEmpty()) {
                            Text(summary, fontSize = 14.sp, color = palette.secondaryText, maxLines = 2, modifier = Modifier.padding(top = 2.dp))
                        }
                    }
                }
            }
            item {
                PlanConfigSections(
                    subject = subject,
                    total = source.total,
                    listCount = listCount,
                    onListCount = { listCount = it },
                    sequential = sequential,
                    onSequential = { sequential = it },
                    preset = preset,
                    onPreset = { presetName = it.name },
                )
            }
        }
        Column(Modifier.fillMaxWidth().background(palette.background)) {
            com.nihonlist.app.ui.components.HorizontalDividerLine()
            Box(
                Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp).height(50.dp).clip(RoundedCornerShape(14.dp))
                    .background(if (source.total > 0) palette.accentFill else Color(0xFF8E8E93).copy(alpha = 0.45f))
                    .clickable(enabled = source.total > 0) {
                        if (checkedToday) showCheckedInDialog = true else startPlan(vm, store, nav, subject, source, listCount, sequential, preset, deferToTomorrow = false)
                    },
                contentAlignment = Alignment.Center,
            ) { Text("开始学习", color = Color.White, fontSize = 17.sp, fontWeight = androidx.compose.ui.text.font.FontWeight.SemiBold) }
        }
        Spacer(Modifier.navigationBarsPadding())
    }

    if (showPicker) {
        PlanSourcePickerSheet(
            subject = subject,
            sources = subjectSources,
            initialExtended = source?.extended ?: false,
            onDismiss = { showPicker = false },
            onSelect = { opt -> chosenId = opt.id; showPicker = false },
        )
    }
    if (showCheckedInDialog && source != null) {
        AlertDialog(
            onDismissRequest = { showCheckedInDialog = false },
            containerColor = palette.card,
            title = { Text("今天已完成打卡", style = AppType.headline) },
            text = { Text("今天的打卡记录会保留。新计划要从明天开始，还是今天就开始学？", style = AppType.subheadline, color = palette.secondaryText) },
            confirmButton = {
                TextButton(onClick = {
                    showCheckedInDialog = false
                    startPlan(vm, store, nav, subject, source, listCount, sequential, preset, deferToTomorrow = true)
                }) { Text("明天开始（推荐）", color = palette.accent) }
            },
            dismissButton = {
                Row {
                    TextButton(onClick = {
                        showCheckedInDialog = false
                        startPlan(vm, store, nav, subject, source, listCount, sequential, preset, deferToTomorrow = false)
                    }) { Text("今天先学新计划", color = palette.accent) }
                    TextButton(onClick = { showCheckedInDialog = false }) { Text("取消", color = palette.secondaryText) }
                }
            },
        )
    }
}

private fun startPlan(
    vm: AppViewModel, store: com.nihonlist.app.AppStore, nav: NavController, subject: PlanSubject,
    source: PlanSourceOption, listCount: Int, sequential: Boolean, preset: ReviewPreset, deferToTomorrow: Boolean,
) {
    vm.launch {
        val ok = store.startPlanFromSource(source, listCount, sequential, preset.offsets, deferToTomorrow)
        if (ok) {
            store.showToast(if (deferToTomorrow) "计划将从明天开始" else "已开始学习")
            nav.resetTo(if (subject == PlanSubject.WORDS) Routes.WORDS else Routes.GRAMMAR)
        } else {
            store.showToast("无法创建计划，请检查词库是否已加载")
        }
    }
}

@Suppress("unused")
private fun unusedPlanRefs(p: PlanProgress?, g: GrammarPlanProgress?) = p to g
