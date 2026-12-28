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
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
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
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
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
fun NewPlanScreen(vm: AppViewModel, nav: NavController, subjectRaw: String) {
    val subject = runCatching { PlanSubject.valueOf(subjectRaw) }.getOrDefault(PlanSubject.WORDS)
    val state by vm.state.collectAsStateWithLifecycle()
    val contentVersion by vm.contentVersion.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val store = vm.store
    val sources by produceState(initialValue = emptyList<PlanSourceOption>(), contentVersion) {
        value = runCatching { PlanSources.all(vm.content) }.getOrDefault(emptyList())
    }
    val subjectSources = remember(sources, subject) { sources.filter { it.subject == subject } }
    var chosenId by rememberSaveable { mutableStateOf<String?>(null) }
    var listCount by rememberSaveable { mutableStateOf(15) }
    var sequential by rememberSaveable { mutableStateOf(false) }
    var presetName by rememberSaveable { mutableStateOf(ReviewPreset.STANDARD.name) }
    var deferToTomorrow by rememberSaveable { mutableStateOf(false) }
    var showPicker by rememberSaveable { mutableStateOf(false) }
    val preset = ReviewPreset.entries.firstOrNull { it.name == presetName } ?: ReviewPreset.STANDARD
    val source: PlanSourceOption? = remember(subjectSources, chosenId) {
        subjectSources.firstOrNull { it.id == chosenId } ?: subjectSources.firstOrNull { !it.extended } ?: subjectSources.firstOrNull()
    }
    val checkedToday = store.hasCheckedInToday(subject)

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar(subject.newPlanTitle, onBack = { nav.back() })
        if (source == null) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                if (sources.isEmpty()) CircularProgressIndicator(color = palette.accent, modifier = Modifier.size(28.dp))
                else EmptyHint("没有可用的学习来源")
            }
            return@Column
        }
        LazyColumn(Modifier.weight(1f).fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp)) {
            item {
                PlanConfigCard(
                    subject = subject,
                    source = source,
                    listCount = listCount,
                    onListCount = { listCount = it.coerceIn(1, 60) },
                    sequential = sequential,
                    onSequential = { sequential = it },
                    preset = preset,
                    onPreset = { presetName = it.name },
                    onPickSource = { showPicker = true },
                    extraBottom = {
                        if (checkedToday) {
                            com.nihonlist.app.ui.components.DividerLine(Modifier.padding(vertical = 10.dp))
                            ToggleRow("明天开始", deferToTomorrow, { deferToTomorrow = it }, detail = "今天已经打过卡，创建的计划从明天开始显示")
                        }
                    },
                )
                Text(
                    "复习间隔按艾宾浩斯遗忘曲线安排：词单在记忆后的第 1/2/4/7/15 天（或所选预设）再次进入复习任务；每天完成当日全部任务后自动进入下一天。",
                    style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(horizontal = 4.dp, vertical = 10.dp),
                )
            }
        }
        Box(
            Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = 16.dp, vertical = 10.dp).height(50.dp).clip(RoundedCornerShape(12.dp)).background(palette.accentFill)
                .clickable {
                    val src = source
                    vm.launch {
                        val ok = store.startPlanFromSource(src, listCount, sequential, preset.offsets, deferToTomorrow && checkedToday)
                        if (ok) {
                            store.showToast(if (deferToTomorrow && checkedToday) "计划将从明天开始" else "已开始学习")
                            nav.resetTo(if (subject == PlanSubject.WORDS) Routes.WORDS else Routes.GRAMMAR)
                        } else {
                            store.showToast("无法创建计划，请检查词库是否已加载")
                        }
                    }
                },
            contentAlignment = Alignment.Center,
        ) { Text("开始学习", color = Color.White, style = AppType.calloutBold) }
    }

    if (showPicker) {
        SourcePickerDialog(
            subject = subject,
            sources = subjectSources,
            selectedId = source?.id,
            onDismiss = { showPicker = false },
            onSelect = { opt -> chosenId = opt.id; listCount = listCount.coerceAtMost(maxOf(1, opt.total)); showPicker = false },
            allowExtended = true,
        )
    }
}

@Suppress("unused")
private fun unusedPlanRefs(p: PlanProgress?, g: GrammarPlanProgress?) = p to g