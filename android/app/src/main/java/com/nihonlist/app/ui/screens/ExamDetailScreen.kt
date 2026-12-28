package com.nihonlist.app.ui.screens

import android.graphics.Bitmap
import android.net.Uri
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.Headphones
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.nihonlist.app.AppViewModel
import com.nihonlist.app.data.AIService
import com.nihonlist.app.data.ExamAudioContext
import com.nihonlist.app.data.ExamCategory
import com.nihonlist.app.data.ExamClipCache
import com.nihonlist.app.data.ExamIndexEntry
import com.nihonlist.app.data.ExamOutlineItem
import com.nihonlist.app.data.ExamPaper
import com.nihonlist.app.data.ExamPaperLoader
import com.nihonlist.app.data.ExamPictureStore
import com.nihonlist.app.data.ExamProgressStore
import com.nihonlist.app.data.ExamQuestion
import com.nihonlist.app.data.ExamQuestionContext
import com.nihonlist.app.data.ExamRecord
import com.nihonlist.app.data.ExamSessionSnapshot
import com.nihonlist.app.data.ExamSessionStore
import com.nihonlist.app.data.ExamStore
import com.nihonlist.app.data.WrongBookEntry
import com.nihonlist.app.data.examAttributedText
import com.nihonlist.app.data.examPlainText
import com.nihonlist.app.data.examSingleLine
import com.nihonlist.app.ui.components.DividerLine
import com.nihonlist.app.ui.components.EmptyHint
import com.nihonlist.app.ui.components.MarkdownText
import com.nihonlist.app.ui.components.ScreenBackground
import com.nihonlist.app.ui.components.SubPageBar
import com.nihonlist.app.ui.nav.back
import com.nihonlist.app.ui.theme.AppType
import com.nihonlist.app.ui.theme.LocalPalette
import com.nihonlist.app.util.NowPlaying
import com.nihonlist.app.util.PlayItem
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private enum class ExamPhase { NOT_STARTED, RUNNING, PAUSED, SUBMITTED }

private fun clockText(seconds: Int): String {
    val s = maxOf(0, seconds)
    val h = s / 3600
    val m = (s % 3600) / 60
    val sec = s % 60
    return if (h > 0) "%d:%02d:%02d".format(h, m, sec) else "%d:%02d".format(m, sec)
}

/** 真题在线作答（练习模式 / 考试模式，对应 iOS Views/ExamDetailView.swift）。 */
@Composable
fun ExamDetailScreen(vm: AppViewModel, nav: NavController, examKey: String, mode: String) {
    val context = LocalContext.current
    val palette = LocalPalette.current
    val scope = rememberCoroutineScope()
    val store = vm.store
    val settings by vm.settings.collectAsStateWithLifecycle()
    val state by vm.state.collectAsStateWithLifecycle()
    val isExam = mode == "exam"

    val exam by produceState<ExamIndexEntry?>(null, examKey) {
        value = withContext(Dispatchers.IO) { ExamStore(context).allExams.firstOrNull { it.key == examKey } }
    }
    val loader = remember { ExamPaperLoader(context) }
    val loadState by loader.state.collectAsState()
    LaunchedEffect(exam) { exam?.let { loader.load(it) } }

    val progressStore = remember { ExamProgressStore(context) }
    val progressAnswers by progressStore.answers.collectAsState()
    val sessionStore = remember { ExamSessionStore(context) }
    val sessions by sessionStore.sessions.collectAsState()
    val clipStore = remember { ExamClipStoreHolder.get(context) }
    val clipCache = remember { ExamClipCache(context) }
    val pictureStore = remember { ExamPictureStore(context) }

    val examObj = exam
    val examID = examObj?.examID.orEmpty()
    val totalDuration = remember(examObj) { ExamStore.durationSeconds(examObj?.tag) }

    val savedSession = remember(sessions, examID, isExam) { if (isExam) sessionStore.session(examID) else null }
    var phase by remember(examID, isExam) {
        mutableStateOf(
            when {
                !isExam -> ExamPhase.RUNNING
                savedSession != null -> ExamPhase.PAUSED
                else -> ExamPhase.NOT_STARTED
            }
        )
    }
    var remaining by remember(examID) { mutableIntStateOf(savedSession?.remainingSeconds ?: totalDuration) }
    var elapsedBase by remember(examID) { mutableIntStateOf(0) }
    val examAnswers = remember(examID) { mutableStateMapOf<String, Int>() }
    LaunchedEffect(savedSession) { if (savedSession != null && examAnswers.isEmpty()) examAnswers.putAll(savedSession.answers) }
    var submitConfirm by remember { mutableStateOf(false) }
    var restartConfirm by remember { mutableStateOf(false) }
    var showMap by remember { mutableStateOf(false) }
    var timeUpDialog by remember { mutableStateOf(false) }
    var recordSaved by remember { mutableStateOf(false) }
    var wrongCollected by remember { mutableStateOf(false) }

    val paper = loadState.paper
    val examSubmitted = phase == ExamPhase.SUBMITTED
    val reviewAnswers: Map<String, Int> = if (isExam) examAnswers.toMap() else (progressAnswers[examID] ?: emptyMap())

    fun submitExam(auto: Boolean = false) {
        if (phase == ExamPhase.SUBMITTED) return
        phase = ExamPhase.SUBMITTED
        timeUpDialog = auto
        val p = paper ?: return
        val correct = p.orderedQuestions.count { q ->
            val sel = examAnswers[q.id]
            val ans = q.block.rightAnswer?.toIntOrNull() ?: -1
            sel != null && sel == ans
        }
        val total = p.orderedQuestions.size
        if (!auto && correct >= 0) {
            val score = if (total > 0) (correct * 100 + total / 2) / total else 0
            val elapsed = (totalDuration - remaining).coerceAtLeast(0)
            scope.launch {
                store.addExamRecord(ExamRecord(id = "$examID-${System.currentTimeMillis()}", examKey = examKey, examTitle = examObj?.title.orEmpty(), examTag = examObj?.tag, score = score, correct = correct, total = total, elapsedSeconds = elapsed, finishedAt = System.currentTimeMillis()))
                recordSaved = true
            }
        } else if (auto) {
            val score = if (total > 0) (correct * 100 + total / 2) / total else 0
            val elapsed = totalDuration
            scope.launch {
                store.addExamRecord(ExamRecord(id = "$examID-${System.currentTimeMillis()}", examKey = examKey, examTitle = examObj?.title.orEmpty(), examTag = examObj?.tag, score = score, correct = correct, total = total, elapsedSeconds = elapsed, finishedAt = System.currentTimeMillis()))
                recordSaved = true
            }
        }
        sessionStore.remove(examID)
    }

    // 倒计时
    LaunchedEffect(phase) {
        if (isExam && phase == ExamPhase.RUNNING) {
            while (phase == ExamPhase.RUNNING && remaining > 0) {
                delay(1000)
                remaining -= 1
                elapsedBase += 1
                if (remaining <= 0) {
                    submitExam(auto = true)
                }
            }
        }
    }

    ScreenBackground {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            // 顶部栏
            Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = { nav.back() }) { Icon(Icons.Filled.ArrowBack, contentDescription = "返回", tint = palette.accent) }
                Column(Modifier.weight(1f)) {
                    Text(if (isExam) "考试" else "真题练习", style = AppType.headline, maxLines = 1)
                    examObj?.let { Text("${it.title} · JLPT ${it.tag.orEmpty()}", style = AppType.caption, color = palette.secondaryText, maxLines = 1) }
                }
                if (isExam && (phase == ExamPhase.RUNNING || phase == ExamPhase.PAUSED)) {
                    Text(
                        clockText(remaining),
                        style = AppType.headline.copy(fontWeight = FontWeight.SemiBold),
                        color = if (remaining <= 300) palette.accent else MaterialThemeOnSurface(),
                        modifier = Modifier.padding(horizontal = 6.dp),
                    )
                    Text(
                        if (phase == ExamPhase.RUNNING) "暂停" else "继续",
                        style = AppType.subheadline, color = palette.accent,
                        modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable {
                            if (phase == ExamPhase.RUNNING) {
                                phase = ExamPhase.PAUSED
                                sessionStore.save(examID, ExamSessionSnapshot(answers = examAnswers.toMap(), remainingSeconds = remaining, expandedCategories = emptyList()))
                            } else phase = ExamPhase.RUNNING
                        }.padding(horizontal = 8.dp, vertical = 6.dp),
                    )
                    if (phase == ExamPhase.RUNNING) {
                        Text("交卷", style = AppType.subheadline, color = palette.accent,
                            modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { submitConfirm = true }.padding(horizontal = 8.dp, vertical = 6.dp))
                    }
                }
            }
            DividerLine()

            val currentPaper = paper
            when {
                loadState.errorText != null -> Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                    Text("加载失败", style = AppType.headline)
                    Text(loadState.errorText ?: "", style = AppType.subheadline, color = palette.secondaryText, modifier = Modifier.padding(top = 6.dp))
                    Text("重试", style = AppType.headline, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { examObj?.let { loader.load(it) } }.padding(12.dp))
                }

                currentPaper == null -> Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                    CircularProgressIndicator(color = palette.accent, strokeWidth = 4.dp, modifier = Modifier.size(36.dp), progress = { loadState.progress.toFloat() })
                    Spacer(Modifier.height(12.dp))
                    Text(if (loadState.progress > 0) "正在加载试卷… ${(loadState.progress * 100).toInt()}%" else "正在加载试卷…", style = AppType.subheadline, color = palette.secondaryText)
                }

                isExam && phase == ExamPhase.NOT_STARTED -> Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                    Text(examObj?.title.orEmpty(), style = AppType.title)
                    Text("$totalDuration".let { "考试时长 ${totalDuration / 60} 分钟 · 共 ${currentPaper.totalQuestions} 题" }, style = AppType.subheadline, color = palette.secondaryText, modifier = Modifier.padding(top = 8.dp))
                    Spacer(Modifier.height(20.dp))
                    Text("开始考试（${totalDuration / 60} 分钟）", style = AppType.headline, color = Color.White,
                        modifier = Modifier.clip(RoundedCornerShape(12.dp)).background(palette.accentFill).clickable {
                            remaining = totalDuration; examAnswers.clear(); phase = ExamPhase.RUNNING
                        }.padding(horizontal = 24.dp, vertical = 12.dp))
                }

                isExam && phase == ExamPhase.PAUSED -> Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                    Text("已暂停", style = AppType.title)
                    Text("剩余时间 ${clockText(remaining)} · 已答 ${examAnswers.size} / ${currentPaper.totalQuestions}", style = AppType.subheadline, color = palette.secondaryText, modifier = Modifier.padding(top = 8.dp))
                    Spacer(Modifier.height(20.dp))
                    Text("继续考试", style = AppType.headline, color = Color.White,
                        modifier = Modifier.clip(RoundedCornerShape(12.dp)).background(palette.accentFill).clickable { phase = ExamPhase.RUNNING }.padding(horizontal = 24.dp, vertical = 12.dp))
                    Text("重新开始考试", style = AppType.subheadline, color = palette.accent,
                        modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { restartConfirm = true }.padding(12.dp))
                }

                else -> {
                    // 考试交卷后的成绩条
                    if (isExam && examSubmitted) {
                        val total = currentPaper.totalQuestions
                        val correct = currentPaper.orderedQuestions.count { q -> examAnswers[q.id]?.let { it == (q.block.rightAnswer?.toIntOrNull() ?: -1) } == true }
                        val wrong = examAnswers.count { (qid, sel) -> currentPaper.orderedQuestions.firstOrNull { it.id == qid }?.block?.rightAnswer?.toIntOrNull()?.let { it != sel } ?: false }
                        val answered = examAnswers.size
                        Column(Modifier.fillMaxWidth().background(palette.card).padding(horizontal = 16.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Text("已交卷，得分 $correct/$total" + if (wrong > 0) "，答错 $wrong 题" else "", style = AppType.headline)
                            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                                Text("错误 $wrong", style = AppType.footnote, color = palette.secondaryText)
                                Text("未答 ${maxOf(0, total - answered)}", style = AppType.footnote, color = palette.secondaryText)
                                Spacer(Modifier.weight(1f))
                                if (wrong > 0 && !wrongCollected) {
                                    Text("归集错题（$wrong）", style = AppType.subheadline, color = palette.accent,
                                        modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable {
                                            scope.launch {
                                                collectWrong(currentPaper, examObj, examAnswers, reviewAnswers) { entry -> store.addWrongBookEntry(entry) }
                                                wrongCollected = true
                                                store.showToast("已归集 $wrong 道错题到错题本")
                                            }
                                        }.padding(horizontal = 6.dp, vertical = 4.dp))
                                } else if (wrongCollected) {
                                    Text("错题已全部归集", style = AppType.footnote, color = palette.doneGreen)
                                }
                            }
                        }
                        DividerLine()
                    }

                    LazyColumn(Modifier.fillMaxSize().navigationBarsPadding(), contentPadding = PaddingValues(bottom = 96.dp)) {
                        for (section in currentPaper.outline) {
                            item(key = "h-${section.id}") { SectionHeader(section.title, section.category) }
                            items(section.items, key = { it.itemId }) { item ->
                                when (item) {
                                    is ExamOutlineItem.Material -> MaterialBlock(
                                        paper = currentPaper, materialId = item.material.id, examID = examID, exam = examObj,
                                        clipStore = clipStore, clipCache = clipCache,
                                    )
                                    is ExamOutlineItem.Question -> {
                                        val q = item.question
                                        QuestionCard(
                                            paper = currentPaper, exam = examObj, question = q, examID = examID,
                                            selected = if (isExam) examAnswers[q.id] else reviewAnswers[q.id],
                                            reveal = !isExam || examSubmitted,
                                            canAnswer = !isExam || phase == ExamPhase.RUNNING,
                                            pictureStore = pictureStore,
                                            onSelect = { idx ->
                                                if (isExam) {
                                                    examAnswers[q.id] = idx
                                                } else {
                                                    progressStore.setAnswer(examID, q.id, idx)
                                                }
                                            },
                                            store = store, settings = settings,
                                        )
                                    }
                                }
                            }
                        }
                    }

                    // 底部固定操作栏：上一题 / 答题卡 / 下一题
                    Row(Modifier.fillMaxWidth().background(palette.card).navigationBarsPadding().padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) {
                        Text("答题卡", style = AppType.subheadline, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { showMap = true }.padding(8.dp))
                        val answered = if (isExam) examAnswers.size else reviewAnswers.size
                        Text("已答 $answered / ${currentPaper.totalQuestions}", style = AppType.footnote, color = palette.secondaryText)
                    }
                }
            }
        }
    }

    if (submitConfirm) {
        AlertDialog(
            onDismissRequest = { submitConfirm = false },
            title = { Text("交卷") },
            text = { Text("交卷后将停表并进入评卷模式，可查看全部题目的答案与解析。") },
            confirmButton = { Text("交卷", color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { submitConfirm = false; submitExam() }.padding(8.dp)) },
            dismissButton = { Text("取消", modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { submitConfirm = false }.padding(8.dp)) },
        )
    }
    if (restartConfirm) {
        AlertDialog(
            onDismissRequest = { restartConfirm = false },
            title = { Text("重新开始考试") },
            text = { Text("重新开始将清空作答并重置计时，回到未开始状态。") },
            confirmButton = { Text("重新开始", color = Color(0xFFE53935), modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable {
                restartConfirm = false
                examAnswers.clear(); sessionStore.remove(examID); remaining = totalDuration; elapsedBase = 0; phase = ExamPhase.NOT_STARTED
            }.padding(8.dp)) },
            dismissButton = { Text("取消", modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { restartConfirm = false }.padding(8.dp)) },
        )
    }
    if (timeUpDialog) {
        AlertDialog(
            onDismissRequest = { timeUpDialog = false },
            title = { Text("时间到") },
            confirmButton = { Text("知道了", color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { timeUpDialog = false }.padding(8.dp)) },
        )
    }
    if (showMap && paper != null) {
        val p = paper!!
        val showAnswers = !isExam || examSubmitted
        val sel = if (isExam) examAnswers else reviewAnswers
        val answered = p.orderedQuestions.count { sel[it.id] != null }
        AlertDialog(
            onDismissRequest = { showMap = false },
            title = {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text("答题卡", style = AppType.headline, modifier = Modifier.weight(1f))
                    Text("$answered/${p.totalQuestions}", style = AppType.footnote, color = palette.secondaryText)
                }
            },
            text = {
                Column(Modifier.height(360.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        MapLegend("未答", null)
                        if (showAnswers) {
                            MapLegend("正确", palette.doneGreen)
                            MapLegend("错误", palette.accent)
                        } else {
                            MapLegend("已答", palette.optionSelected)
                        }
                    }
                    Spacer(Modifier.height(10.dp))
                    LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        for (cat in ExamCategory.entries) {
                            val qs = p.orderedQuestions.filter { it.category == cat }
                            if (qs.isEmpty()) continue
                            item(key = "c-${cat.name}") { Text(cat.title, style = AppType.footnote.copy(fontWeight = FontWeight.Medium), color = palette.secondaryText) }
                            item(key = "g-${cat.name}") {
                                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                    qs.chunked(6).forEach { row ->
                                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                            row.forEach { q ->
                                                val chosen = sel[q.id]
                                                var bg = palette.softFill
                                                var fg = MaterialThemeOnSurface()
                                                if (chosen != null) {
                                                    val correct = q.block.rightAnswer?.toIntOrNull() ?: -1
                                                    if (showAnswers) {
                                                        bg = if (chosen == correct) palette.doneGreen else palette.accent
                                                        fg = Color.White
                                                    } else {
                                                        bg = palette.optionSelected
                                                        fg = Color.White
                                                    }
                                                }
                                                Box(Modifier.size(36.dp).clip(CircleShape).background(bg).clickable {
                                                    if (chosen == null || true) {
                                                        // 跳到对应题：收起答题卡
                                                        showMap = false
                                                    }
                                                }, contentAlignment = Alignment.Center) {
                                                    Text("${q.number}", style = AppType.footnote, color = fg)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            },
            confirmButton = { Text("完成", color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { showMap = false }.padding(8.dp)) },
        )
    }
}

@Composable
private fun MaterialThemeOnSurface(): Color = androidx.compose.material3.LocalContentColor.current

@Composable
private fun MapLegend(title: String, color: Color?) {
    val palette = LocalPalette.current
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        Box(Modifier.size(10.dp).clip(CircleShape).background(color ?: palette.softFill))
        Text(title, style = AppType.caption, color = palette.secondaryText)
    }
}

private suspend fun collectWrong(
    paper: ExamPaper,
    exam: ExamIndexEntry?,
    examAnswers: Map<String, Int>,
    reviewAnswers: Map<String, Int>,
    add: suspend (WrongBookEntry) -> Unit,
) {
    val now = System.currentTimeMillis()
    for (q in paper.orderedQuestions) {
        val sel = examAnswers[q.id] ?: reviewAnswers[q.id] ?: continue
        val correct = q.block.rightAnswer?.toIntOrNull() ?: -1
        if (sel == correct) continue
        val ctx = paper.contextFor(q.id)
        add(
            WrongBookEntry(
                id = "exam:${exam?.examID.orEmpty()}:${q.id}",
                examID = exam?.examID, examKey = exam?.key, examTitle = exam?.title, examTag = exam?.tag,
                questionID = q.id, questionNumber = q.number, categoryTitle = q.category.title,
                sectionTitle = ctx?.sectionTitle, stem = q.block.title, material = ctx?.material,
                options = q.block.options, correctIndex = correct, selectedIndex = sel,
                analysis = q.block.analysis, source = "试卷", isFavorite = false, addedAt = now,
            )
        )
    }
}

@Composable
private fun SectionHeader(title: String, category: ExamCategory) {
    val palette = LocalPalette.current
    Row(Modifier.fillMaxWidth().padding(top = 16.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(category.title, style = AppType.headline, color = palette.accent)
        Spacer(Modifier.width(8.dp))
        Text(title, style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.weight(1f))
    }
}

@Composable
private fun MaterialBlock(paper: ExamPaper, materialId: String, examID: String, exam: ExamIndexEntry?, clipStore: com.nihonlist.app.data.ExamClipStore, clipCache: ExamClipCache) {
    val context = LocalContext.current
    val palette = LocalPalette.current
    val scope = rememberCoroutineScope()
    val material = remember(paper, materialId) { paper.blocks.firstOrNull { it.objectId == materialId } } ?: return
    val text = paper.texts[materialId] ?: return
    var showTranslation by remember { mutableStateOf(false) }
    var showSource by remember { mutableStateOf(false) }
    var clipStatus by remember { mutableStateOf("idle") } // idle / downloading / ready / failed
    val isListening = exam?.tag != null && ExamCategory.from(material.questionType) == ExamCategory.LISTENING
    val playing by NowPlaying.isPlaying.collectAsState()

    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp).clip(RoundedCornerShape(14.dp)).background(palette.card).padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        if (text.plainTitle.isNotEmpty() || material.title != null) {
            Text(examAttributedText(material.title ?: ""), style = AppType.body.copy(fontWeight = FontWeight.SemiBold), color = androidx.compose.material3.LocalContentColor.current)
        }
        if (isListening) {
            val hasClip = clipStore.clip(exam!!) != null
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(Icons.Filled.Headphones, contentDescription = null, tint = palette.accent)
                Text(
                    when (clipStatus) {
                        "downloading" -> "正在下载听力…"
                        "failed" -> "下载失败，点击播放按钮重试"
                        else -> if (hasClip) "真题听力 · 点击下载播放" else "真题听力"
                    },
                    style = AppType.subheadline, color = palette.accent,
                    modifier = Modifier.weight(1f).clip(RoundedCornerShape(8.dp)).clickable {
                        val clip = clipStore.clip(exam) ?: return@clickable
                        if (clipStatus == "ready") {
                            val file = clipCache.clipFile(examID, "M_$materialId.mp3").let { if (it.exists()) it else clipCache.clipFile(examID, "H_$materialId.mp3") }
                            if (file.exists()) {
                                if (playing) NowPlaying.pause() else NowPlaying.playSingle(context, PlayItem(Uri.fromFile(file), title = exam.title, subtitle = "真题听力"))
                            }
                        } else {
                            clipStatus = "downloading"
                            scope.launch {
                                val dir = withContext(Dispatchers.IO) { runCatching { suspendEnsure(clipCache, examID, clip.url) }.getOrNull() }
                                clipStatus = if (dir != null) "ready" else "failed"
                                if (dir != null) {
                                    val file = clipCache.clipFile(examID, "M_$materialId.mp3").let { if (it.exists()) it else clipCache.clipFile(examID, "H_$materialId.mp3") }
                                    if (file.exists()) NowPlaying.playSingle(context, PlayItem(Uri.fromFile(file), title = exam.title, subtitle = "真题听力"))
                                }
                            }
                        }
                    }.padding(vertical = 4.dp),
                )
                if (clipStatus == "ready") IconButton(onClick = {
                    val file = clipCache.clipFile(examID, "M_$materialId.mp3").let { if (it.exists()) it else clipCache.clipFile(examID, "H_$materialId.mp3") }
                    if (file.exists()) NowPlaying.playSingle(context, PlayItem(Uri.fromFile(file), title = exam.title, subtitle = "真题听力"), 0)
                }, modifier = Modifier.size(32.dp)) { Icon(Icons.Filled.PlayArrow, contentDescription = "播放", tint = palette.accent) }
            }
            if (material.subtitle != null) {
                Text(if (showSource) "收起原文" else "查看原文", style = AppType.footnote, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable { showSource = !showSource }.padding(vertical = 2.dp))
                if (showSource) Text(examPlainText(material.subtitle), style = AppType.body.copy(fontSize = 15.sp), color = androidx.compose.material3.LocalContentColor.current)
            }
        } else {
            Text(examAttributedText(material.title ?: ""), style = AppType.body.copy(fontSize = 16.sp), color = androidx.compose.material3.LocalContentColor.current)
            Text(examAttributedText(material.subtitle ?: ""), style = AppType.body.copy(fontSize = 16.sp), color = androidx.compose.material3.LocalContentColor.current)
            if (!material.translation.isNullOrBlank()) {
                Text(if (showTranslation) "收起译文" else "查看译文", style = AppType.footnote, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable { showTranslation = !showTranslation }.padding(vertical = 2.dp))
                if (showTranslation) Text(text.plainTranslation, style = AppType.body.copy(fontSize = 15.sp), color = palette.secondaryText)
            }
        }
    }
}

private suspend fun suspendEnsure(cache: ExamClipCache, examID: String, url: String): java.io.File? =
    kotlinx.coroutines.suspendCancellableCoroutine { cont ->
        cache.ensureLocal(examID, url) { dir -> cont.resumeWith(Result.success(dir)) }
    }

@Composable
private fun QuestionCard(
    paper: ExamPaper,
    exam: ExamIndexEntry?,
    question: ExamQuestion,
    examID: String,
    selected: Int?,
    reveal: Boolean,
    canAnswer: Boolean,
    pictureStore: ExamPictureStore,
    onSelect: (Int) -> Unit,
    store: com.nihonlist.app.AppStore,
    settings: com.nihonlist.app.data.prefs.AppSettings,
) {
    val palette = LocalPalette.current
    val scope = rememberCoroutineScope()
    val text = paper.texts[question.id]
    val options = question.block.options ?: emptyList()
    val correct = question.block.rightAnswer?.toIntOrNull() ?: -1
    val wrongEntry = remember(store.state.value.wrongBook, question.id) { store.state.value.wrongBook.firstOrNull { it.id == "exam:$examID:${question.id}" && !it.isFavorite } }
    val favEntry = remember(store.state.value.wrongBook, question.id) { store.state.value.wrongBook.firstOrNull { it.id == "exam:$examID:${question.id}" && it.isFavorite } }
    val aiKey = "examQuestion:${question.id}"
    var ai by remember { mutableStateOf(store.aiExplanation(aiKey)?.content) }
    var aiLoading by remember { mutableStateOf(false) }

    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp).clip(RoundedCornerShape(14.dp)).background(palette.card).padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("第 ${question.number} 题", style = AppType.subheadline.copy(fontWeight = FontWeight.SemiBold), color = palette.secondaryText)
            Spacer(Modifier.weight(1f))
            if (reveal && selected != null) {
                Text(if (selected == correct) "答对" else "答错", style = AppType.subheadline.copy(fontWeight = FontWeight.SemiBold), color = if (selected == correct) palette.doneGreen else palette.accent)
            }
        }
        if (text != null) {
            Text(text.attributedPlainTitle, style = AppType.body.copy(fontSize = 16.sp), color = androidx.compose.material3.LocalContentColor.current)
        }
        // 配图
        val imageId = question.block.imageId
        if (!imageId.isNullOrEmpty()) {
            val bmp by produceState<Bitmap?>(null, imageId) { value = withContext(Dispatchers.IO) { pictureStore.loadBitmap(imageId) } }
            bmp?.let { b -> Image(b.asImageBitmap(), contentDescription = null, modifier = Modifier.fillMaxWidth(), contentScale = ContentScale.FillWidth) }
        }
        options.forEachIndexed { idx, opt ->
            val isSelected = selected == idx
            val isCorrectOpt = reveal && idx == correct
            val bg = when {
                isCorrectOpt -> palette.doneGreen.copy(alpha = 0.14f)
                reveal && isSelected && !isCorrectOpt -> palette.accent.copy(alpha = 0.12f)
                isSelected -> palette.optionSelected.copy(alpha = 0.14f)
                else -> palette.softFill
            }
            val border = when {
                isCorrectOpt -> palette.doneGreen
                isSelected -> if (reveal && !isCorrectOpt) palette.accent else palette.optionSelected
                else -> Color.Transparent
            }
            Row(
                Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(bg).border(1.dp, border, RoundedCornerShape(12.dp))
                    .clickable(enabled = canAnswer) { onSelect(idx) }.padding(horizontal = 12.dp, vertical = 10.dp),
                verticalAlignment = Alignment.Top,
            ) {
                Text("${idx + 1}", style = AppType.subheadline.copy(fontWeight = FontWeight.SemiBold), color = palette.secondaryText, modifier = Modifier.width(20.dp))
                val optText = text?.attributedOptionLines?.getOrNull(idx)
                if (optText != null) Text(optText, style = AppType.body, color = androidx.compose.material3.LocalContentColor.current, modifier = Modifier.weight(1f))
                else Text(examSingleLine(opt), style = AppType.body, color = androidx.compose.material3.LocalContentColor.current, modifier = Modifier.weight(1f))
            }
        }
        if (reveal) {
            if (selected == null) {
                Text("未答", style = AppType.footnote, color = palette.secondaryText)
            }
            val analysis = text?.plainAnalysis.orEmpty()
            if (analysis.isNotEmpty()) {
                Text("解析", style = AppType.subheadline.copy(fontWeight = FontWeight.SemiBold))
                MarkdownText(analysis)
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(if (wrongEntry != null) "已加入错题本" else "加入错题本", style = AppType.footnote, color = if (wrongEntry != null) palette.secondaryText else palette.accent,
                    modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable(enabled = wrongEntry == null && selected != null) {
                        scope.launch {
                            val ctx = paper.contextFor(question.id)
                            store.addWrongBookEntry(
                                WrongBookEntry(
                                    id = "exam:$examID:${question.id}", examID = examID, examKey = exam?.key, examTitle = exam?.title, examTag = exam?.tag,
                                    questionID = question.id, questionNumber = question.number, categoryTitle = question.category.title,
                                    sectionTitle = ctx?.sectionTitle, stem = question.block.title, material = ctx?.material,
                                    options = options, correctIndex = correct, selectedIndex = selected,
                                    analysis = question.block.analysis, source = "试卷", isFavorite = false, addedAt = System.currentTimeMillis(),
                                )
                            )
                        }
                    }.padding(6.dp))
                Text(if (favEntry != null) "已收藏" else "收藏题目", style = AppType.footnote, color = if (favEntry != null) palette.secondaryText else palette.accent,
                    modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable(enabled = favEntry == null) {
                        scope.launch {
                            val ctx = paper.contextFor(question.id)
                            store.addWrongBookEntry(
                                WrongBookEntry(
                                    id = "exam:$examID:${question.id}", examID = examID, examKey = exam?.key, examTitle = exam?.title, examTag = exam?.tag,
                                    questionID = question.id, questionNumber = question.number, categoryTitle = question.category.title,
                                    sectionTitle = ctx?.sectionTitle, stem = question.block.title, material = ctx?.material,
                                    options = options, correctIndex = correct, selectedIndex = selected,
                                    analysis = question.block.analysis, source = "收藏", isFavorite = true, addedAt = System.currentTimeMillis(),
                                )
                            )
                        }
                    }.padding(6.dp))
            }
            // AI 解析
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                if (ai != null) {
                    Text("AI 解析", style = AppType.subheadline.copy(fontWeight = FontWeight.SemiBold))
                    MarkdownText(ai!!)
                    Text("AI 生成，仅供参考", style = AppType.caption, color = palette.secondaryText)
                    Text("重新生成", style = AppType.footnote, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable(enabled = !aiLoading) {
                        if (!aiLoading) {
                            aiLoading = true
                            scope.launch {
                                runCatching { AIService.explainExam(exam?.title.orEmpty(), exam?.tag, question, paper.contextFor(question.id)?.material, selected, correct, store.currentSettings) }
                                    .onSuccess { c -> store.saveAIExplanation("examQuestion", question.id, c); ai = c }
                                    .onFailure { store.showToast(it.message ?: "AI 请求失败") }
                                aiLoading = false
                            }
                        }
                    }.padding(vertical = 2.dp))
                } else if (AIService.isConfigured(settings)) {
                    Text(if (aiLoading) "AI 生成中…" else "生成 AI 解析", style = AppType.footnote, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable(enabled = !aiLoading) {
                        aiLoading = true
                        scope.launch {
                            runCatching { AIService.explainExam(exam?.title.orEmpty(), exam?.tag, question, paper.contextFor(question.id)?.material, selected, correct, store.currentSettings) }
                                .onSuccess { c -> store.saveAIExplanation("examQuestion", question.id, c); ai = c }
                                .onFailure { store.showToast(it.message ?: "AI 请求失败") }
                            aiLoading = false
                        }
                    }.padding(vertical = 2.dp))
                } else {
                    Text("配置 AI 解析", style = AppType.footnote, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable { }.padding(vertical = 2.dp))
                }
            }
        }
    }
}

object ExamClipStoreHolder {
    private var instance: com.nihonlist.app.data.ExamClipStore? = null
    fun get(context: android.content.Context): com.nihonlist.app.data.ExamClipStore {
        return instance ?: com.nihonlist.app.data.ExamClipStore(context.applicationContext).also { instance = it }
    }
}
