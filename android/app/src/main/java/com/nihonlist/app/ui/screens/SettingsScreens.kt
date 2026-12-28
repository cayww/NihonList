package com.nihonlist.app.ui.screens

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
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
import androidx.compose.foundation.layout.width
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
import androidx.compose.material.icons.filled.Language
import androidx.compose.material.icons.filled.Storage
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material.icons.filled.MenuBook
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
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
    val palette = LocalPalette.current
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar("设置", onBack = { nav.back() })
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp)) {
            item {
                SectionCard {
                    SettingsRow(Icons.Filled.MenuBook, Color(0xFF3B82F6), "单词设置", "显示模式、单语样式与点击行为", { nav.go(Routes.WORD_SETTINGS) }, true)
                    SettingsRow(Icons.Filled.AutoStories, Color(0xFF22A06B), "语法设置", "语法显示与点击行为", { nav.go(Routes.GRAMMAR_SETTINGS) }, true)
                    SettingsRow(Icons.Filled.Tune, Color(0xFF8B5CF6), "交互与练习", "当前学习模式、动画、听写默认参数", { nav.go(Routes.PRACTICE_SETTINGS) }, false)
                }
            }
            item {
                SectionCard(Modifier.padding(top = 12.dp)) {
                    SettingsRow(Icons.Filled.GraphicEq, Color(0xFFF97316), "系统发音", "语速、每日提醒与桌面角标", { nav.go(Routes.PRON_SETTINGS) }, true)
                    SettingsRow(Icons.Filled.Language, Color(0xFF0EA5E9), "在线词典", "划词查询跳转的外部词典", { nav.go(Routes.ONLINE_DICT_SETTINGS) }, true)
                    SettingsRow(Icons.Filled.AutoAwesome, Color(0xFF8B5CF6), "AI 释义", "服务商、模型与 API Key", { nav.go(Routes.AI_SETTINGS) }, false)
                }
            }
            item {
                SectionCard(Modifier.padding(top = 12.dp)) {
                    SettingsRow(Icons.Filled.Cloud, Color(0xFF6366F1), "备份与重置", "导出 / 导入学习数据与设置", { nav.go(Routes.DATA_SETTINGS) }, true)
                    SettingsRow(Icons.Filled.Info, Color(0xFF64748B), "关于", "版本、开源许可与声明", { nav.go(Routes.ABOUT) }, false)
                }
            }
            item {
                Text(
                    "发音包含系统 TTS 发音；iOS 端的 NHK 真人发音包与 TTS 合成发音在 Android 端暂未迁移（见 MIGRATION_NOTES.md）。",
                    style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(horizontal = 6.dp, vertical = 10.dp),
                )
            }
        }
    }
}

@Composable
private fun SettingsRow(icon: androidx.compose.ui.graphics.vector.ImageVector, color: Color, title: String, subtitle: String, onClick: () -> Unit, showDivider: Boolean) {
    val palette = LocalPalette.current
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        SettingsIconTile(icon = icon, color = color, size = 30.dp)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(title, style = AppType.body)
            Text(subtitle, style = AppType.footnote, color = palette.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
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
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar("单词设置", onBack = { nav.back() })
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp)) {
            item {
                SectionCard {
                    Text("显示模式", style = AppType.headline)
                    Row(Modifier.padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        DisplayMode.entries.forEach { m -> SelectChip(m.title, m == settings.displayMode) { update { it.copy(displayMode = m) } } }
                    }
                    Text(SWITCH_DESC, style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 8.dp))
                }
                if (settings.displayMode != DisplayMode.BILINGUAL) {
                    SectionCard(Modifier.padding(top = 12.dp)) {
                        Text("单语样式", style = AppType.headline)
                        Row(Modifier.padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            SingleStyle.entries.forEach { s -> SelectChip(s.title, s == settings.singleStyle) { update { it.copy(singleStyle = s) } } }
                        }
                        Text("侧滑样式：划开查看隐藏侧；隐藏样式：点按遮挡块显示。", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 8.dp))
                    }
                }
                SectionCard(Modifier.padding(top = 12.dp)) {
                    Text("点击行为", style = AppType.headline)
                    TapBehavior.entries.forEach { b ->
                        val selected = b == settings.tapBehavior
                        Column(Modifier.fillMaxWidth().padding(top = 8.dp).clip(RoundedCornerShape(8.dp)).clickable { update { it.copy(tapBehavior = b) } }.padding(vertical = 4.dp)) {
                            Text(b.title, style = if (selected) AppType.subheadlineBold else AppType.subheadline, color = if (selected) palette.accent else Color.Unspecified)
                            Text(b.detail, style = AppType.caption, color = palette.secondaryText)
                        }
                    }
                }
            }
        }
    }
}

private const val SWITCH_DESC = "双语：同时显示日语与释义；只显示日语 / 只显示中文：另一侧按单语样式处理。"

/** 语法设置（对应 iOS Views/GrammarSettingsView.swift）。 */
@Composable
fun GrammarSettingsScreen(vm: AppViewModel, nav: NavController) {
    val settings by vm.settings.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val update: ((com.nihonlist.app.data.prefs.AppSettings) -> com.nihonlist.app.data.prefs.AppSettings) -> Unit = { s -> vm.store.updateSettings(s) }
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar("语法设置", onBack = { nav.back() })
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp)) {
            item {
                SectionCard {
                    Text("显示模式", style = AppType.headline)
                    Row(Modifier.padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        DisplayMode.entries.forEach { m -> SelectChip(m.title, m == settings.grammarDisplayMode) { update { it.copy(grammarDisplayMode = m) } } }
                    }
                    Text(SWITCH_DESC, style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 8.dp))
                }
                if (settings.grammarDisplayMode != DisplayMode.BILINGUAL) {
                    SectionCard(Modifier.padding(top = 12.dp)) {
                        Text("单语样式（语法）", style = AppType.headline)
                        Row(Modifier.padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            SingleStyle.entries.forEach { s -> SelectChip(s.title, s == settings.grammarSingleStyle) { update { it.copy(grammarSingleStyle = s) } } }
                        }
                    }
                }
                SectionCard(Modifier.padding(top = 12.dp)) {
                    Text("点击行为（语法）", style = AppType.headline)
                    GrammarTapBehavior.entries.forEach { b ->
                        val selected = b == settings.grammarTapBehavior
                        Column(Modifier.fillMaxWidth().padding(top = 8.dp).clip(RoundedCornerShape(8.dp)).clickable { update { it.copy(grammarTapBehavior = b) } }.padding(vertical = 4.dp)) {
                            Text(b.title, style = if (selected) AppType.subheadlineBold else AppType.subheadline, color = if (selected) palette.accent else Color.Unspecified)
                            Text(b.detail, style = AppType.caption, color = palette.secondaryText)
                        }
                    }
                }
            }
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

/** 系统发音设置（对应 iOS Views/PronunciationSettingsView.swift）：语速、提醒时间。 */
@Composable
fun PronunciationSettingsScreen(vm: AppViewModel, nav: NavController) {
    val settings by vm.settings.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val update: ((com.nihonlist.app.data.prefs.AppSettings) -> com.nihonlist.app.data.prefs.AppSettings) -> Unit = { s -> vm.store.updateSettings(s) }
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar("系统发音", onBack = { nav.back() })
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp)) {
            item {
                SectionCard {
                    Text("语速", style = AppType.headline)
                    Text("当前语速：${(settings.speechRate * 10).roundToInt() / 10.0}（默认 0.45，与 iOS 一致）", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 4.dp))
                    Slider(
                        value = settings.speechRate, onValueChange = { v -> update { it.copy(speechRate = (v * 100).roundToInt() / 100f) } },
                        valueRange = 0.1f..0.9f, modifier = Modifier.padding(top = 4.dp),
                    )
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        SelectChip("试听「こんにちは」", false) { vm.speech.speak("こんにちは", rate = settings.speechRate) }
                        Spacer(Modifier.width(8.dp))
                        SelectChip("停止", false) { vm.speech.stop() }
                    }
                    Text("Android 端使用系统 TTS（ja-JP）朗读，实际语速与音色取决于设备的语音引擎。", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 8.dp))
                }
                SectionCard(Modifier.padding(top = 12.dp)) {
                    ToggleRow("每日学习提醒", settings.reminderEnabled, { v -> update { it.copy(reminderEnabled = v) } }, detail = "iOS 端为本地通知；Android 端仅保存设置，未实现通知调度")
                    Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text("提醒时间", style = AppType.body, modifier = Modifier.weight(1f))
                        StepperButton(Icons.Filled.Remove, settings.reminderHour > 0) { update { it.copy(reminderHour = it.reminderHour - 1) } }
                        Text("${settings.reminderHour.toString().padStart(2, '0')}:${settings.reminderMinute.toString().padStart(2, '0')}", style = AppType.headline, modifier = Modifier.width(70.dp), textAlign = TextAlign.Center)
                        StepperButton(Icons.Filled.Add, settings.reminderHour < 23) { update { it.copy(reminderHour = it.reminderHour + 1) } }
                    }
                    ToggleRow("桌面角标", settings.appBadgeEnabled, { v -> update { it.copy(appBadgeEnabled = v) } }, detail = "iOS 端为 App Icon 角标；Android 端仅保存设置")
                }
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
                    Text("Key 仅保存在本机 DataStore（iOS 端存 Keychain；Android 端无同等安全存储，见 MIGRATION_NOTES.md）。", style = AppType.caption, color = palette.secondaryText, modifier = Modifier.padding(top = 4.dp))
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
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar("在线词典", onBack = { nav.back() })
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp)) {
            item {
                SectionCard {
                    Text("单词详情页会按顺序显示已启用的词典入口，点击后跳转系统浏览器查询。", style = AppType.footnote, color = palette.secondaryText)
                    settings.dictionaries.forEach { dict ->
                        ToggleRow(dict.name, dict.enabled, { enabled ->
                            vm.store.updateSettings { s -> s.copy(dictionaries = s.dictionaries.map { if (it.id == dict.id) it.copy(enabled = enabled) else it }) }
                        }, detail = dict.url)
                    }
                }
                Row(Modifier.padding(top = 12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    SelectChip("恢复默认词典", false) {
                        vm.store.updateSettings { it.copy(dictionaries = com.nihonlist.app.data.prefs.AppSettings.DEFAULT_DICTIONARIES) }
                        vm.store.showToast("已恢复默认词典")
                    }
                }
            }
        }
    }
}

/** 备份与重置（对应 iOS Views/DataSettingsView.swift）。 */
@Composable
fun DataSettingsScreen(vm: AppViewModel, nav: NavController) {
    val state by vm.state.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var confirmReset by rememberSaveable { mutableStateOf(false) }
    var confirmWipe by rememberSaveable { mutableStateOf(false) }
    var showImport by rememberSaveable { mutableStateOf(false) }
    var importText by remember { mutableStateOf("") }

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar("备份与重置", onBack = { nav.back() })
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp)) {
            item {
                SectionCard {
                    Text("数据概览", style = AppType.headline)
                    Text("单词计划 ${state.wordPlans.size} 个 · 语法计划 ${state.grammarPlans.size} 个 · 学习记录 ${state.studyLog.size} 天 · 笔记 ${state.notes.size} 条", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 6.dp))
                    if (settings_autoBackupNote()) Text("iOS 端支持 iCloud / WebDAV 自动备份与同步；Android 端未实现云同步，仅提供手动导出 / 导入（格式与 iOS BackupArchive 兼容）。", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 8.dp))
                }
                SectionCard(Modifier.padding(top = 12.dp)) {
                    Text("备份", style = AppType.headline)
                    Row(Modifier.padding(top = 10.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        SelectChip("导出备份到剪贴板", false) {
                            val json = BackupManager.export(vm.store)
                            val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                            cm.setPrimaryClip(ClipData.newPlainText("NihonList Backup", json))
                            vm.store.showToast("备份已复制到剪贴板（${json.length} 字符）")
                        }
                        SelectChip("导入备份", false) { importText = ""; showImport = true }
                    }
                    SelectChip("从剪贴板导入", false) {
                        val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                        val text = cm.primaryClip?.getItemAt(0)?.coerceToText(context)?.toString().orEmpty()
                        if (text.isBlank()) vm.store.showToast("剪贴板为空")
                        else {
                            importText = text; showImport = true
                        }
                    }
                    Text("兼容 iOS 备份格式（含 2001 参考日期与设置快照）。", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 8.dp))
                }
                SectionCard(Modifier.padding(top = 12.dp)) {
                    Text("重置", style = AppType.headline)
                    Row(Modifier.padding(top = 10.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        SelectChip("重置全部设置", false) { confirmReset = true }
                        SelectChip("清空全部学习数据", false) { confirmWipe = true }
                    }
                }
            }
        }
    }

    if (confirmReset) {
        AlertDialog(
            onDismissRequest = { confirmReset = false }, containerColor = palette.card,
            title = { Text("重置全部设置", style = AppType.headline) },
            text = { Text("将把显示模式、点击行为、AI 设置、听写参数等恢复为默认值，不影响学习进度。", style = AppType.subheadline) },
            confirmButton = { TextButton(onClick = { scope.launch { vm.store.resetSettings(); vm.store.showToast("已重置全部设置") }; confirmReset = false }) { Text("重置", color = palette.wrong) } },
            dismissButton = { TextButton(onClick = { confirmReset = false }) { Text("取消", color = palette.secondaryText) } },
        )
    }
    if (confirmWipe) {
        AlertDialog(
            onDismissRequest = { confirmWipe = false }, containerColor = palette.card,
            title = { Text("清空全部学习数据", style = AppType.headline) },
            text = { Text("将清空词状态、学习计划、打卡记录、测验统计、错题本、笔记、AI 缓存、真题记录，并恢复默认设置。此操作不可撤销。", style = AppType.subheadline) },
            confirmButton = { TextButton(onClick = { scope.launch { vm.store.resetAllData(); confirmWipe = false; nav.resetTo(Routes.SETUP) } }) { Text("清空", color = palette.wrong) } },
            dismissButton = { TextButton(onClick = { confirmWipe = false }) { Text("取消", color = palette.secondaryText) } },
        )
    }
    if (showImport) {
        AlertDialog(
            onDismissRequest = { showImport = false }, containerColor = palette.card,
            title = { Text("导入备份", style = AppType.headline) },
            text = {
                Column {
                    Text("粘贴 iOS / Android 导出的备份 JSON，将覆盖当前全部学习数据与设置。", style = AppType.footnote, color = palette.secondaryText)
                    OutlinedTextField(value = importText, onValueChange = { importText = it }, minLines = 5, modifier = Modifier.fillMaxWidth().padding(top = 8.dp))
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    val text = importText
                    showImport = false
                    if (text.isBlank()) return@TextButton
                    scope.launch {
                        runCatching { BackupManager.import(text, vm.store, vm.prefs) }
                            .onSuccess { vm.store.showToast("导入成功"); nav.resetTo(Routes.HOME) }
                            .onFailure { vm.store.showToast("导入失败：${it.message ?: "格式不正确"}") }
                    }
                }) { Text("导入", color = palette.accent) }
            },
            dismissButton = { TextButton(onClick = { showImport = false }) { Text("取消", color = palette.secondaryText) } },
        )
    }
}

private fun settings_autoBackupNote(): Boolean = true

/** 关于（对应 iOS Views/AboutView.swift）。 */
@Composable
fun AboutScreen(vm: AppViewModel, nav: NavController) {
    val palette = LocalPalette.current
    val context = LocalContext.current
    LazyColumn(Modifier.fillMaxSize().statusBarsPadding(), contentPadding = PaddingValues(16.dp)) {
        item {
            SubPageBar("关于", onBack = { nav.back() })
            Column(Modifier.fillMaxWidth().padding(top = 10.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Box(Modifier.size(72.dp).clip(RoundedCornerShape(18.dp)).background(palette.accent.copy(alpha = 0.14f)), contentAlignment = Alignment.Center) {
                    Text("日", fontSize = 34.sp, fontWeight = FontWeight.Bold, color = palette.accent)
                }
                Text("NihonList", style = AppType.title, modifier = Modifier.padding(top = 8.dp))
                Text("日本語を、毎日の習慣に。", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 2.dp))
                Text("版本 1.0.0（Android · Kotlin + Jetpack Compose 原生迁移）", style = AppType.caption, color = palette.tertiaryText, modifier = Modifier.padding(top = 4.dp))
            }
        }
        item {
            SectionCard(Modifier.padding(top = 14.dp)) {
                Text("NihonList", style = AppType.headline)
                Text("一款 JLPT 单词、语法与真题学习应用：按艾宾浩斯间隔安排复习词单，支持记单词 / 记语法 / 检索、生词本、语法本、错题本、笔记、听写模式、拼词模式、测验、学习统计与备份。", style = AppType.subheadline, modifier = Modifier.padding(top = 6.dp))
                Text("本 Android 版由 iOS 版 NihonList（SwiftUI）1:1 迁移而来，界面与交互沿用 iOS 设计；液态玻璃效果使用 Mochi Compose 实现。", style = AppType.subheadline, modifier = Modifier.padding(top = 6.dp))
            }
        }
        item {
            SectionCard(Modifier.padding(top = 12.dp)) {
                Text("开源许可与数据声明", style = AppType.headline)
                Text("词库数据来自公开的 JLPT 学习资料（日本語能力試験出題基準・公开词书整理），仅供学习交流使用。界面中使用的开源组件：Jetpack Compose、Room、DataStore、Navigation Compose（Apache-2.0）、Mochi Compose（MIT）、OpenCC 词表（Apache-2.0）。", style = AppType.subheadline, modifier = Modifier.padding(top = 6.dp))
                Text("原文 THIRD_PARTY_NOTICES 见：", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 6.dp))
                Text("github.com/cayww/NihonList · THIRD_PARTY_NOTICES", style = AppType.footnote, color = palette.accent, modifier = Modifier.padding(top = 2.dp).clickable {
                    runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://github.com/cayww/NihonList"))) }
                })
            }
        }
        item {
            SectionCard(Modifier.padding(top = 12.dp, bottom = 24.dp)) {
                Text("联系与反馈", style = AppType.headline)
                Text("如有问题或建议，欢迎在 GitHub 仓库提交 Issue。", style = AppType.subheadline, modifier = Modifier.padding(top = 6.dp))
            }
        }
    }
}

// ---------------------------------------------------------------------------
// 五十音图（对应 iOS Views/KanaTableView.swift）
// ---------------------------------------------------------------------------

private data class KanaCell(val char: String, val romaji: String, val asset: String)

private val KANA_SEION: List<List<Pair<String, String>?>> = listOf(
    listOf("あ" to "a", "い" to "i", "う" to "u", "え" to "e", "お" to "o"),
    listOf("か" to "ka", "き" to "ki", "く" to "ku", "け" to "ke", "こ" to "ko"),
    listOf("さ" to "sa", "し" to "shi", "す" to "su", "せ" to "se", "そ" to "so"),
    listOf("た" to "ta", "ち" to "chi", "つ" to "tsu", "て" to "te", "と" to "to"),
    listOf("な" to "na", "に" to "ni", "ぬ" to "nu", "ね" to "ne", "の" to "no"),
    listOf("は" to "ha", "ひ" to "hi", "ふ" to "fu", "へ" to "he", "ほ" to "ho"),
    listOf("ま" to "ma", "み" to "mi", "む" to "mu", "め" to "me", "も" to "mo"),
    listOf("や" to "ya", null, "ゆ" to "yu", null, "よ" to "yo"),
    listOf("ら" to "ra", "り" to "ri", "る" to "ru", "れ" to "re", "ろ" to "ro"),
    listOf("わ" to "wa", null, null, null, "を" to "wo"),
    listOf("ん" to "n", null, null, null, null),
)

private val KANA_DAKUON: List<List<Pair<String, String>>> = listOf(
    listOf("が" to "ga", "ぎ" to "gi", "ぐ" to "gu", "げ" to "ge", "ご" to "go"),
    listOf("ざ" to "za", "じ" to "ji", "ず" to "zu", "ぜ" to "ze", "ぞ" to "zo"),
    listOf("だ" to "da", "ぢ" to "di", "づ" to "du", "で" to "de", "ど" to "do"),
    listOf("ば" to "ba", "び" to "bi", "ぶ" to "bu", "べ" to "be", "ぼ" to "bo"),
    listOf("ぱ" to "pa", "ぴ" to "pi", "ぷ" to "pu", "ぺ" to "pe", "ぽ" to "po"),
)

private val KANA_YOON: List<List<KanaCell?>> = listOf(
    listOf(KanaCell("きゃ", "kya", "kya"), KanaCell("きゅ", "kyu", "kyu"), KanaCell("きょ", "kyo", "kyo"), null),
    listOf(KanaCell("しゃ", "sha", "sya"), KanaCell("しゅ", "shu", "syu"), KanaCell("しょ", "sho", "syo"), null),
    listOf(KanaCell("ちゃ", "cha", "cya"), KanaCell("ちゅ", "chu", "cyu"), KanaCell("ちょ", "cho", "cyo"), null),
    listOf(KanaCell("にゃ", "nya", "nya"), KanaCell("にゅ", "nyu", "nyu"), KanaCell("にょ", "nyo", "nyo"), null),
    listOf(KanaCell("ひゃ", "hya", "hya"), KanaCell("ひゅ", "hyu", "hyu"), KanaCell("ひょ", "hyo", "hyo"), null),
    listOf(KanaCell("みゃ", "mya", "mya"), KanaCell("みゅ", "myu", "myu"), KanaCell("みょ", "myo", "myo"), null),
    listOf(KanaCell("りゃ", "rya", "rya"), KanaCell("りゅ", "ryu", "ryu"), KanaCell("りょ", "ryo", "ryo"), null),
    listOf(KanaCell("ぎゃ", "gya", "gya"), KanaCell("ぎゅ", "gyu", "gyu"), KanaCell("ぎょ", "gyo", "gyo"), null),
    listOf(KanaCell("じゃ", "ja", "zya"), KanaCell("じゅ", "ju", "zyu"), KanaCell("じょ", "jo", "zyo"), null),
    listOf(KanaCell("びゃ", "bya", "bya"), KanaCell("びゅ", "byu", "byu"), KanaCell("びょ", "byo", "byo"), null),
    listOf(KanaCell("ぴゃ", "pya", "pya"), KanaCell("ぴゅ", "pyu", "pyu"), KanaCell("ぴょ", "pyo", "pyo"), null),
)

/** 五十音图：清音 / 浊音 / 拗音，点按播放 kana mp3（assets/kana/kana-*.mp3）。 */
@Composable
fun KanaScreen(vm: AppViewModel, nav: NavController) {
    val palette = LocalPalette.current
    val context = LocalContext.current
    var tab by rememberSaveable { mutableStateOf("seion") }
    val play: (String) -> Unit = { asset ->
        runCatching { vm.speech.playAsset(context, "kana/kana-$asset.mp3") }.onFailure { vm.store.showToast("无法播放发音") }
    }
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar("五十音图", onBack = { nav.back(); vm.speech.stopAsset() })
        Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            SelectChip("清音", tab == "seion") { tab = "seion" }
            SelectChip("浊音/半浊音", tab == "dakuon") { tab = "dakuon" }
            SelectChip("拗音", tab == "yoon") { tab = "yoon" }
        }
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 6.dp)) {
            when (tab) {
                "seion" -> items(KANA_SEION) { row ->
                    Row(Modifier.fillMaxWidth().padding(vertical = 3.dp)) {
                        row.forEach { pair ->
                            if (pair == null) Box(Modifier.weight(1f).height(56.dp))
                            else KanaTile(pair.first, pair.second, Modifier.weight(1f)) { play(pair.second) }
                        }
                    }
                }
                "dakuon" -> items(KANA_DAKUON) { row ->
                    Row(Modifier.fillMaxWidth().padding(vertical = 3.dp)) {
                        row.forEach { (ch, romaji) -> KanaTile(ch, romaji, Modifier.weight(1f)) { play(romaji) } }
                    }
                }
                else -> items(KANA_YOON) { row ->
                    Row(Modifier.fillMaxWidth().padding(vertical = 3.dp)) {
                        row.forEach { cell ->
                            if (cell == null) Box(Modifier.weight(1f).height(56.dp))
                            else KanaTile(cell.char, cell.romaji, Modifier.weight(1f)) { play(cell.asset) }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun KanaTile(kana: String, romaji: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val palette = LocalPalette.current
    Column(
        modifier.padding(horizontal = 3.dp).height(56.dp).clip(RoundedCornerShape(10.dp)).background(palette.card).clickable(onClick = onClick),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
    ) {
        Text(kana, fontSize = 22.sp, fontWeight = FontWeight.Medium)
        Text(romaji, fontSize = 11.sp, color = palette.secondaryText)
    }
}
