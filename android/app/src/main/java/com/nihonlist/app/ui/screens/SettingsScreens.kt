package com.nihonlist.app.ui.screens

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import com.nihonlist.app.ui.components.GlassTuning
import com.nihonlist.app.ui.components.glassClickable
import com.nihonlist.app.ui.components.HorizontalDividerLine
import androidx.compose.material.icons.filled.AddCircleOutline
import androidx.compose.material.icons.filled.RadioButtonUnchecked
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Description
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Timelapse
import androidx.compose.material.icons.filled.FormatListBulleted
import androidx.compose.material.icons.filled.Code
import androidx.compose.material.icons.filled.Lock
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.AutoStories
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.Cloud
import androidx.compose.material.icons.filled.GraphicEq
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.VolumeUp
import androidx.compose.material.icons.filled.Language
import androidx.compose.material.icons.filled.Storage
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material.icons.filled.MenuBook
import androidx.compose.material.icons.filled.Folder
import androidx.compose.material.icons.filled.List
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.nihonlist.app.AppViewModel
import com.nihonlist.app.data.AIProvider
import com.nihonlist.app.data.AIService
import com.nihonlist.app.data.DisplayMode
import com.nihonlist.app.data.GrammarTapBehavior
import com.nihonlist.app.data.SingleStyle
import com.nihonlist.app.data.StudyMode
import com.nihonlist.app.data.TapBehavior
import com.nihonlist.app.data.importer.BackupManager
import com.nihonlist.app.ui.components.SectionCard
import com.nihonlist.app.ui.components.SelectChip
import com.nihonlist.app.ui.components.SettingsIconTile
import com.nihonlist.app.ui.components.SubPageBar
import com.nihonlist.app.ui.components.ToggleRow
import com.nihonlist.app.ui.components.ScreenBackground
import com.nihonlist.app.ui.components.InsetDivider
import com.nihonlist.app.ui.nav.Routes
import com.nihonlist.app.ui.nav.back
import com.nihonlist.app.ui.nav.go
import com.nihonlist.app.ui.nav.resetTo
import com.nihonlist.app.ui.theme.AppType
import com.nihonlist.app.ui.theme.LocalPalette
import kotlinx.coroutines.launch
import kotlin.math.roundToInt

/** 设置主页（对应 iOS Views/SettingsView.swift）。 */
@Composable
fun SettingsScreen(vm: AppViewModel, nav: NavController) {
    val context = LocalContext.current
    val palette = LocalPalette.current
    val settings by vm.settings.collectAsStateWithLifecycle()
    val state by vm.state.collectAsStateWithLifecycle()
    var storageText by remember { mutableStateOf("…") }
    var showDenied by remember { mutableStateOf(false) }
    var deniedTitle by remember { mutableStateOf("无法开启提醒") }

    var pendingNotifTarget by remember { mutableStateOf("reminder") }
    val notifLauncher = rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestPermission()) { granted ->
        if (!granted) {
            if (pendingNotifTarget == "badge") {
                vm.store.updateSettings { it.copy(appBadgeEnabled = false) }
            } else {
                vm.store.updateSettings { it.copy(reminderEnabled = false) }
            }
            deniedTitle = "无法开启提醒"
            showDenied = true
        }
    }
    LaunchedEffect(state, settings) { storageText = totalCachedText(context) }

    ScreenBackground {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            // 顶栏：居中标题 + 右上角液态玻璃「完成」（对应 iOS NavigationStack inline 标题 + 完成按钮）
            Box(Modifier.fillMaxWidth().height(48.dp)) {
                Text("设置", style = AppType.headline, color = if (palette.isDark) Color.White else Color.Black, modifier = Modifier.align(Alignment.Center))
                Box(
                    Modifier.align(Alignment.CenterEnd).padding(end = 16.dp).height(38.dp).widthIn(min = 72.dp).clip(RoundedCornerShape(19.dp)).glassClickable { nav.back() },
                    contentAlignment = Alignment.Center,
                ) {
                    com.nihonlist.app.ui.components.GlassBackdrop(Modifier.matchParentSize(), cornerRadius = 19.dp)
                    Text("完成", style = AppType.calloutBold, color = if (palette.isDark) Color.White else Color.Black, modifier = Modifier.padding(horizontal = 14.dp))
                }
            }
            LazyColumn(Modifier.fillMaxSize().navigationBarsPadding(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(18.dp)) {
                // 学习
                item {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        SettingsSectionLabel("学习")
                        SectionCard {
                            SettingsRow(Icons.Filled.MenuBook, Color(0xFF3B82F6), "单词设置", settings.displayMode.title, { nav.go(Routes.WORD_SETTINGS) }, true)
                            SettingsRow(Icons.Filled.AutoStories, Color(0xFF22A06B), "语法设置", settings.grammarDisplayMode.title, { nav.go(Routes.GRAMMAR_SETTINGS) }, false)
                        }
                    }
                }
                // 交互与反馈
                item {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        SettingsSectionLabel("交互与反馈")
                        SectionCard {
                            ToggleRow("界面动画", settings.animationsEnabled, { v -> vm.store.updateSettings { it.copy(animationsEnabled = v) } })
                            InsetDivider(startPadding = 16.dp)
                            ToggleRow("震动反馈", settings.hapticFeedbackEnabled, { v -> vm.store.updateSettings { it.copy(hapticFeedbackEnabled = v) } })
                        }
                    }
                }
                // 每日计划提醒
                item {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        SettingsSectionLabel("每日计划提醒")
                        SectionCard {
                            ToggleRow("每日提醒", settings.reminderEnabled, { enabled ->
                                if (enabled) {
                                    vm.store.updateSettings { it.copy(reminderEnabled = true) }
                                    if (android.os.Build.VERSION.SDK_INT >= 33 && androidx.core.content.ContextCompat.checkSelfPermission(context, android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                                        pendingNotifTarget = "reminder"
                                        notifLauncher.launch(android.Manifest.permission.POST_NOTIFICATIONS)
                                    }
                                } else vm.store.updateSettings { it.copy(reminderEnabled = false) }
                            })
                            if (settings.reminderEnabled) {
                                InsetDivider(startPadding = 16.dp)
                                Row(Modifier.fillMaxWidth().clickable {
                                    android.app.TimePickerDialog(context, { _, h, m -> vm.store.updateSettings { it.copy(reminderHour = h, reminderMinute = m) } }, settings.reminderHour, settings.reminderMinute, true).show()
                                }.padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                                    Text("提醒时间", style = AppType.body, modifier = Modifier.weight(1f))
                                    Text("%02d:%02d".format(settings.reminderHour, settings.reminderMinute), style = AppType.body, color = palette.secondaryText)
                                }
                            }
                            InsetDivider(startPadding = 16.dp)
                            ToggleRow("桌面角标", settings.appBadgeEnabled, { enabled ->
                                if (enabled) {
                                    vm.store.updateSettings { it.copy(appBadgeEnabled = true) }
                                    if (android.os.Build.VERSION.SDK_INT >= 33 && androidx.core.content.ContextCompat.checkSelfPermission(context, android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                                        pendingNotifTarget = "badge"
                                        notifLauncher.launch(android.Manifest.permission.POST_NOTIFICATIONS)
                                    }
                                } else vm.store.updateSettings { it.copy(appBadgeEnabled = false) }
                            })
                        }
                        Text("角标显示今日剩余学习任务组数，完成后自动清零。", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(horizontal = 4.dp))
                    }
                }
                // 词典与 AI
                item {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        SettingsSectionLabel("词典与 AI")
                        SectionCard {
                            SettingsRow(Icons.Filled.Language, Color(0xFF14B8A6), "在线词典", "${settings.dictionaries.count { it.enabled }} 个已启用", { nav.go(Routes.ONLINE_DICT_SETTINGS) }, true)
                            SettingsRow(Icons.Filled.AutoAwesome, Color(0xFF8B5CF6), "AI 释义", com.nihonlist.app.data.AIService.summary(settings), { nav.go(Routes.AI_SETTINGS) }, false)
                        }
                    }
                }
                // 发音
                item {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        SettingsSectionLabel("发音")
                        SectionCard {
                            SettingsRow(Icons.Filled.GraphicEq, Color(0xFFEF4444), "系统发音", "", { nav.go(Routes.PRON_SETTINGS) }, false, hideDetail = true)
                        }
                        Text("发音包含 NHK 真人发音、TTS 合成发音与系统 TTS 发音；TTS 合成发音与系统 TTS 发音受语音合成技术限制，可能存在偏差。", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(horizontal = 4.dp))
                    }
                }
                // 数据
                item {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        SettingsSectionLabel("数据")
                        SectionCard {
                            SettingsRow(Icons.Filled.Folder, Color(0xFFEC4899), "存储空间", storageText, { nav.go(Routes.STORAGE) }, true)
                            SettingsRow(Icons.Filled.List, Color(0xFFF97316), "学习数据", "", { nav.go(Routes.LEARNING_DATA) }, true, hideDetail = true)
                            SettingsRow(Icons.Filled.Cloud, Color(0xFF64748B), "备份与重置", "", { nav.go(Routes.DATA_SETTINGS) }, false, hideDetail = true)
                        }
                    }
                }
                // 关于
                item {
                    SectionCard {
                        SettingsRow(Icons.Filled.Info, Color(0xFF6366F1), "关于", "NihonList", { nav.go(Routes.ABOUT) }, false)
                    }
                }
                // 调试：玻璃气泡调参面板（覆盖在上方 70%，底部标签栏仍可操作；收起后右上角保留「玻璃参数」浮标）
                item {
                    SectionCard {
                        SettingsRow(Icons.Filled.Tune, Color(0xFF0EA5E9), "玻璃气泡参数", "调试：实时调整折射 / 形状 / 玻璃参数", {
                            GlassTuning.panelOpen = true
                            GlassTuning.chipVisible = true
                        }, false, hideDetail = true)
                    }
                }
            }
        }
    }

    if (showDenied) {
        AlertDialog(
            onDismissRequest = { showDenied = false },
            title = { Text(deniedTitle) },
            text = { Text("请在系统设置中允许 NihonList 发送通知，再开启每日提醒或桌面角标。") },
            confirmButton = { Text("前往设置", color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable {
                showDenied = false
                context.startActivity(android.content.Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, context.packageName))
            }.padding(8.dp)) },
            dismissButton = { Text("取消", modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { showDenied = false }.padding(8.dp)) },
        )
    }
}

@Composable
private fun SettingsRow(icon: androidx.compose.ui.graphics.vector.ImageVector, color: Color, title: String, subtitle: String, onClick: () -> Unit, showDivider: Boolean, hideDetail: Boolean = false) {
    val palette = LocalPalette.current
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        SettingsIconTile(icon = icon, color = color, size = 30.dp)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(title, style = AppType.body)
            if (!hideDetail) Text(subtitle, style = AppType.footnote, color = palette.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Text("›", fontSize = 20.sp, color = palette.tertiaryText)
    }
    if (showDivider) com.nihonlist.app.ui.components.InsetDivider(startPadding = 42.dp)
}

/** 单词设置（对应 iOS Views/WordSettingsView.swift）。 */
@Composable
fun WordSettingsScreen(vm: AppViewModel, nav: NavController) {
    val settings by vm.settings.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val update: ((com.nihonlist.app.data.prefs.AppSettings) -> com.nihonlist.app.data.prefs.AppSettings) -> Unit = { s -> vm.store.updateSettings(s) }
    Column(Modifier.fillMaxSize().background(palette.background).statusBarsPadding()) {
        SubPageBar("单词设置", onBack = { nav.back() })
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
            FormSectionHeader("显示")
            IosFormCard {
                Column {
                    MenuPickerRow("显示模式", settings.displayMode, DisplayMode.entries, { it.title }, { m -> update { it.copy(displayMode = m) } })
                    if (settings.displayMode != DisplayMode.BILINGUAL) {
                        HorizontalDividerLine(Modifier.padding(start = 16.dp))
                        MenuPickerRow("单语样式", settings.singleStyle, SingleStyle.entries, { it.title }, { st -> update { it.copy(singleStyle = st) } })
                    }
                }
            }
            FormSectionHeader("单词行点击")
            IosFormCard {
                MenuPickerRow("点击单词行", settings.tapBehavior, TapBehavior.entries, { it.title }, { b -> update { it.copy(tapBehavior = b) } })
            }
            Text(settings.tapBehavior.detail, style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(horizontal = 20.dp, vertical = 7.dp))
            Spacer(Modifier.height(24.dp))
        }
    }
}

/** 语法设置（对应 iOS Views/GrammarSettingsView.swift）：显示模式与点击语法行两个菜单行 + 说明 footer。 */
@Composable
fun GrammarSettingsScreen(vm: AppViewModel, nav: NavController) {
    val settings by vm.settings.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val update: ((com.nihonlist.app.data.prefs.AppSettings) -> com.nihonlist.app.data.prefs.AppSettings) -> Unit = { s -> vm.store.updateSettings(s) }
    Column(Modifier.fillMaxSize().background(palette.background).statusBarsPadding()) {
        SubPageBar("语法设置", onBack = { nav.back() })
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
            FormSectionHeader("显示")
            IosFormCard {
                Column {
                    MenuPickerRow("显示模式", settings.grammarDisplayMode, DisplayMode.entries, { it.title }, { m -> update { it.copy(grammarDisplayMode = m) } })
                }
            }
            FormSectionHeader("语法行点击")
            IosFormCard {
                MenuPickerRow("点击语法行", settings.grammarTapBehavior, GrammarTapBehavior.entries, { it.title }, { b -> update { it.copy(grammarTapBehavior = b) } })
            }
            Text(settings.grammarTapBehavior.detail, style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(horizontal = 20.dp, vertical = 7.dp))
            Spacer(Modifier.height(24.dp))
        }
    }
}



/** 交互与练习设置（动画 / 触感 / 学习模式 / 听写默认参数）。 */
@Composable
fun PracticeSettingsScreen(vm: AppViewModel, nav: NavController) {
    val settings by vm.settings.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val update: ((com.nihonlist.app.data.prefs.AppSettings) -> com.nihonlist.app.data.prefs.AppSettings) -> Unit = { s -> vm.store.updateSettings(s) }
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar("交互与练习", onBack = { nav.back() })
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp)) {
            item {
                SectionCard {
                    Text("当前学习模式", style = AppType.headline)
                    Row(Modifier.padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        StudyMode.entries.forEach { m -> SelectChip(m.title, m == settings.studyMode) { update { it.copy(studyMode = m) } } }
                    }
                }
                SectionCard(Modifier.padding(top = 12.dp)) {
                    ToggleRow("动画效果", settings.animationsEnabled, { v -> update { it.copy(animationsEnabled = v) } }, detail = "关闭后减少切换动画与自动朗读")
                    ToggleRow("触感反馈", settings.hapticFeedbackEnabled, { v -> update { it.copy(hapticFeedbackEnabled = v) } })
                }
                SectionCard(Modifier.padding(top = 12.dp)) {
                    Text("听写默认参数", style = AppType.headline, modifier = Modifier.padding(bottom = 4.dp))
                    Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text("单词重复次数", style = AppType.body, modifier = Modifier.weight(1f))
                        StepperButton(Icons.Filled.Remove, settings.dictationRepeatCount > 1) { update { it.copy(dictationRepeatCount = it.dictationRepeatCount - 1) } }
                        Text("${settings.dictationRepeatCount}", style = AppType.headline, textAlign = TextAlign.Center, modifier = Modifier.width(40.dp))
                        StepperButton(Icons.Filled.Add, settings.dictationRepeatCount < 8) { update { it.copy(dictationRepeatCount = it.dictationRepeatCount + 1) } }
                    }
                    Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text("单词间隔", style = AppType.body, modifier = Modifier.weight(1f))
                        StepperButton(Icons.Filled.Remove, settings.dictationInterval > 1.0) { update { it.copy(dictationInterval = it.dictationInterval - 0.5) } }
                        Text("${settings.dictationInterval.roundToInt()}s", style = AppType.headline, textAlign = TextAlign.Center, modifier = Modifier.width(40.dp))
                        StepperButton(Icons.Filled.Add, settings.dictationInterval < 15.0) { update { it.copy(dictationInterval = it.dictationInterval + 0.5) } }
                    }
                    ToggleRow("自动播放下一个", settings.dictationAutoNext, { v -> update { it.copy(dictationAutoNext = v) } })
                    ToggleRow("循环播放", settings.dictationLoopPlaylist, { v -> update { it.copy(dictationLoopPlaylist = v) } })
                    ToggleRow("播放中文释义", settings.playMeaningInDictation, { v -> update { it.copy(playMeaningInDictation = v) } })
                }
                Text("iOS 端听写/拼词/测验结束会写入学习时长记录；Android 端同样记录（见学习统计）。", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(horizontal = 6.dp, vertical = 8.dp))
            }
        }
    }
}

/** 发音设置（对应 iOS Views/PronunciationSettingsView.swift）：系统发音语速与试听。 */
@Composable
fun PronunciationSettingsScreen(vm: AppViewModel, nav: NavController) {
    val settings by vm.settings.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val update: ((com.nihonlist.app.data.prefs.AppSettings) -> com.nihonlist.app.data.prefs.AppSettings) -> Unit = { s -> vm.store.updateSettings(s) }
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar("发音", onBack = { nav.back() })
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp)) {
            item {
                SectionCard {
                    Text("系统发音", style = AppType.footnote, color = palette.secondaryText)
                    Row(Modifier.padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text("语速", style = AppType.body)
                        Slider(
                            value = settings.speechRate, onValueChange = { v -> update { it.copy(speechRate = (v * 100).roundToInt() / 100f) } },
                            valueRange = 0.25f..0.65f, modifier = Modifier.weight(1f).padding(horizontal = 8.dp),
                        )
                        Text(String.format(java.util.Locale.US, "%.2f", settings.speechRate), style = AppType.body.copy(fontSize = 15.sp), color = palette.secondaryText)
                    }
                    Row(Modifier.padding(top = 6.dp).clip(RoundedCornerShape(8.dp)).clickable { vm.speech.speak("こんにちは", rate = settings.speechRate) }.padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Icon(Icons.Filled.VolumeUp, contentDescription = null, tint = palette.accent)
                        Text("试听系统发音（こんにちは）", style = AppType.body, color = palette.accent)
                    }
                }
                Text("发音包含 NHK 真人发音、TTS 合成发音与系统 TTS 发音；TTS 合成发音与系统 TTS 发音受语音合成技术限制，可能存在偏差。本页语速仅影响系统 TTS 朗读。", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(horizontal = 4.dp, vertical = 8.dp))
            }
        }
    }
}

/** AI 释义设置（对应 iOS Views/AISettingsView.swift）。 */
@Composable
fun AISettingsScreen(vm: AppViewModel, nav: NavController) {
    val settings by vm.settings.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val update: ((com.nihonlist.app.data.prefs.AppSettings) -> com.nihonlist.app.data.prefs.AppSettings) -> Unit = { s -> vm.store.updateSettings(s) }
    var endpoint by remember(settings.aiEndpoint) { mutableStateOf(settings.aiEndpoint) }
    var apiKey by remember(settings.aiApiKey) { mutableStateOf(settings.aiApiKey) }
    var model by remember(settings.aiModel) { mutableStateOf(settings.aiModel) }
    var testing by remember { mutableStateOf(false) }
    var testResult by remember { mutableStateOf<String?>(null) }
    val provider = settings.aiProvider

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar("AI 释义", onBack = { nav.back() })
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp)) {
            item {
                SectionCard {
                    Text("服务商", style = AppType.headline)
                    Row(Modifier.padding(top = 8.dp).horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        AIProvider.selectable.forEach { p ->
                            SelectChip(p.title, p == provider) {
                                vm.store.updateSettings {
                                    it.copy(
                                        aiEndpoint = p.defaultEndpoint ?: it.aiEndpoint,
                                        aiModel = p.models.firstOrNull() ?: it.aiModel,
                                    )
                                }
                            }
                        }
                    }
                    Text("当前识别：${provider.title} · ${settings.aiSummary}", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 8.dp))
                }
                SectionCard(Modifier.padding(top = 12.dp)) {
                    Text("接口地址", style = AppType.footnote, color = palette.secondaryText)
                    OutlinedTextField(value = endpoint, onValueChange = { endpoint = it }, singleLine = true, placeholder = { Text("https://…/chat/completions") }, modifier = Modifier.fillMaxWidth().padding(top = 4.dp))
                    Text("API Key", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 10.dp))
                    OutlinedTextField(value = apiKey, onValueChange = { apiKey = it }, singleLine = true, placeholder = { Text("sk-…") }, modifier = Modifier.fillMaxWidth().padding(top = 4.dp))
                    Text("API Key 仅保存在本机，不会上传到其他服务器。", style = AppType.caption, color = palette.secondaryText, modifier = Modifier.padding(top = 4.dp))
                    provider.keyPageURL?.let { url ->
                        Text("获取 API Key ›", style = AppType.footnote, color = palette.accent, modifier = Modifier.padding(top = 6.dp).clickable { runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) } })
                    }
                    Text("模型", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 10.dp))
                    OutlinedTextField(value = model, onValueChange = { model = it }, singleLine = true, placeholder = { Text("如 deepseek-chat") }, modifier = Modifier.fillMaxWidth().padding(top = 4.dp))
                    if (provider.models.isNotEmpty()) {
                        Row(Modifier.padding(top = 6.dp).horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            provider.models.forEach { m -> SelectChip(m, m == model) { model = m } }
                        }
                    }
                    Row(Modifier.padding(top = 12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        SelectChip("保存", true) {
                            vm.store.updateSettings { it.copy(aiEndpoint = endpoint.trim(), aiApiKey = apiKey.trim(), aiModel = model.trim()) }
                            vm.store.showToast("已保存 AI 设置")
                        }
                        SelectChip(if (testing) "测试中…" else "测试连接", false) {
                            if (testing) return@SelectChip
                            val snapshot = settings.copy(aiEndpoint = endpoint.trim(), aiApiKey = apiKey.trim(), aiModel = model.trim())
                            testing = true; testResult = null
                            scope.launch {
                                val res = AIService.explain(snapshot, "请回复「连接成功」四个字。")
                                testResult = res.fold(onSuccess = { "连接成功：${it.take(60)}" }, onFailure = { "连接失败：${it.message}" })
                                testing = false
                            }
                        }
                    }
                    testResult?.let { Text(it, style = AppType.footnote, color = if (it.startsWith("连接成功")) palette.doneGreen else palette.wrong, modifier = Modifier.padding(top = 8.dp)) }
                }
            }
        }
    }
}

/** 在线词典设置（对应 iOS Views/DictionarySettingsView.swift）。 */
@Composable
fun DictionarySettingsScreen(vm: AppViewModel, nav: NavController) {
    val settings by vm.settings.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    var showAdd by remember { mutableStateOf(false) }
    var editing by remember { mutableStateOf(false) }
    val fg = if (palette.isDark) Color.White else Color.Black
    Column(Modifier.fillMaxSize().background(palette.background).statusBarsPadding()) {
        Box(Modifier.fillMaxWidth().height(52.dp).padding(horizontal = 12.dp)) {
            Box(Modifier.align(Alignment.CenterStart).size(38.dp).clip(RoundedCornerShape(19.dp)).glassClickable { nav.back() }, contentAlignment = Alignment.Center) {
                com.nihonlist.app.ui.components.GlassBackdrop(Modifier.matchParentSize(), cornerRadius = 19.dp, refractionOffset = 12.dp)
                Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "返回", tint = fg, modifier = Modifier.size(20.dp))
            }
            Text("在线词典", style = AppType.headline, color = fg, modifier = Modifier.align(Alignment.Center))
            Text(if (editing) "完成" else "编辑", style = AppType.body, color = palette.accent, modifier = Modifier.align(Alignment.CenterEnd).clickable { editing = !editing }.padding(horizontal = 8.dp, vertical = 6.dp))
        }
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
            FormSectionHeader("已启用 ${settings.dictionaries.count { it.enabled }} 个")
            IosFormCard {
                Column {
                    settings.dictionaries.forEachIndexed { idx, dict ->
                        Row(Modifier.fillMaxWidth().clickable {
                            if (editing) {
                                if (!dict.builtin) vm.store.updateSettings { st -> st.copy(dictionaries = st.dictionaries.filter { it.id != dict.id }) }
                            } else {
                                vm.store.updateSettings { st -> st.copy(dictionaries = st.dictionaries.map { if (it.id == dict.id) it.copy(enabled = !it.enabled) else it }) }
                            }
                        }.padding(horizontal = 14.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                            Icon(
                                if (editing && !dict.builtin) Icons.Filled.Delete else if (dict.enabled) Icons.Filled.CheckCircle else Icons.Filled.RadioButtonUnchecked,
                                contentDescription = null,
                                tint = if (editing && !dict.builtin) palette.wrong else if (dict.enabled) palette.accent else palette.secondaryText.copy(alpha = 0.45f),
                                modifier = Modifier.size(21.dp),
                            )
                            Spacer(Modifier.width(12.dp))
                            Column(Modifier.weight(1f)) {
                                Text(dict.name, fontSize = 16.sp, color = fg)
                                Text(dict.url, fontSize = 14.sp, color = palette.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 2.dp))
                            }
                        }
                        if (idx < settings.dictionaries.lastIndex) HorizontalDividerLine(Modifier.padding(start = 46.dp))
                    }
                }
            }
            IosFormCard(Modifier.padding(top = 22.dp)) {
                Row(Modifier.fillMaxWidth().clickable { showAdd = true }.padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Filled.AddCircleOutline, contentDescription = null, tint = palette.accent, modifier = Modifier.size(20.dp))
                    Spacer(Modifier.width(8.dp))
                    Text("添加在线词典", style = AppType.body, color = palette.accent)
                }
            }
            Spacer(Modifier.height(24.dp))
        }
    }
    if (showAdd) {
        var newName by remember { mutableStateOf("") }
        var newUrl by remember { mutableStateOf("") }
        var err by remember { mutableStateOf<String?>(null) }
        AlertDialog(
            onDismissRequest = { showAdd = false },
            containerColor = palette.card,
            title = { Text("添加在线词典", style = AppType.headline) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    androidx.compose.material3.OutlinedTextField(value = newName, onValueChange = { newName = it }, singleLine = true, placeholder = { Text("名称") }, modifier = Modifier.fillMaxWidth())
                    androidx.compose.material3.OutlinedTextField(value = newUrl, onValueChange = { newUrl = it }, singleLine = true, placeholder = { Text("链接（用 @word@ 代替单词）") }, modifier = Modifier.fillMaxWidth())
                    Text(err ?: "例如：https://www.google.com/search?q=@word@", style = AppType.footnote, color = if (err != null) palette.wrong else palette.secondaryText)
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    val name = newName.trim()
                    val url = newUrl.trim()
                    if (name.isEmpty()) { err = "名称不能为空，请重新添加。"; return@TextButton }
                    if (!url.contains("@word@")) { err = "链接需包含 @word@ 且为合法 URL，请重新添加。"; return@TextButton }
                    vm.store.updateSettings { st -> st.copy(dictionaries = st.dictionaries + com.nihonlist.app.data.OnlineDictionary(java.util.UUID.randomUUID().toString(), name, url, true, false)) }
                    showAdd = false
                }) { Text("添加", color = palette.accent) }
            },
            dismissButton = { TextButton(onClick = { showAdd = false }) { Text("取消", color = palette.accent) } },
        )
    }
}

@Composable
fun AboutScreen(vm: AppViewModel, nav: NavController) {
    val palette = LocalPalette.current
    val context = LocalContext.current
    var showLicenses by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxSize().background(palette.background).statusBarsPadding()) {
        SubPageBar("关于", onBack = { nav.back() })
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 24.dp)) {
            // 头部：图标 + 版本胶囊 + 名称 + 标语（对应 iOS AboutView 头部）
            Column(Modifier.fillMaxWidth().padding(top = 8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Box(Modifier.size(74.dp).clip(RoundedCornerShape(17.dp)).background(palette.softFill), contentAlignment = Alignment.Center) {
                    Text("日", fontSize = 34.sp, fontWeight = FontWeight.Bold, color = if (palette.isDark) Color.White else Color.Black)
                }
                Row(Modifier.padding(top = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("NihonList", fontSize = 22.sp, fontWeight = FontWeight.Bold, color = if (palette.isDark) Color.White else Color.Black)
                    Spacer(Modifier.width(8.dp))
                    Text("1.1.0", fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(50)).background(palette.accent.copy(alpha = 0.11f)).padding(horizontal = 9.dp, vertical = 5.dp))
                }
                Text("把 JLPT 备考，变成每天可完成的一小步。", fontSize = 15.sp, color = palette.secondaryText, modifier = Modifier.padding(top = 8.dp))
            }
            // 项目介绍卡
            Box(Modifier.fillMaxWidth().padding(top = 20.dp).clip(RoundedCornerShape(20.dp)).background(palette.card).padding(22.dp)) {
                Column {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.width(4.dp).height(13.dp).clip(RoundedCornerShape(2.dp)).background(palette.accent))
                        Spacer(Modifier.width(8.dp))
                        Text("项目介绍", fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = palette.accent)
                    }
                    Text("专注 JLPT N5–N1，免费且开源", fontSize = 20.sp, fontWeight = FontWeight.Bold, color = if (palette.isDark) Color.White else Color.Black, modifier = Modifier.padding(top = 10.dp))
                    Text("NihonList 是一款免费、开源的 Android 手机与平板日语学习 App，专注 JLPT N5–N1。按天安排新学与复习，用艾宾浩斯遗忘曲线巩固记忆；无需账号，核心流程离线可用。",
                        fontSize = 15.sp, lineHeight = 22.sp, color = if (palette.isDark) Color.White else Color.Black, modifier = Modifier.padding(top = 8.dp))
                    Text("学习数据默认保存在本机，可自行导出备份。", fontSize = 13.sp, color = palette.secondaryText, modifier = Modifier.padding(top = 16.dp))
                }
            }
            // 核心体验
            FormSectionHeader("核心体验")
            IosFormCard {
                Column(Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        AboutFeatureTile(Icons.Filled.FormatListBulleted, "列表式学习", Modifier.weight(1f))
                        AboutFeatureTile(Icons.Filled.Timelapse, "遗忘曲线复习", Modifier.weight(1f))
                    }
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        AboutFeatureTile(Icons.Filled.Edit, "多样化练习", Modifier.weight(1f))
                        AboutFeatureTile(Icons.Filled.Lock, "数据留在本机", Modifier.weight(1f))
                    }
                }
            }
            // 开源与许可
            FormSectionHeader("开源与许可")
            IosFormCard {
                Column {
                    Row(Modifier.fillMaxWidth().clickable {
                        runCatching { context.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse("https://github.com/cayww/NihonList"))) }
                    }.padding(horizontal = 14.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                        SettingsIconTile(Icons.Filled.Code, palette.secondaryText.copy(alpha = 0.25f), size = 30.dp)
                        Spacer(Modifier.width(12.dp))
                        Column(Modifier.weight(1f)) {
                            Text("查看源代码", fontSize = 17.sp, color = if (palette.isDark) Color.White else Color.Black)
                            Text("github.com/cayww/NihonList", fontSize = 13.sp, color = palette.secondaryText, modifier = Modifier.padding(top = 2.dp))
                        }
                        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = null, tint = palette.secondaryText.copy(alpha = 0.5f), modifier = Modifier.size(18.dp))
                    }
                    HorizontalDividerLine(Modifier.padding(start = 56.dp))
                    Row(Modifier.fillMaxWidth().clickable { showLicenses = true }.padding(horizontal = 14.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                        SettingsIconTile(Icons.Filled.Description, palette.accent.copy(alpha = 0.14f), size = 30.dp)
                        Spacer(Modifier.width(12.dp))
                        Column(Modifier.weight(1f)) {
                            Text("开源许可与词库来源", fontSize = 17.sp, color = if (palette.isDark) Color.White else Color.Black)
                            Text("代码 MIT · 第三方内容另附许可", fontSize = 13.sp, color = palette.secondaryText, modifier = Modifier.padding(top = 2.dp))
                        }
                        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = null, tint = palette.secondaryText.copy(alpha = 0.5f), modifier = Modifier.size(18.dp))
                    }
                }
            }
        }
    }
    if (showLicenses) {
        AlertDialog(
            onDismissRequest = { showLicenses = false },
            containerColor = palette.card,
            title = { Text("开源许可与词库来源", style = AppType.headline) },
            text = {
                Text("代码 MIT · 第三方内容另附许可\n\nKanjiVG（CC BY-SA 3.0）\nFUN Japanese Learning（CC BY 4.0）\nKotoba（MIT License）\nOpenCC（Apache-2.0）\nDuctus（GPL-3.0-or-later）\nMIT License", style = AppType.footnote, color = palette.secondaryText)
            },
            confirmButton = { TextButton(onClick = { showLicenses = false }) { Text("完成", color = palette.accent) } },
        )
    }
}

@Composable
private fun AboutFeatureTile(icon: androidx.compose.ui.graphics.vector.ImageVector, title: String, modifier: Modifier = Modifier) {
    val palette = LocalPalette.current
    Row(modifier.clip(RoundedCornerShape(12.dp)).background(palette.softFill.copy(alpha = 0.6f)).padding(horizontal = 8.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(24.dp).clip(RoundedCornerShape(7.dp)).background(palette.accent.copy(alpha = 0.14f)), contentAlignment = Alignment.Center) {
            Icon(icon, contentDescription = null, tint = palette.accent, modifier = Modifier.size(14.dp))
        }
        Spacer(Modifier.width(6.dp))
        Text(title, fontSize = 13.sp, fontWeight = FontWeight.Medium, color = if (palette.isDark) Color.White else Color.Black, maxLines = 2, lineHeight = 17.sp)
    }
}

@Composable
private fun SettingsSectionLabel(text: String) {
    val palette = LocalPalette.current
    Text(text, style = AppType.footnote.copy(fontWeight = FontWeight.Medium), color = palette.secondaryText, modifier = Modifier.padding(horizontal = 4.dp, vertical = 2.dp))
}
