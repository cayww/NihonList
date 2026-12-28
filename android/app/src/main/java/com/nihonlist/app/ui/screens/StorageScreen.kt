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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowDownward
import androidx.compose.material.icons.filled.PictureAsPdf
import androidx.compose.material.icons.filled.Description
import androidx.compose.material.icons.filled.GraphicEq
import androidx.compose.material.icons.filled.Headphones
import androidx.compose.material.icons.filled.Image
import androidx.compose.material.icons.filled.VolumeUp
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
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
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.nihonlist.app.AppViewModel
import com.nihonlist.app.data.ExamAudioCache
import com.nihonlist.app.data.ExamClipCache
import com.nihonlist.app.data.ExamClipStore
import com.nihonlist.app.data.ExamIndexEntry
import com.nihonlist.app.data.ExamPaperCache
import com.nihonlist.app.data.ExamPictureStore
import com.nihonlist.app.data.ExamStore
import com.nihonlist.app.data.VocabLibrary
import com.nihonlist.app.ui.components.DividerLine
import com.nihonlist.app.ui.components.ScreenBackground
import com.nihonlist.app.ui.components.SelectChip
import com.nihonlist.app.ui.components.SubPageBar
import com.nihonlist.app.ui.nav.back
import com.nihonlist.app.ui.theme.AppType
import com.nihonlist.app.ui.theme.LocalPalette
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.util.Locale

private data class StorageConfirm(val title: String, val message: String, val label: String, val destructive: Boolean, val onConfirm: () -> Unit)

private fun storageByteText(bytes: Long): String {
    if (bytes <= 0) return "0 B"
    val kb = bytes / 1024.0
    val mb = kb / 1024.0
    val gb = mb / 1024.0
    return when {
        gb >= 1 -> String.format(Locale.US, "%.2f GB", gb)
        mb >= 1 -> String.format(Locale.US, "%.1f MB", mb)
        kb >= 1 -> String.format(Locale.US, "%.0f KB", kb)
        else -> "$bytes B"
    }
}

private fun approxSizeText(bytes: Long): String {
    if (bytes <= 0) return "大小未知"
    val mb = bytes / 1048576.0
    if (mb >= 1024) return String.format(Locale.US, "约 %.1f GB", mb / 1024)
    if (mb >= 10) return String.format(Locale.US, "约 %.0f MB", mb)
    if (mb >= 1) return String.format(Locale.US, "约 %.1f MB", mb)
    return "约 ${bytes / 1024} KB"
}

/** 存储空间（对应 iOS Views/StorageSettingsView.swift）：预下载、已缓存占用与删除。 */
@Composable
fun StorageScreen(vm: AppViewModel, nav: NavController) {
    val context = LocalContext.current
    val palette = LocalPalette.current
    val settings by vm.settings.collectAsStateWithLifecycle()
    val wordBulk by vm.wordAudio.bulk.collectAsState()
    val wordStats by vm.wordAudio.stats.collectAsState()
    val exBulk by vm.exampleAudio.bulk.collectAsState()
    val exStats by vm.exampleAudio.stats.collectAsState()

    val paperCache = remember { ExamPaperCache(context) }
    val paperState by paperCache.state.collectAsState()
    val audioCache = remember { ExamAudioCache(context) }
    val audioBytes by audioCache.cachedBytes.collectAsState()
    val audioBatch by audioCache.batch.collectAsState()
    val clipCache = remember { ExamClipCache(context) }
    val clipBytes by clipCache.cachedBytes.collectAsState()
    val clipBatch by clipCache.batch.collectAsState()
    val pictureStore = remember { ExamPictureStore(context) }
    val pictureBytes by pictureStore.cachedBytes.collectAsState()

    var level by rememberSaveable { mutableStateOf("N1") }
    var confirm by remember { mutableStateOf<StorageConfirm?>(null) }
    var statTick by remember { mutableStateOf(0) }
    var sampleBytes by remember { mutableStateOf<Map<VocabLibrary, Long>>(emptyMap()) }
    var wordTotal by remember { mutableStateOf<Map<VocabLibrary, Int>>(emptyMap()) }

    val examData by produceState<Pair<List<ExamIndexEntry>, Map<String, Pair<String, Long>>>>(emptyList<ExamIndexEntry>() to emptyMap(), level) {
        value = withContext(Dispatchers.IO) {
            val store = ExamStore(context)
            val list = store.exams(level).filter { !it.examID.isNullOrEmpty() }
            val info = HashMap<String, Pair<String, Long>>()
            list.forEach { e -> store.audio(e)?.let { info[e.examID!!] = it.url to (it.bytes?.toLong() ?: 0L) } }
            list to info
        }
    }
    val clipData by produceState<Map<String, Pair<String, Long>>>(emptyMap(), level) {
        value = withContext(Dispatchers.IO) {
            val cs = ExamClipStore(context)
            val store = ExamStore(context)
            val out = HashMap<String, Pair<String, Long>>()
            store.exams(level).filter { !it.examID.isNullOrEmpty() }.forEach { e ->
                cs.clip(e)?.let { c -> out[c.examID ?: e.examID!!] = c.url to c.bytes.toLong() }
            }
            out
        }
    }

    LaunchedEffect(Unit) {
        paperCache.refresh()
        vm.exampleAudio.refreshStats()
        pictureStore.refresh()
        vm.wordAudio.refreshStats()
        audioCache.refresh()
        clipCache.refresh()
        withContext(Dispatchers.IO) {
            val libs = VocabLibrary.entries
            val totals = HashMap<VocabLibrary, Int>()
            val samples = HashMap<VocabLibrary, Long>()
            libs.forEach { lib ->
                val words = vm.content.vocab(lib).words
                totals[lib] = words.size
                var sum = 0L; var n = 0
                words.take(60).forEach { w ->
                    if (n >= 6) return@forEach
                    val f = vm.wordAudio.cachedFile(w.id, lib)
                    if (f != null) { sum += f.length(); n++ }
                }
                if (n > 0) samples[lib] = sum / n
            }
            wordTotal = totals
            sampleBytes = samples
        }
    }

    val statsTickLocal = statTick
    val wordIds: (VocabLibrary) -> List<String> = { lib -> vm.content.vocab(lib).words.map { it.id } }

    ScreenBackground {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            SubPageBar("存储空间", onBack = { nav.back() })
            LazyColumn(Modifier.fillMaxSize().navigationBarsPadding(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(18.dp)) {
                // 顶部：已下载资源合计
                item {
                    val total = wordStats.bytes + exStats.bytes + paperState.cachedBytes + audioBytes + clipBytes + pictureBytes
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        CardBox {
                            StorageRow(icon = Icons.Filled.ArrowDownward, title = "已下载资源", value = storageByteText(total))
                        }
                        Text("未预下载也可正常学习，使用时会自动按需下载并缓存。", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(horizontal = 4.dp))
                    }
                }

                // 词库发音
                item {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        SectionTitle("词库发音")
                        CardBox {
                            VocabLibrary.entries.forEachIndexed { i, lib ->
                                val total = wordTotal[lib] ?: 0
                                val cached = remember(statTick, statsTickLocal) { vm.wordAudio.cachedCount(lib) }
                                statTick
                                VocabAudioRow(vm, lib, total, wordBulk, onDownload = {
                                    val ids = wordIds(lib)
                                    confirm = StorageConfirm(
                                        title = "下载${if (lib == VocabLibrary.STANDARD) "标准词" else "扩展词"}发音？",
                                        message = "共 ${ids.size} 个${if (lib == VocabLibrary.STANDARD) "标准词" else "扩展词"}发音，建议使用 Wi-Fi。",
                                        label = "下载", destructive = false,
                                    ) { vm.wordAudio.downloadAll(ids, lib) }
                                }, onCancel = { vm.wordAudio.cancelDownloadAll() }, onClear = {
                                    confirm = StorageConfirm(
                                        title = "删除${if (lib == VocabLibrary.STANDARD) "标准词" else "扩展词"}发音缓存？",
                                        message = "删除后不影响学习计划与记录；再次用到时会自动按需重新下载。",
                                        label = "删除", destructive = true,
                                    ) { vm.wordAudio.clearCache(lib); statTick++ }
                                })
                                if (i == 0) DividerLine(Modifier.padding(start = 52.dp))
                            }
                        }
                    }
                }

                // 例句发音
                item {
                    val total = vm.exampleAudio.exampleTotalCount
                    val cached = exStats.count
                    val active = exBulk.active && exBulk.kind == com.nihonlist.app.util.ExampleKind.EXAMPLES
                    val packageBytes = total.toLong() * 39_000
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        SectionTitle("例句发音")
                        CardBox {
                            BulkAudioRow(
                                icon = Icons.Filled.VolumeUp, title = "例句发音", total = total, cached = cached,
                                detailIdle = "单词例句 · 已下载 $cached / $total 个",
                                sizeText = approxSizeText(packageBytes),
                                active = active, cancelling = exBulk.cancelling,
                                completed = exBulk.completed, bulkTotal = exBulk.total, downloadEnabled = total > 0 && cached < total && exBulk.kind == null,
                                onDownload = {
                                    confirm = StorageConfirm("下载例句发音？", "共 $total 个例句发音，${approxSizeText(packageBytes)}，建议使用 Wi-Fi。", "下载", false) {
                                        vm.exampleAudio.downloadAll(com.nihonlist.app.util.ExampleKind.EXAMPLES, total)
                                    }
                                },
                                onCancel = { vm.exampleAudio.cancelDownload() },
                            )
                        }
                    }
                }

                // 语法发音
                item {
                    val total = vm.exampleAudio.grammarTotalCount
                    statTick
                    val grammarCachedNow = vm.exampleAudio.grammarCachedCount()
                    val active = exBulk.active && exBulk.kind == com.nihonlist.app.util.ExampleKind.GRAMMAR
                    val packageBytes = total.toLong() * 40_000
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        SectionTitle("语法发音")
                        CardBox {
                            BulkAudioRow(
                                icon = Icons.Filled.VolumeUp, title = "语法发音", total = total,
                                cached = grammarCachedNow,
                                detailIdle = "句型与例句 · 已下载 $grammarCachedNow / $total 个",
                                sizeText = approxSizeText(packageBytes),
                                active = active, cancelling = exBulk.cancelling,
                                completed = exBulk.completed, bulkTotal = exBulk.total, downloadEnabled = total > 0 && exBulk.kind == null,
                                onDownload = {
                                    confirm = StorageConfirm("下载语法发音？", "共 $total 个语法发音，${approxSizeText(packageBytes)}，建议使用 Wi-Fi。", "下载", false) {
                                        vm.exampleAudio.downloadAll(com.nihonlist.app.util.ExampleKind.GRAMMAR, total)
                                    }
                                },
                                onCancel = { vm.exampleAudio.cancelDownload() },
                            )
                        }
                    }
                }

                // 真题资源
                item {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        SectionTitle("真题资源")
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            listOf("N5", "N4", "N3", "N2", "N1").forEach { l -> SelectChip(l, l == level, Modifier.weight(1f)) { level = l } }
                        }
                    }
                }
                item {
                    val exams = examData.first
                    val audioItems = examData.second
                    val clips = clipData
                    CardBox {
                        // 真题试卷
                        val cachedPapers = exams.count { paperCache.hasLocal(it.examID!!) }
                        val paperActive = paperState.batchActive && paperState.batchID == "paper-$level"
                        val paperIds = exams.map { it.examID!! }
                        StorageRow(
                            icon = Icons.Filled.Description, title = "真题试卷",
                            detail = if (paperActive) "正在下载 ${minOf(paperState.batchDone + 1, paperState.batchTotal)} / ${paperState.batchTotal} 套" else "$level · 已缓存 $cachedPapers / ${exams.size} 套",
                            value = if (paperActive) null else approxSizeText(exams.size.toLong() * 280_000),
                            trailing = {
                                if (paperActive) {
                                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                        LinearProgressIndicator(progress = { if (paperState.batchTotal > 0) paperState.batchDone.toFloat() / paperState.batchTotal else 0f }, modifier = Modifier.width(56.dp).height(4.dp), color = palette.accent, trackColor = palette.softFill)
                                        ActionText("取消") { paperCache.cancelBatch() }
                                    }
                                } else if (exams.isNotEmpty() && cachedPapers == exams.size) {
                                    ActionText("删除", destructive = true) {
                                        confirm = StorageConfirm("删除 $level 试卷缓存？", "将删除已下载的 ${paperIds.size} 套 $level 真题试卷，不影响其他级别与学习记录；再次用到时可重新下载。", "删除", true) {
                                            paperCache.remove(paperIds)
                                        }
                                    }
                                } else {
                                    ActionText("下载", enabled = exams.isNotEmpty()) {
                                        paperCache.startBatch("paper-$level", exams)
                                    }
                                }
                            },
                        )
                        DividerLine(Modifier.padding(start = 52.dp))
                        // 整套听力
                        val audioIds = audioItems.keys.toList()
                        val audioCached = audioIds.count { audioCache.hasLocal(it) }
                        val audioActive = audioBatch.active && audioBatch.batchID == "audio-$level"
                        val sumAudio = audioItems.values.sumOf { it.second }
                        val audioPkg = if (sumAudio > 0) sumAudio else audioIds.size * 20_000_000L
                        StorageRow(
                            icon = Icons.Filled.Headphones, title = "整套听力",
                            detail = if (audioActive) "正在下载 ${minOf(audioBatch.batchDone + 1, audioBatch.batchTotal)} / ${audioBatch.batchTotal} 套" else "$level · 已缓存 $audioCached / ${audioIds.size} 套",
                            value = if (audioActive) null else approxSizeText(audioPkg),
                            trailing = {
                                if (audioActive) {
                                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                        LinearProgressIndicator(progress = { audioBatch.progress }, modifier = Modifier.width(56.dp).height(4.dp), color = palette.accent, trackColor = palette.softFill)
                                        ActionText("取消") { audioCache.cancelBatch() }
                                    }
                                } else if (audioIds.isNotEmpty() && audioCached == audioIds.size) {
                                    ActionText("删除", destructive = true) {
                                        confirm = StorageConfirm("删除 $level 整套听力缓存？", "将删除已下载的 ${audioIds.size} 套 $level 整套听力，不影响其他级别与学习记录；再次用到时可重新下载。", "删除", true) {
                                            audioCache.remove(audioIds)
                                        }
                                    }
                                } else {
                                    ActionText("下载", enabled = audioItems.isNotEmpty()) {
                                        audioCache.startBatch("audio-$level", audioItems.entries.map { it.key to it.value.first })
                                    }
                                }
                            },
                        )
                        DividerLine(Modifier.padding(start = 52.dp))
                        // 逐题听力片段
                        val clipKeys = clips.keys.toList()
                        val clipCached = clipKeys.count { clipCache.hasLocal(it) }
                        val clipActive = clipBatch.active && clipBatch.batchID == "clip-$level"
                        val sumClip = clips.values.sumOf { it.second }
                        val clipPkg = if (sumClip > 0) sumClip else clipKeys.size * 18_000_000L
                        StorageRow(
                            icon = Icons.Filled.GraphicEq, title = "逐题听力片段",
                            detail = if (clipActive) "正在下载 ${minOf(clipBatch.batchDone + 1, clipBatch.batchTotal)} / ${clipBatch.batchTotal} 套" else "$level · 已缓存 $clipCached / ${clipKeys.size} 套",
                            value = if (clipActive) null else approxSizeText(clipPkg),
                            trailing = {
                                if (clipActive) {
                                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                        LinearProgressIndicator(progress = { clipBatch.progress }, modifier = Modifier.width(56.dp).height(4.dp), color = palette.accent, trackColor = palette.softFill)
                                        ActionText("取消") { clipCache.cancelBatch() }
                                    }
                                } else if (clipKeys.isNotEmpty() && clipCached == clipKeys.size) {
                                    ActionText("删除", destructive = true) {
                                        confirm = StorageConfirm("删除 $level 逐题听力片段缓存？", "将删除已下载的 ${clipKeys.size} 套 $level 逐题听力片段，不影响其他级别与学习记录；再次用到时可重新下载。", "删除", true) {
                                            clipCache.remove(clipKeys)
                                        }
                                    }
                                } else {
                                    ActionText("下载", enabled = clips.isNotEmpty()) {
                                        clipCache.startBatch("clip-$level", clips.entries.map { it.key to it.value.first })
                                    }
                                }
                            },
                        )
                    }
                }

                // 已缓存
                item {
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        SectionTitle("已缓存")
                        statTick
                        val grammarCount = remember(exStats, statTick) { vm.exampleAudio.grammarCachedCount() }
                        val grammarByte = remember(exStats, statTick) { vm.exampleAudio.grammarBytes() }
                        CardBox {
                            val rows = buildList<Triple<ImageVector, String, Pair<String, (() -> Unit)?>>> {
                                add(Triple(Icons.Filled.VolumeUp, "标准词发音", byteOf(vm.wordAudio, VocabLibrary.STANDARD, statTick) to {
                                    confirm = StorageConfirm("删除标准词发音缓存？", "删除后不影响学习计划与记录；再次用到时会自动按需重新下载。", "删除", true) { vm.wordAudio.clearCache(VocabLibrary.STANDARD); statTick++ }
                                }))
                                add(Triple(Icons.Filled.VolumeUp, "扩展词发音", byteOf(vm.wordAudio, VocabLibrary.EXTENDED, statTick) to {
                                    confirm = StorageConfirm("删除扩展词发音缓存？", "删除后不影响学习计划与记录；再次用到时会自动按需重新下载。", "删除", true) { vm.wordAudio.clearCache(VocabLibrary.EXTENDED); statTick++ }
                                }))
                                add(Triple(Icons.Filled.VolumeUp, "例句发音", storageByteText(exStats.bytes) to {
                                    confirm = StorageConfirm("删除例句发音缓存？", "删除后不影响学习计划与记录；再次用到时会自动按需重新下载。", "删除", true) { vm.exampleAudio.clearCacheExamples(); statTick++ }
                                }))
                                add(Triple(Icons.Filled.VolumeUp, "语法发音", storageByteText(grammarByte) to {
                                    confirm = StorageConfirm("删除语法发音缓存？", "删除后不影响学习计划与记录；再次用到时会自动按需重新下载。", "删除", true) { vm.exampleAudio.clearGrammarCache(); statTick++ }
                                }))
                                add(Triple(Icons.Filled.Description, "试卷", storageByteText(paperState.cachedBytes) to {
                                    confirm = StorageConfirm("删除试卷缓存？", "删除后不影响学习计划与记录；再次用到时会自动按需重新下载。", "删除", true) { paperCache.clearAll() }
                                }))
                                add(Triple(Icons.Filled.Headphones, "整套听力", storageByteText(audioBytes) to {
                                    confirm = StorageConfirm("删除整套听力缓存？", "删除后不影响学习计划与记录；再次用到时会自动按需重新下载。", "删除", true) { audioCache.clearAll() }
                                }))
                                add(Triple(Icons.Filled.GraphicEq, "逐题听力片段", storageByteText(clipBytes) to {
                                    confirm = StorageConfirm("删除逐题听力片段缓存？", "删除后不影响学习计划与记录；再次用到时会自动按需重新下载。", "删除", true) { clipCache.clearAll() }
                                }))
                                add(Triple(Icons.Filled.Image, "真题配图", storageByteText(pictureBytes) to {
                                    confirm = StorageConfirm("删除真题配图缓存？", "删除后不影响学习计划与记录；再次用到时会自动按需重新下载。", "删除", true) { pictureStore.clearCache() }
                                }))
                            }
                            rows.forEachIndexed { i, (icon, title, pair) ->
                                val (value, onClear) = pair
                                StorageRow(icon = icon, title = title, value = value, trailing = {
                                    ActionText("删除", destructive = true, enabled = value != "0 B") { onClear?.invoke() }
                                })
                                if (i != rows.lastIndex) DividerLine(Modifier.padding(start = 52.dp))
                            }
                        }
                    }
                }
            }
        }
    }

    confirm?.let { c ->
        AlertDialog(
            onDismissRequest = { confirm = null },
            title = { Text(c.title) },
            text = { Text(c.message) },
            confirmButton = {
                Text(c.label, color = if (c.destructive) Color(0xFFE53935) else palette.accent, fontWeight = FontWeight.Medium,
                    modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { confirm = null; c.onConfirm() }.padding(8.dp))
            },
            dismissButton = { Text("取消", modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { confirm = null }.padding(8.dp)) },
        )
    }
}

private fun byteOf(cache: com.nihonlist.app.util.WordAudioCache, lib: VocabLibrary, tick: Int): String =
    storageByteText(cache.cachedBytes(lib))

@Composable
private fun SectionTitle(text: String) {
    val palette = LocalPalette.current
    Text(text, style = AppType.footnote.copy(fontWeight = FontWeight.Medium), color = palette.secondaryText, modifier = Modifier.padding(horizontal = 4.dp))
}

@Composable
private fun CardBox(content: @Composable () -> Unit) {
    val palette = LocalPalette.current
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(palette.card)) { content() }
}

@Composable
private fun StorageRow(icon: ImageVector, title: String, detail: String? = null, value: String? = null, trailing: (@Composable () -> Unit)? = null) {
    val palette = LocalPalette.current
    Row(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 11.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Icon(icon, contentDescription = null, tint = palette.accent, modifier = Modifier.size(22.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = AppType.body.copy(fontSize = 15.sp))
            if (!detail.isNullOrEmpty()) Text(detail, style = AppType.footnote, color = palette.secondaryText)
        }
        if (value != null) Text(value, style = AppType.body.copy(fontSize = 14.sp), color = palette.secondaryText)
        if (trailing != null) trailing()
    }
}

@Composable
private fun ActionText(title: String, destructive: Boolean = false, enabled: Boolean = true, onClick: () -> Unit) {
    val palette = LocalPalette.current
    Text(title, fontSize = 15.sp, fontWeight = FontWeight.Medium,
        color = when { !enabled -> palette.tertiaryText.copy(alpha = 0.5f); destructive -> Color(0xFFE53935); else -> palette.accent },
        modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable(enabled = enabled) { onClick() }.padding(horizontal = 4.dp, vertical = 6.dp))
}

@Composable
private fun VocabAudioRow(vm: AppViewModel, lib: VocabLibrary, total: Int, bulk: com.nihonlist.app.util.WordBulkState, onDownload: () -> Unit, onCancel: () -> Unit, onClear: () -> Unit) {
    val palette = LocalPalette.current
    val cached = vm.wordAudio.cachedCount(lib)
    val active = bulk.active && bulk.library == lib
    val perFile = if (lib == VocabLibrary.STANDARD) 10_000L else 18_800L
    val title = if (lib == VocabLibrary.STANDARD) "标准词发音" else "扩展词发音"
    val source = if (lib == VocabLibrary.STANDARD) "NHK 真人" else "TTS 合成"
    StorageRow(
        icon = Icons.Filled.VolumeUp, title = title,
        detail = if (active) "正在下载 ${minOf(bulk.completed + 1, bulk.total)} / ${bulk.total} 个" else "$source · 已下载 $cached / $total 个",
        value = if (active) null else approxSizeText(total.toLong() * perFile),
        trailing = {
            if (active) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    LinearProgressIndicator(progress = { if (bulk.total > 0) bulk.completed.toFloat() / bulk.total else 0f }, modifier = Modifier.width(56.dp).height(4.dp), color = palette.accent, trackColor = palette.softFill)
                    ActionText(if (bulk.cancelling) "取消中" else "取消", enabled = !bulk.cancelling) { onCancel() }
                }
            } else {
                val done = total > 0 && cached >= total
                ActionText(if (done) "已下载" else "下载", enabled = !bulk.active && !done) { onDownload() }
            }
        },
    )
}

@Composable
private fun BulkAudioRow(
    icon: ImageVector, title: String, total: Int, cached: Int, detailIdle: String, sizeText: String,
    active: Boolean, cancelling: Boolean, completed: Int, bulkTotal: Int, downloadEnabled: Boolean,
    onDownload: () -> Unit, onCancel: () -> Unit,
) {
    val palette = LocalPalette.current
    StorageRow(
        icon = icon, title = title,
        detail = if (active) "正在下载 ${minOf(completed + 1, bulkTotal)} / $bulkTotal 个" else detailIdle,
        value = if (active) null else sizeText,
        trailing = {
            if (active) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    LinearProgressIndicator(progress = { if (bulkTotal > 0) completed.toFloat() / bulkTotal else 0f }, modifier = Modifier.width(56.dp).height(4.dp), color = palette.accent, trackColor = palette.softFill)
                    ActionText(if (cancelling) "取消中" else "取消", enabled = !cancelling) { onCancel() }
                }
            } else {
                val done = total > 0 && cached >= total
                ActionText(if (done) "已下载" else "下载", enabled = downloadEnabled && !done) { onDownload() }
            }
        },
    )
}

/** 设置首页摘要：本机已下载资源总占用（对应 iOS StorageSettingsView.totalCachedText）。 */
suspend fun totalCachedText(context: android.content.Context): String {
    val total = withContext(Dispatchers.IO) {
        fun dirBytes(d: java.io.File): Long = if (!d.exists()) 0L else d.walkTopDown().filter { it.isFile }.sumOf { it.length() }
        val files = context.filesDir
        val audio = java.io.File(files, "audio")
        val wordBytes = java.io.File(audio, "nhk").let { dirBytes(it) } + java.io.File(audio, "words").let { dirBytes(it) }
        val exampleBytes = dirBytes(java.io.File(audio, "examples"))
        val paperBytes = com.nihonlist.app.data.ExamPaperLoader.cachedBytes(context)
        val examAudio = dirBytes(java.io.File(files, "exam-audio"))
        val examClips = dirBytes(java.io.File(files, "exam-clips"))
        val pictures = dirBytes(java.io.File(files, "exam-pictures"))
        wordBytes + exampleBytes + paperBytes + examAudio + examClips + pictures
    }
    if (total <= 0) return "暂无离线资源"
    val mb = total / 1048576.0
    return when {
        mb >= 1024 -> String.format(Locale.US, "已占用 %.1f GB", mb / 1024)
        mb < 1 -> String.format(Locale.US, "已占用 %.0f KB", total / 1024.0)
        else -> String.format(Locale.US, "已占用 %.1f MB", mb)
    }
}
