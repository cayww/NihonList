package com.nihonlist.app.ui.screens

import android.graphics.Paint
import android.graphics.Typeface
import android.net.Uri
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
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
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.AutoFixHigh
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.nihonlist.app.AppViewModel
import com.google.mlkit.vision.digitalink.DigitalInkRecognition
import com.google.mlkit.vision.digitalink.DigitalInkRecognitionModel
import com.google.mlkit.vision.digitalink.DigitalInkRecognitionModelIdentifier
import com.google.mlkit.vision.digitalink.DigitalInkRecognizerOptions
import com.google.mlkit.vision.digitalink.Ink
import com.nihonlist.app.data.UserNote
import com.nihonlist.app.data.examPlainText
import com.nihonlist.app.ui.components.EmptyHint
import com.nihonlist.app.ui.components.ScreenBackground
import com.nihonlist.app.ui.components.SubPageBar
import com.nihonlist.app.ui.nav.Routes
import com.nihonlist.app.ui.nav.back
import com.nihonlist.app.ui.nav.go
import com.nihonlist.app.ui.theme.AppType
import com.nihonlist.app.ui.theme.LocalPalette
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** 笔记本（对应 iOS NoteEditorView 中的 NoteListView）：按更新时间列出全部笔记，支持搜索与新建随记。 */
@Composable
fun NoteListScreen(vm: AppViewModel, nav: NavController) {
    val palette = LocalPalette.current
    val state by vm.store.state.collectAsStateWithLifecycle()
    var query by remember { mutableStateOf("") }
    var activeTag by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val allTags = state.notes.values.flatMap { it.tags.orEmpty() }.distinct().sorted()
    val notes = state.notes.entries.sortedWith(compareByDescending<Map.Entry<String, UserNote>> { it.value.isPinned == true }.thenByDescending { it.value.updatedAt })
    val filtered = notes.filter { (k, n) ->
        (activeTag == null || n.tags.orEmpty().contains(activeTag)) &&
            (query.isBlank() || n.displayTitle.contains(query, true) || n.content.contains(query, true) || k.contains(query, true))
    }

    ScreenBackground {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            SubPageBar("笔记本", onBack = { nav.back() })
            Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(value = query, onValueChange = { query = it }, singleLine = true, placeholder = { Text("搜索笔记") },
                    leadingIcon = { Icon(Icons.Filled.Search, contentDescription = null) }, modifier = Modifier.weight(1f), shape = RoundedCornerShape(12.dp))
                IconButton(onClick = { nav.go(Routes.noteEditor("note:" + System.currentTimeMillis())) }) {
                    Icon(Icons.Filled.Add, contentDescription = "新建随记", tint = palette.accent)
                }
            }
            if (allTags.isNotEmpty()) {
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 2.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    com.nihonlist.app.ui.components.SelectChip("全部", activeTag == null) { activeTag = null }
                    allTags.forEach { t -> com.nihonlist.app.ui.components.SelectChip("#$t", activeTag == t) { activeTag = if (activeTag == t) null else t } }
                }
            }
            if (filtered.isEmpty()) {
                EmptyHint("还没有笔记")
            } else {
                LazyColumn(Modifier.fillMaxSize().navigationBarsPadding(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    items(filtered, key = { it.key }) { (key, note) ->
                        Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(palette.card).clickable { nav.go(Routes.noteEditor(key)) }.padding(14.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                if (note.isPinned == true) Text("已置顶", style = AppType.caption, color = palette.accent)
                                Text(note.displayTitle, style = AppType.body.copy(fontWeight = androidx.compose.ui.text.font.FontWeight.SemiBold), modifier = Modifier.weight(1f))
                                Text(if (note.isPinned == true) "取消置顶" else "置顶", style = AppType.caption, color = palette.accent,
                                    modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable { scope.launch { vm.store.saveNote(key, note.copy(isPinned = !(note.isPinned == true))) } }.padding(4.dp))
                            }
                            if (note.content.isNotBlank()) Text(note.content.take(120), style = AppType.footnote, color = palette.secondaryText, maxLines = 2)
                            Text(android.text.format.DateFormat.format("yyyy-MM-dd HH:mm", note.updatedAt).toString(), style = AppType.caption, color = palette.tertiaryText)
                        }
                    }
                }
            }
        }
    }
}

private class InkStrokeData {
    val points = mutableListOf<Pair<Float, Float>>() // 像素坐标（画布空间）
}

private fun inkFile(context: android.content.Context, key: String): File =
    File(context.filesDir, "ink/${key.replace(Regex("[^A-Za-z0-9_-]"), "_")}.json")

private fun saveInk(context: android.content.Context, key: String, strokes: List<InkStrokeData>, w: Float, h: Float) {
    runCatching {
        val f = inkFile(context, key); f.parentFile?.mkdirs()
        val arr = JSONArray()
        strokes.forEach { st ->
            val pts = JSONArray()
            st.points.forEach { p -> pts.put(JSONArray().put(p.first.toDouble()).put(p.second.toDouble())) }
            arr.put(JSONObject().put("pts", pts))
        }
        f.writeText(JSONObject().put("w", w.toDouble()).put("h", h.toDouble()).put("strokes", arr).toString())
    }
}

private fun loadInk(context: android.content.Context, key: String, strokes: MutableList<InkStrokeData>, size: () -> Pair<Float, Float>) {
    runCatching {
        val f = inkFile(context, key)
        if (!f.exists()) return
        val obj = JSONObject(f.readText())
        val arr = obj.getJSONArray("strokes")
        val (curW, curH) = size()
        val sx = if (obj.optDouble("w", 0.0) > 0) (curW / obj.getDouble("w")).toFloat() else 1f
        val sy = if (obj.optDouble("h", 0.0) > 0) (curH / obj.getDouble("h")).toFloat() else 1f
        strokes.clear()
        for (i in 0 until arr.length()) {
            val st = InkStrokeData()
            val pts = arr.getJSONObject(i).getJSONArray("pts")
            for (j in 0 until pts.length()) {
                val p = pts.getJSONArray(j)
                st.points.add((p.getDouble(0) * sx).toFloat() to (p.getDouble(1) * sy).toFloat())
            }
            strokes.add(st)
        }
    }
}

/** 笔记编辑器（对应 iOS NoteEditorView / HandwritingCanvasView / HandwritingOCRService 的核心流程）：标题、标签、正文、手写画布与 AI 手写识别校正。 */
@Composable
fun NoteEditorScreen(vm: AppViewModel, nav: NavController, key: String) {
    val context = LocalContext.current
    val palette = LocalPalette.current
    val density = LocalDensity.current
    val scope = rememberCoroutineScope()
    val state by vm.store.state.collectAsStateWithLifecycle()
    val existing = state.notes[key]
    val isNew = existing == null
    var title by remember(key) { mutableStateOf(existing?.title.orEmpty()) }
    var tags by remember(key) { mutableStateOf(existing?.tags?.joinToString(" ") { "#$it" }.orEmpty()) }
    var content by remember(key) { mutableStateOf(existing?.content.orEmpty()) }
    var saved by remember(key) { mutableStateOf(!isNew) }
    var pinned by remember(key) { mutableStateOf(existing?.isPinned == true) }
    val strokes = remember(key) { mutableStateListOf<InkStrokeData>() }
    val currentPath = remember(key) { Path() }
    var redraw by remember(key) { mutableStateOf(0) }
    var canvasSize by remember(key) { mutableStateOf(0f to 0f) }
    var ocrBusy by remember { mutableStateOf(false) }
    var inkLoaded by remember(key) { mutableStateOf(false) }
    var showClearInk by remember { mutableStateOf(false) }
    var showDelete by remember { mutableStateOf(false) }
    var inkCount by remember(key) { mutableStateOf(0) }

    // 笔迹存取
    if (!inkLoaded && canvasSize.first > 0f) {
        inkLoaded = true
        loadInk(context, key, strokes) { canvasSize }
        inkCount = strokes.size
        redraw++
    }

    fun persist() {
        scope.launch {
            val note = UserNote(
                content = content,
                createdAt = existing?.createdAt ?: 0L,
                updatedAt = System.currentTimeMillis(),
                title = title.ifBlank { null },
                tags = tags.split(Regex("[\\s#]+")).filter { it.isNotBlank() }.ifEmpty { null },
                isPinned = pinned,
            )
            vm.store.saveNote(key, note)
            saved = true
            if (canvasSize.first > 0f) withContext(Dispatchers.IO) { saveInk(context, key, strokes.toList(), canvasSize.first, canvasSize.second) }
        }
    }

    fun runOcr() {
        if (strokes.isEmpty() || ocrBusy) return
        ocrBusy = true
        val w = canvasSize.first
        val h = canvasSize.second
        val tags2 = tags.split(Regex("[\\s#]+")).filter { it.isNotBlank() }
        scope.launch {
            val recognized = withContext(Dispatchers.IO) {
                runCatching {
                    val modelId = DigitalInkRecognitionModelIdentifier.JA
                    val model = DigitalInkRecognitionModel.builder(modelId).build()
                    // 首次使用需先下载日语手写识别模型
                    val manager = com.google.mlkit.common.model.RemoteModelManager.getInstance()
                    val downloaded = com.google.android.gms.tasks.Tasks.await(manager.isModelDownloaded(model))
                    if (!downloaded) {
                        val conditions = com.google.mlkit.common.model.DownloadConditions.Builder().build()
                        com.google.android.gms.tasks.Tasks.await(manager.download(model, conditions))
                    }
                    val client = DigitalInkRecognition.getClient(DigitalInkRecognizerOptions.builder(model).build())
                    val inkBuilder = Ink.builder()
                    var t = 0L
                    strokes.forEach { st ->
                        val sb = Ink.Stroke.builder()
                        st.points.forEach { p -> sb.addPoint(Ink.Point.create(p.first, p.second, t)); t += 16 }
                        inkBuilder.addStroke(sb.build())
                    }
                    val task = client.recognize(inkBuilder.build())
                    val result = com.google.android.gms.tasks.Tasks.await(task)
                    client.close()
                    result.candidates.firstOrNull()?.text
                }.getOrNull()
            }
            ocrBusy = false
            if (!recognized.isNullOrBlank()) {
                // 可选 AI 校正：已配置 AI 时用句法解析能力整理手写识别文本
                var finalText = recognized
                if (com.nihonlist.app.data.AIService.isConfigured(vm.store.currentSettings)) {
                    val corrected = withContext(Dispatchers.IO) {
                        runCatching {
                            com.nihonlist.app.data.AIService.analyzeSentence(
                                "以下是日语手写笔记的 OCR 识别结果，请只校正明显的假名/汉字识别错误并保留原文结构，直接输出校正后的文本：\n$recognized",
                                null, vm.store.currentSettings,
                            )
                        }.getOrNull()
                    }
                    if (!corrected.isNullOrBlank()) finalText = corrected
                }
                content = (content + (if (content.isBlank()) "" else "\n") + finalText).trim()
                vm.store.showToast("已识别并插入文字")
                persist()
            } else {
                vm.store.showToast("手写识别失败")
            }
        }
    }

    ScreenBackground {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = { if (!isNew && !saved) persist(); nav.back() }) { Icon(Icons.Filled.ArrowBack, contentDescription = "返回", tint = palette.accent) }
                Text(if (key.startsWith("note:")) "随记" else "笔记本", style = AppType.headline, modifier = Modifier.weight(1f))
                if (inkCount > 0) IconButton(onClick = { showClearInk = true }) { Icon(Icons.Filled.Delete, contentDescription = "清空手写", tint = palette.secondaryText) }
                Text(if (saved) "保存" else "保存笔记", style = AppType.subheadline, color = palette.accent,
                    modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { persist(); if (key.startsWith("note:") && isNew) vm.store.showToast("已保存") }.padding(horizontal = 10.dp, vertical = 6.dp))
                Text("完成", style = AppType.subheadline, color = palette.accent,
                    modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { persist(); nav.back() }.padding(horizontal = 10.dp, vertical = 6.dp))
            }
            Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).navigationBarsPadding().padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                OutlinedTextField(value = title, onValueChange = { title = it }, placeholder = { Text("标题") }, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(12.dp))
                OutlinedTextField(value = tags, onValueChange = { tags = it }, placeholder = { Text("标签（用空格分隔，如 #语法 #N2）") }, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(12.dp))
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text("置顶笔记", style = AppType.body, modifier = Modifier.weight(1f))
                    androidx.compose.material3.Switch(checked = pinned, onCheckedChange = { pinned = it; saved = false })
                    Text("分享 Markdown", style = AppType.footnote, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable {
                        val md = buildString {
                            append("# ").append(title.ifBlank { existing?.displayTitle ?: "笔记" }).append("\n\n")
                            append(content)
                        }
                        runCatching {
                            val send = android.content.Intent(android.content.Intent.ACTION_SEND).apply {
                                type = "text/markdown"; putExtra(android.content.Intent.EXTRA_SUBJECT, title.ifBlank { "NihonList 笔记" }); putExtra(android.content.Intent.EXTRA_TEXT, md)
                            }
                            context.startActivity(android.content.Intent.createChooser(send, "分享 Markdown"))
                        }.onFailure { vm.store.showToast("无法分享") }
                    }.padding(6.dp))
                }
                // 手写画板
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("手写", style = AppType.subheadline.copy(fontWeight = androidx.compose.ui.text.font.FontWeight.SemiBold), modifier = Modifier.weight(1f))
                        Text(if (ocrBusy) "识别中…" else "识别手写", style = AppType.footnote, color = if (strokes.isEmpty()) palette.tertiaryText else palette.accent,
                            modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable(enabled = !ocrBusy && strokes.isNotEmpty()) { runOcr() }.padding(6.dp))
                        Text("清空手写", style = AppType.footnote, color = if (strokes.isEmpty()) palette.tertiaryText else palette.secondaryText,
                            modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable(enabled = strokes.isNotEmpty()) { showClearInk = true }.padding(6.dp))
                    }
                    val onSurface = androidx.compose.material3.LocalContentColor.current
                    Box(Modifier.fillMaxWidth().height(300.dp).clip(RoundedCornerShape(14.dp)).background(palette.card).border(1.dp, palette.separator, RoundedCornerShape(14.dp))) {
                        Canvas(Modifier.fillMaxSize().pointerInput(key) {
                            detectDragGestures(
                                onDragStart = { off ->
                                    val st = InkStrokeData(); st.points.add(off.x to off.y); strokes.add(st)
                                    currentPath.reset(); currentPath.moveTo(off.x, off.y); redraw++
                                },
                                onDrag = { change, _ ->
                                    val p = change.position
                                    strokes.lastOrNull()?.points?.add(p.x to p.y)
                                    currentPath.lineTo(p.x, p.y); redraw++
                                },
                                onDragEnd = { inkCount = strokes.size },
                            )
                        }) {
                            canvasSize = size.width to size.height
                            val paint = Paint().apply {
                                color = 0xFF1F2937.toInt()
                                style = Paint.Style.STROKE
                                strokeWidth = with(density) { 2.6.dp.toPx() }
                                strokeCap = Paint.Cap.ROUND
                                strokeJoin = Paint.Join.ROUND
                                isAntiAlias = true
                            }
                            redraw
                            // 淡米色横线纸
                            val linePaint = Paint().apply { color = 0x224A5568; strokeWidth = 1f }
                            val lineGap = with(density) { 34.dp.toPx() }
                            var y = lineGap
                            while (y < size.height) { drawLine(Color(0x224A5568), Offset(0f, y), Offset(size.width, y), 1f); y += lineGap }
                            strokes.forEach { st ->
                                if (st.points.size < 2) {
                                    st.points.firstOrNull()?.let { p -> drawCircle(Color(0xFF1F2937), radius = with(density) { 1.4.dp.toPx() }, center = Offset(p.first, p.second)) }
                                } else {
                                    val path = Path().apply {
                                        val first = st.points.first()
                                        moveTo(first.first, first.second)
                                        for (i in 1 until st.points.size) lineTo(st.points[i].first, st.points[i].second)
                                    }
                                    drawPath(path, color = Color(0xFF1F2937), style = Stroke(width = with(density) { 2.6.dp.toPx() }, cap = StrokeCap.Round, join = StrokeJoin.Round))
                                }
                            }
                        }
                        if (strokes.isEmpty()) Text("在此手写（会用 ML Kit 识别为文字）", style = AppType.footnote, color = palette.tertiaryText, modifier = Modifier.align(Alignment.Center))
                    }
                }
                // 正文
                Text("正文（支持 Markdown）", style = AppType.footnote, color = palette.secondaryText)
                OutlinedTextField(value = content, onValueChange = { content = it; saved = false }, modifier = Modifier.fillMaxWidth().heightIn(min = 220.dp), shape = RoundedCornerShape(12.dp), placeholder = { Text("写点什么…") })
                // Markdown 预览
                if (content.isNotBlank()) {
                    Text("Markdown 预览", style = AppType.footnote, color = palette.secondaryText)
                    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(palette.card).padding(14.dp)) {
                        com.nihonlist.app.ui.components.MarkdownText(content)
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("删除笔记", style = AppType.footnote, color = Color(0xFFE53935), modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable { showDelete = true }.padding(6.dp))
                }
            }
        }
    }

    if (showClearInk) {
        AlertDialog(
            onDismissRequest = { showClearInk = false }, title = { Text("清空手写") }, text = { Text("将清除这条笔记里的全部手写笔迹，文字不受影响。") },
            confirmButton = { Text("清空", color = Color(0xFFE53935), modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable {
                showClearInk = false; strokes.clear(); inkCount = 0; redraw++
                runCatching { inkFile(context, key).delete() }
            }.padding(8.dp)) },
            dismissButton = { Text("取消", modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { showClearInk = false }.padding(8.dp)) },
        )
    }
    if (showDelete) {
        AlertDialog(
            onDismissRequest = { showDelete = false }, title = { Text("删除笔记") }, text = { Text("删除后不可恢复。") },
            confirmButton = { Text("删除", color = Color(0xFFE53935), modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable {
                showDelete = false
                scope.launch {
                    vm.store.deleteNote(key)
                    runCatching { inkFile(context, key).delete() }
                    nav.back()
                }
            }.padding(8.dp)) },
            dismissButton = { Text("取消", modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { showDelete = false }.padding(8.dp)) },
        )
    }
}
