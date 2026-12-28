package com.nihonlist.app.ui.screens

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.FileDownload
import androidx.compose.material.icons.filled.FileUpload
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.nihonlist.app.AppViewModel
import com.nihonlist.app.data.importer.BackupManager
import com.nihonlist.app.ui.components.InsetDivider
import com.nihonlist.app.ui.components.ScreenBackground
import com.nihonlist.app.ui.components.SubPageBar
import com.nihonlist.app.ui.components.ToggleRow
import com.nihonlist.app.ui.nav.Routes
import com.nihonlist.app.ui.nav.back
import com.nihonlist.app.ui.nav.resetTo
import com.nihonlist.app.ui.theme.AppType
import com.nihonlist.app.ui.theme.LocalPalette
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** 备份与重置（对应 iOS Views/DataSettingsView.swift）：导出 / 导入数据备份、自动备份到「文件」、重置全部数据。 */
@Composable
fun DataSettingsScreen(vm: AppViewModel, nav: NavController) {
    val context = LocalContext.current
    val palette = LocalPalette.current
    val scope = rememberCoroutineScope()
    val settings by vm.settings.collectAsStateWithLifecycle()
    var message by remember { mutableStateOf<String?>(null) }
    var confirmImport by remember { mutableStateOf<String?>(null) }
    var confirmReset by remember { mutableStateOf(false) }

    val exportLauncher = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            val text = withContext(Dispatchers.IO) { BackupManager.export(vm.store) }
            val ok = withContext(Dispatchers.IO) { runCatching { context.contentResolver.openOutputStream(uri)?.use { it.write(text.toByteArray(Charsets.UTF_8)) } }.isSuccess }
            message = if (ok) "备份已导出。" else "导出失败：无法写入所选文件。"
        }
    }
    val importLauncher = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        scope.launch {
            val text = withContext(Dispatchers.IO) { runCatching { context.contentResolver.openInputStream(uri)?.bufferedReader(Charsets.UTF_8)?.use { it.readText() } }.getOrNull() }
            if (text == null) message = "无法读取所选文件。" else confirmImport = text
        }
    }

    ScreenBackground {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            SubPageBar("备份与重置", onBack = { nav.back() })
            LazyColumn(Modifier.fillMaxSize().navigationBarsPadding(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(18.dp)) {
                item {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text("数据备份", style = AppType.footnote.copy(fontWeight = FontWeight.Medium), color = palette.secondaryText, modifier = Modifier.padding(horizontal = 4.dp))
                        Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(palette.card)) {
                            ActionRow(Icons.Filled.FileUpload, "导出数据备份", palette.accent) {
                                val name = "NihonList-backup-" + SimpleDateFormat("yyyyMMdd-HHmm", Locale.US).format(Date())
                                exportLauncher.launch(name)
                            }
                            InsetDivider(startPadding = 52.dp)
                            ActionRow(Icons.Filled.FileDownload, "导入数据备份", palette.accent) {
                                importLauncher.launch(arrayOf("application/json", "text/plain", "*/*"))
                            }
                        }
                    }
                }
                item {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text("自动备份", style = AppType.footnote.copy(fontWeight = FontWeight.Medium), color = palette.secondaryText, modifier = Modifier.padding(horizontal = 4.dp))
                        Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(palette.card)) {
                            ToggleRow("自动备份到「文件」", settings.autoBackupEnabled, { enabled ->
                                vm.store.updateSettings { it.copy(autoBackupEnabled = enabled) }
                                if (enabled) scope.launch { com.nihonlist.app.util.AutoBackup.backupIfNeeded(context, vm.store, true, force = true) }
                            })
                        }
                    }
                }
                item {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text("重置", style = AppType.footnote.copy(fontWeight = FontWeight.Medium), color = palette.secondaryText, modifier = Modifier.padding(horizontal = 4.dp))
                        Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(palette.card)) {
                            ActionRow(null, "重置全部数据", Color(0xFFE53935)) { confirmReset = true }
                        }
                    }
                }
            }
        }
    }

    if (confirmReset) {
        AlertDialog(
            onDismissRequest = { confirmReset = false },
            title = { Text("重置全部数据？") },
            text = { Text("所有词库的学习计划、打卡记录、考试记录、练习作答、学习统计、生词本、手动添加的单词与设置都会被清空，且无法恢复。") },
            confirmButton = {
                Text("重置全部数据", color = Color(0xFFE53935), fontWeight = FontWeight.Medium,
                    modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable {
                        confirmReset = false
                        scope.launch {
                            runCatching { vm.store.resetAllData() }.onFailure { message = "重置失败：${it.message}" }
                        }
                    }.padding(8.dp))
            },
            dismissButton = { Text("取消", modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { confirmReset = false }.padding(8.dp)) },
        )
    }
    if (confirmReset == false && false) { /* placeholder to keep structure clear */ }

    confirmImport?.let { text ->
        AlertDialog(
            onDismissRequest = { confirmImport = null },
            title = { Text("导入备份并覆盖当前数据？") },
            text = { Text("当前的全部学习数据、练习作答与设置将被备份文件中的内容替换。") },
            confirmButton = {
                Text("导入并覆盖", color = Color(0xFFE53935), fontWeight = FontWeight.Medium,
                    modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable {
                        confirmImport = null
                        scope.launch {
                            runCatching { BackupManager.import(text, vm.store, vm.prefs) }
                                .onSuccess { message = "导入成功，已恢复全部数据。" }
                                .onFailure { message = "该文件不是有效的备份文件。" }
                        }
                    }.padding(8.dp))
            },
            dismissButton = { Text("取消", modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { confirmImport = null }.padding(8.dp)) },
        )
    }

    message?.let { msg ->
        AlertDialog(
            onDismissRequest = { message = null },
            title = { Text("数据备份") },
            text = { Text(msg) },
            confirmButton = { Text("好", color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { message = null }.padding(8.dp)) },
        )
    }
}

@Composable
private fun ActionRow(icon: androidx.compose.ui.graphics.vector.ImageVector?, title: String, tint: Color, onClick: () -> Unit) {
    val palette = LocalPalette.current
    Row(Modifier.fillMaxWidth().clickable { onClick() }.padding(horizontal = 14.dp, vertical = 13.dp), verticalAlignment = Alignment.CenterVertically) {
        if (icon != null) {
            Icon(icon, contentDescription = null, tint = tint, modifier = Modifier.size(22.dp))
            Spacer(Modifier.width(16.dp))
        }
        Text(title, fontSize = 16.sp, color = tint, fontWeight = if (tint == palette.accent) FontWeight.Normal else FontWeight.Normal)
    }
}
