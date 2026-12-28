package com.nihonlist.app.ui.screens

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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.SkipNext
import androidx.compose.material.icons.filled.SkipPrevious
import androidx.compose.material.icons.filled.VolumeUp
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.nihonlist.app.AppViewModel
import com.nihonlist.app.data.DisplayMode
import com.nihonlist.app.data.GrammarExample
import com.nihonlist.app.data.GrammarPoint
import com.nihonlist.app.data.GrammarSense
import com.nihonlist.app.data.PlanSubject
import com.nihonlist.app.data.SpellingForm
import com.nihonlist.app.data.SearchTextNormalizer
import com.nihonlist.app.data.SortMode
import com.nihonlist.app.data.StudyTask
import com.nihonlist.app.data.VocabWord
import com.nihonlist.app.ui.components.EmptyHint
import com.nihonlist.app.ui.components.GlassIconButton
import com.nihonlist.app.ui.components.GrowingProgressBar
import com.nihonlist.app.ui.components.SectionCard
import com.nihonlist.app.ui.components.SelectChip
import com.nihonlist.app.ui.components.SubPageBar
import com.nihonlist.app.ui.components.ToggleRow
import com.nihonlist.app.ui.nav.Routes
import com.nihonlist.app.ui.nav.back
import com.nihonlist.app.ui.nav.go
import com.nihonlist.app.ui.theme.AppType
import com.nihonlist.app.ui.theme.LocalPalette
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import ui.feice.mochi.effect.glass.LocalMochiBackdrop
import kotlin.math.roundToInt
import kotlin.random.Random

// ---------------------------------------------------------------------------
// 单词测验 / 听写 / 拼词
// ---------------------------------------------------------------------------

private data class QuizQ(val word: VocabWord, val prompt: String, val answer: String, val options: List<String>, val answerIndex: Int, val mode: String)

private fun quizDisplay(word: VocabWord): String = word.m

private fun buildWordQuestions(words: List<VocabWord>, mode: String, pool: List<VocabWord>, meaningOf: (VocabWord) -> String, count: Int = 10): List<QuizQ> {
    val rng = Random(System.nanoTime())
    val chosen = words.shuffled(rng).take(count)
    return chosen.map { w ->
        val correct = if (mode == "m2w") w.w else meaningOf(w)
        val distractors = (pool.filter { it.id != w.id }.map { if (mode == "m2w") it.w else meaningOf(it) }.distinct() - correct)
            .filter { it.isNotBlank() }.shuffled(rng).take(3)
        val options = (listOf(correct) + distractors).shuffled(rng)
        val prompt = if (mode == "m2w") meaningOf(w) else w.w
        QuizQ(w, prompt, correct, options, options.indexOf(correct), mode)
    }
}

/** 单词测验（对应 iOS Views/QuizView.swift）：范围（当前词单 / 弱项词 / 生词本 / 全部计划词）× 题型（看词选义 / 看义选词 / 听音选义）。 */
@Composable
fun QuizScreen(vm: AppViewModel, nav: NavController, scopeArg: String, modeArg: String) {
    val state by vm.state.collectAsStateWithLifecycle()
    val settings by vm.settings.collectAsStateWithLifecycle()
    val contentVersion by vm.contentVersion.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val scope = rememberCoroutineScope()
    val store = vm.store
    var scopeKey by rememberSaveable { mutableStateOf(scopeArg.ifEmpty { "list" }.let { if (it == "list" || it == "all" || it == "weak" || it == "starred") it else "list" }) }
    var modeKey by rememberSaveable { mutableStateOf(modeArg.ifEmpty { "w2m" }.let { if (it == "w2m" || it == "m2w" || it == "a2m") it else "w2m" }) }
    var started by rememberSaveable { mutableStateOf(false) }
    var seed by rememberSaveable { mutableStateOf(0) }
    var index by rememberSaveable { mutableStateOf(0) }
    var correctCount by rememberSaveable { mutableStateOf(0) }
    var selectedIndex by rememberSaveable { mutableStateOf(-1) }
    var finished by rememberSaveable { mutableStateOf(false) }
    val wrongIds = remember { mutableStateListOf<String>() }

    val pool: List<VocabWord> = remember(vm.contentVersion.value, state.wordPlans) {
        val plan = store.plan ?: return@remember emptyList()
        plan.lists.flatten().mapNotNull { store.word(it) }
    }
    val scopeWords: List<VocabWord> = remember(scopeKey, state, contentVersion) {
        when (scopeKey) {
            "weak" -> pool.filter { store.hardness(it.id) >= 2 }
            "starred" -> store.starredWordIDs().mapNotNull { store.word(it) }
            "all" -> pool
            else -> store.currentWordTask()?.let { store.visibleWords(it.listIndex) } ?: pool
        }
    }
    val questions = remember(started, seed) {
        if (!started) emptyList() else buildWordQuestions(scopeWords, modeKey, pool.ifEmpty { scopeWords }, { store.meaning(it) })
    }

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar("单词测验", onBack = { nav.back() })
        if (!started || questions.isEmpty()) {
            Column(Modifier.fillMaxSize().padding(16.dp)) {
                Text("范围", style = AppType.footnote, color = palette.secondaryText)
                Row(Modifier.padding(top = 6.dp).horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    SelectChip("当前词单", scopeKey == "list") { scopeKey = "list" }
                    SelectChip("弱项词", scopeKey == "weak") { scopeKey = "weak" }
                    SelectChip("生词本", scopeKey == "starred") { scopeKey = "starred" }
                    SelectChip("全部计划词", scopeKey == "all") { scopeKey = "all" }
                }
                val emptyHint = when (scopeKey) {
                    "weak" -> "先在单词行多点几次，把不会程度提到 2 以上。"
                    "starred" -> "生词本还是空的。"
                    "all" -> if (pool.isEmpty()) "还没有学习计划。" else ""
                    else -> "当前词单暂无单词。"
                }
                Text(if (scopeWords.isEmpty()) emptyHint else "可用单词：${scopeWords.size}", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 8.dp))
                Spacer(Modifier.height(14.dp))
                Text("题型", style = AppType.footnote, color = palette.secondaryText)
                Row(Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    SelectChip("看词选义", modeKey == "w2m") { modeKey = "w2m" }
                    SelectChip("看义选词", modeKey == "m2w") { modeKey = "m2w" }
                    SelectChip("听音选义", modeKey == "a2m") { modeKey = "a2m" }
                }
                Spacer(Modifier.height(18.dp))
                Box(
                    Modifier.fillMaxWidth().height(48.dp).clip(RoundedCornerShape(12.dp)).background(if (scopeWords.isEmpty()) palette.softFill else palette.accentFill),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        "开始测试", color = if (scopeWords.isEmpty()) palette.secondaryText else Color.White, style = AppType.calloutBold,
                        modifier = Modifier.fillMaxSize().clickable(enabled = scopeWords.isNotEmpty()) {
                            index = 0; correctCount = 0; selectedIndex = -1; wrongIds.clear(); finished = false; seed++; started = true
                        },
                    )
                }
            }
            return@Column
        }

        if (finished) {
            LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp)) {
                item {
                    Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                        Text("$correctCount / ${questions.size}", fontSize = 44.sp, fontWeight = FontWeight.Bold)
                        Text("答对 $correctCount 题", style = AppType.headline, modifier = Modifier.padding(top = 4.dp))
                        Spacer(Modifier.height(14.dp))
                    }
                }
                if (wrongIds.isNotEmpty()) {
                    item { Text("错词（${wrongIds.size}）", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(vertical = 6.dp)) }
                    items(wrongIds.toList(), key = { "w-$it" }) { id ->
                        val w = store.word(id)
                        if (w != null) {
                            SectionCard(Modifier.padding(vertical = 5.dp).clickable { nav.go(Routes.wordDetail(w.id)) }) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Column(Modifier.weight(1f)) {
                                        Text(w.w + if (w.k != w.w) "  ${w.k}" else "", style = AppType.bodyBold)
                                        Text(store.meaning(w), style = AppType.subheadline, color = palette.secondaryText, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                    }
                                    Icon(Icons.Filled.VolumeUp, contentDescription = "朗读", tint = palette.accent, modifier = Modifier.size(24.dp).clip(CircleShape).clickable { vm.speech.speak(w.k, rate = settings.speechRate) })
                                }
                            }
                        }
                    }
                }
                item {
                    Row(Modifier.fillMaxWidth().padding(top = 14.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Box(Modifier.weight(1f).height(46.dp).clip(RoundedCornerShape(12.dp)).background(palette.accentFill).clickable {
                            index = 0; correctCount = 0; selectedIndex = -1; wrongIds.clear(); finished = false; seed++
                        }, contentAlignment = Alignment.Center) { Text("再来一组", color = Color.White, style = AppType.calloutBold) }
                        Box(Modifier.weight(1f).height(46.dp).clip(RoundedCornerShape(12.dp)).background(palette.softFill).clickable { started = false; finished = false }, contentAlignment = Alignment.Center) { Text("返回", color = palette.accent, style = AppType.calloutBold) }
                    }
                }
            }
            return@Column
        }

        val q = questions[index]
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp)) {
            item {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text("第 ${index + 1} / ${questions.size} 题", style = AppType.subheadline, color = palette.secondaryText, modifier = Modifier.weight(1f))
                    Text("正确 $correctCount", style = AppType.subheadline, color = palette.doneGreen)
                }
                GrowingProgressBar(progress = (index + 1).toFloat() / questions.size, modifier = Modifier.fillMaxWidth().padding(top = 8.dp))
                SectionCard(Modifier.padding(top = 14.dp)) {
                    when (q.mode) {
                        "m2w" -> {
                            Text("看义选词", style = AppType.footnote, color = palette.secondaryText)
                            Text(q.prompt, style = AppType.title, modifier = Modifier.padding(top = 6.dp))
                        }
                        "a2m" -> {
                            Text("听音选义", style = AppType.footnote, color = palette.secondaryText)
                            Column(Modifier.fillMaxWidth().padding(top = 10.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                                Box(Modifier.size(72.dp).clip(CircleShape).background(palette.accent.copy(alpha = 0.12f)).clickable { vm.speech.speak(q.word.k, rate = settings.speechRate) }, contentAlignment = Alignment.Center) {
                                    Icon(Icons.Filled.VolumeUp, contentDescription = "播放", tint = palette.accent, modifier = Modifier.size(34.dp))
                                }
                                Text("轻点播放发音", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 8.dp))
                            }
                        }
                        else -> {
                            Text("看词选义", style = AppType.footnote, color = palette.secondaryText)
                            Text(q.word.w, style = AppType.title, modifier = Modifier.padding(top = 6.dp))
                            if (q.word.k != q.word.w) Text(q.word.k, style = AppType.subheadline, color = palette.secondaryText)
                        }
                    }
                }
                q.options.forEachIndexed { i, opt ->
                    val answered = selectedIndex >= 0
                    val bg = when {
                        !answered -> palette.card
                        i == q.answerIndex -> palette.doneGreen.copy(alpha = 0.16f)
                        i == selectedIndex -> palette.wrong.copy(alpha = 0.16f)
                        else -> palette.card
                    }
                    val border = when {
                        !answered -> palette.separator
                        i == q.answerIndex -> palette.doneGreen
                        i == selectedIndex -> palette.wrong
                        else -> palette.separator
                    }
                    Row(
                        Modifier.fillMaxWidth().padding(top = 10.dp).clip(RoundedCornerShape(12.dp)).background(bg).border(1.dp, border, RoundedCornerShape(12.dp)).clickable(enabled = !answered) {
                            selectedIndex = i
                            val ok = i == q.answerIndex
                            if (ok) correctCount++ else wrongIds.add(q.word.id)
                            scope.launch { store.recordQuizAnswer(q.word.id, ok) }
                        }.padding(horizontal = 14.dp, vertical = 13.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(("ABCD").getOrNull(i)?.toString() ?: "${i + 1}", style = AppType.subheadlineBold, color = palette.accent, modifier = Modifier.width(24.dp))
                        Text(opt, style = AppType.callout, modifier = Modifier.weight(1f))
                    }
                }
                if (selectedIndex >= 0) {
                    val last = index == questions.lastIndex
                    Box(Modifier.fillMaxWidth().padding(top = 18.dp).height(48.dp).clip(RoundedCornerShape(12.dp)).background(palette.accentFill).clickable {
                        if (last) finished = true else { index++; selectedIndex = -1 }
                    }, contentAlignment = Alignment.Center) { Text(if (last) "查看结果" else "下一题", color = Color.White, style = AppType.calloutBold) }
                }
            }
        }
    }
}

/** 听写模式（对应 iOS Views/DictationView.swift）：系统 TTS 循环播放当前词单 / 生词本单词。 */
@Composable
fun DictationScreen(vm: AppViewModel, nav: NavController) {
    val state by vm.state.collectAsStateWithLifecycle()
    val settings by vm.settings.collectAsStateWithLifecycle()
    val contentVersion by vm.contentVersion.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val backdrop = LocalMochiBackdrop.current
    val store = vm.store
    val scope = rememberCoroutineScope()
    var source by rememberSaveable { mutableStateOf("list") }
    var pos by rememberSaveable { mutableStateOf(0) }
    var playing by rememberSaveable { mutableStateOf(false) }
    var showWord by rememberSaveable { mutableStateOf(false) }
    var showMeaning by rememberSaveable { mutableStateOf(false) }
    var repeatTick by remember { mutableStateOf(0) }
    var showPlaylist by remember { mutableStateOf(false) }

    val listWords: List<VocabWord> = remember(state, contentVersion, vm.ui.value.wordViewDay) { store.visibleWords(store.replaceCurrentTaskListIndex()) }
    val words: List<VocabWord> = remember(source, listWords, state.wordStates, contentVersion) {
        if (source == "starred") store.starredWordIDs().mapNotNull { store.word(it) } else listWords
    }
    val safePos = if (words.isEmpty()) 0 else pos.coerceIn(0, words.lastIndex)
    val current = words.getOrNull(safePos)
    val title = "词单${store.replaceCurrentTaskListIndex() + 1}"

    // 播放循环：重复 N 次 → 间隔 → 自动下一题
    LaunchedEffect(playing, repeatTick, safePos, source) {
        if (!playing) return@LaunchedEffect
        val list = words
        val w = list.getOrNull(safePos) ?: run { playing = false; return@LaunchedEffect }
        while (playing) {
            for (r in 0 until settings.dictationRepeatCount.coerceIn(1, 8)) {
                vm.speech.speakWord(w, settings.vocabLibrary, settings.speechRate, background = true)
                delay(1400)
                if (settings.playMeaningInDictation) {
                    vm.speech.speak(store.meaning(w), rate = settings.speechRate, background = true)
                    delay(1400)
                }
                if (!playing) break
            }
            if (!playing) break
            delay((settings.dictationInterval * 1000).toLong().coerceAtLeast(500))
            if (!settings.dictationAutoNext) break
            val next = safePos + 1
            if (next >= list.size) {
                if (settings.dictationLoopPlaylist) pos = 0 else { playing = false; break }
                if (!settings.dictationLoopPlaylist) break
            } else pos = next
            break // pos 变化会触发新的 LaunchedEffect 继续播放
        }
    }

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar("$title · 听写", onBack = { nav.back(); vm.speech.stop() })
        if (words.isEmpty()) {
            EmptyHint("当前词单没有可播放的单词")
            return@Column
        }
        Column(Modifier.fillMaxSize().padding(horizontal = 16.dp)) {
            Row(Modifier.padding(vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                SelectChip("当前词单", source == "list") { source = "list"; pos = 0; playing = false }
                SelectChip("生词本（${store.starredWordIDs().size}）", source == "starred") { source = "starred"; pos = 0; playing = false }
            }
            SectionCard(Modifier.fillMaxWidth()) {
                Text("${safePos + 1} / ${words.size}", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.fillMaxWidth(), textAlign = TextAlign.Center)
                Column(Modifier.fillMaxWidth().padding(vertical = 20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    // 当前单词 / 释义（轻点显示）
                    val w = current
                    if (w != null) {
                        if (settings.dictationContentMode != com.nihonlist.app.data.DisplayMode.CHINESE_ONLY || showWord) Box(
                            Modifier.clip(RoundedCornerShape(10.dp)).clickable { showWord = !showWord }.padding(horizontal = 10.dp, vertical = 6.dp),
                        ) {
                            if (showWord) {
                                Text(w.w, fontSize = 30.sp, fontWeight = FontWeight.Bold)
                                if (w.k != w.w) Text(w.k, fontSize = 15.sp, color = palette.secondaryText)
                            } else {
                                Text("轻点显示单词", style = AppType.headline, color = palette.accent)
                            }
                        }
                        Spacer(Modifier.height(10.dp))
                        if (settings.dictationContentMode != com.nihonlist.app.data.DisplayMode.JAPANESE_ONLY || showMeaning) Box(Modifier.clip(RoundedCornerShape(10.dp)).clickable { showMeaning = !showMeaning }.padding(horizontal = 10.dp, vertical = 6.dp)) {
                            if (showMeaning) Text(store.meaning(w), style = AppType.body, textAlign = TextAlign.Center)
                            else Text("轻点显示释义", style = AppType.headline, color = palette.accent)
                        }
                        Spacer(Modifier.height(16.dp))
                        Row(horizontalArrangement = Arrangement.spacedBy(18.dp), verticalAlignment = Alignment.CenterVertically) {
                            GlassIconButton(backdrop, Icons.Filled.SkipPrevious, "上一题", { pos = (safePos - 1).coerceAtLeast(0); repeatTick++ }, size = 46.dp)
                            GlassIconButton(backdrop, if (playing) Icons.Filled.Pause else Icons.Filled.PlayArrow, if (playing) "暂停" else "播放", {
                                if (playing) { playing = false; vm.speech.stop() } else { playing = true; repeatTick++ }
                            }, size = 64.dp, tint = palette.accent)
                            GlassIconButton(backdrop, Icons.Filled.SkipNext, "下一题", { pos = (safePos + 1).coerceAtMost(words.size - 1); repeatTick++ }, size = 46.dp)
                        }
                        Spacer(Modifier.height(14.dp))
                        Row(horizontalArrangement = Arrangement.spacedBy(20.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text("随机", style = AppType.subheadline, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable {
                                if (words.size > 1) { var n = safePos; while (n == safePos) n = (0 until words.size).random(); pos = n; repeatTick++ }
                            }.padding(6.dp))
                            Text("播放列表", style = AppType.subheadline, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { showPlaylist = true }.padding(6.dp))
                            Text("重播", style = AppType.subheadline, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { repeatTick++ }.padding(6.dp))
                        }
                    }
                }
                GrowingProgressBar(progress = if (words.isEmpty()) 0f else (safePos + 1).toFloat() / words.size, modifier = Modifier.fillMaxWidth())
            }

            LazyColumn(Modifier.fillMaxSize().padding(top = 10.dp), contentPadding = PaddingValues(bottom = 30.dp)) {
                item {
                    SectionCard {
                        Text("播放设置", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(bottom = 6.dp))
                        Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text("单词重复次数：${settings.dictationRepeatCount}", style = AppType.body, modifier = Modifier.weight(1f))
                            StepperButton(Icons.Filled.Remove, enabled = settings.dictationRepeatCount > 1) { vm.store.updateSettings { it.copy(dictationRepeatCount = (it.dictationRepeatCount - 1).coerceAtLeast(1)) } }
                            Text("${settings.dictationRepeatCount}", style = AppType.body, modifier = Modifier.width(30.dp), textAlign = TextAlign.Center)
                            StepperButton(Icons.Filled.Add, enabled = settings.dictationRepeatCount < 8) { vm.store.updateSettings { it.copy(dictationRepeatCount = (it.dictationRepeatCount + 1).coerceAtMost(8)) } }
                        }
                        Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text("单词间隔：${settings.dictationInterval.roundToInt()} 秒", style = AppType.body, modifier = Modifier.weight(1f))
                            StepperButton(Icons.Filled.Remove, enabled = settings.dictationInterval > 1.0) { vm.store.updateSettings { it.copy(dictationInterval = (it.dictationInterval - 0.5).coerceAtLeast(1.0)) } }
                            Text("${settings.dictationInterval.roundToInt()}", style = AppType.body, modifier = Modifier.width(30.dp), textAlign = TextAlign.Center)
                            StepperButton(Icons.Filled.Add, enabled = settings.dictationInterval < 15.0) { vm.store.updateSettings { it.copy(dictationInterval = (it.dictationInterval + 0.5).coerceAtMost(15.0)) } }
                        }
                        ToggleRow("自动播放下一个", settings.dictationAutoNext, { v -> vm.store.updateSettings { it.copy(dictationAutoNext = v) } })
                        ToggleRow("循环播放", settings.dictationLoopPlaylist, { v -> vm.store.updateSettings { it.copy(dictationLoopPlaylist = v) } })
                        ToggleRow("播放中文释义", settings.playMeaningInDictation, { v -> vm.store.updateSettings { it.copy(playMeaningInDictation = v) } })
                        Text("显示内容", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 10.dp, bottom = 4.dp))
                        Text("单语显示", style = AppType.body, modifier = Modifier.padding(vertical = 4.dp))
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            SelectChip("双语", settings.dictationContentMode == com.nihonlist.app.data.DisplayMode.BILINGUAL) { vm.store.updateSettings { it.copy(dictationContentMode = com.nihonlist.app.data.DisplayMode.BILINGUAL) } }
                            SelectChip(com.nihonlist.app.data.DisplayMode.JAPANESE_ONLY.title, settings.dictationContentMode == com.nihonlist.app.data.DisplayMode.JAPANESE_ONLY) { vm.store.updateSettings { it.copy(dictationContentMode = com.nihonlist.app.data.DisplayMode.JAPANESE_ONLY) } }
                            SelectChip(com.nihonlist.app.data.DisplayMode.CHINESE_ONLY.title, settings.dictationContentMode == com.nihonlist.app.data.DisplayMode.CHINESE_ONLY) { vm.store.updateSettings { it.copy(dictationContentMode = com.nihonlist.app.data.DisplayMode.CHINESE_ONLY) } }
                        }
                    }
                    Text("切到桌面或锁屏后继续播放", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(horizontal = 4.dp, vertical = 8.dp))
                }
            }
        }
    }
    if (showPlaylist) androidx.compose.material3.AlertDialog(
        onDismissRequest = { showPlaylist = false }, title = { Text("播放列表（${words.size}）") },
        text = {
            LazyColumn(Modifier.heightIn(max = 380.dp)) {
                itemsIndexed(words) { i, w ->
                    val cur = i == safePos
                    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(8.dp)).background(if (cur) palette.accent.copy(alpha = 0.14f) else Color.Transparent).clickable {
                        showPlaylist = false; pos = i; showWord = false; showMeaning = false; repeatTick++
                    }.padding(horizontal = 10.dp, vertical = 9.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text("${i + 1}", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.width(34.dp))
                        Text(w.w, style = AppType.body, color = if (cur) palette.accent else androidx.compose.material3.LocalContentColor.current, modifier = Modifier.weight(1f))
                        if (cur) Text("播放中", style = AppType.caption, color = palette.accent)
                    }
                }
            }
        },
        confirmButton = { Text("完成", color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { showPlaylist = false }.padding(8.dp)) }
    )

}

/** 当前任务对应的词单序号（听写 / 拼词入口用）。 */
private fun com.nihonlist.app.AppStore.replaceCurrentTaskListIndex(): Int = currentWordTask()?.listIndex ?: 0

/** 拼词练习（对应 iOS Views/SpellingView.swift）：看释义拼假名（総仮名）或汉字表記，支持输入与点选。 */
@Composable
fun SpellingScreen(vm: AppViewModel, nav: NavController) {
    val state by vm.state.collectAsStateWithLifecycle()
    val settings by vm.settings.collectAsStateWithLifecycle()
    val contentVersion by vm.contentVersion.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val scope = rememberCoroutineScope()
    val store = vm.store
    var scopeKey by rememberSaveable { mutableStateOf("list") }
    var formName by rememberSaveable { mutableStateOf(SpellingForm.KANA.name) }
    var inputMode by rememberSaveable { mutableStateOf("tap") } // tap / type
    var started by rememberSaveable { mutableStateOf(false) }
    var seed by rememberSaveable { mutableStateOf(0) }
    var index by rememberSaveable { mutableStateOf(0) }
    val picked = remember { mutableStateListOf<Int>() }
    var typed by remember { mutableStateOf("") }
    var checked by remember { mutableStateOf(false) }
    var correctCount by rememberSaveable { mutableStateOf(0) }
    var wrongCount by rememberSaveable { mutableStateOf(0) }
    var finished by rememberSaveable { mutableStateOf(false) }
    var showHint by remember { mutableStateOf(false) }
    val form = SpellingForm.valueOf(formName)

    val pool: List<VocabWord> = remember(vm.contentVersion.value, state.wordPlans) {
        val plan = store.plan ?: return@remember emptyList()
        plan.lists.flatten().mapNotNull { store.word(it) }
    }
    val scopeWords: List<VocabWord> = remember(scopeKey, state, contentVersion) {
        when (scopeKey) {
            "weak" -> pool.filter { store.hardness(it.id) >= 2 }
            "starred" -> store.starredWordIDs().mapNotNull { store.word(it) }
            else -> store.currentWordTask()?.let { store.visibleWords(it.listIndex) } ?: pool
        }
    }
    val queue = remember(started, seed, formName) {
        if (!started) emptyList() else scopeWords.filter { form.targetText(it).isNotBlank() }.shuffled().take(10)
    }

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar("拼词模式", onBack = { nav.back() })
        if (!started || queue.isEmpty()) {
            Column(Modifier.fillMaxSize().padding(16.dp)) {
                Text("范围", style = AppType.footnote, color = palette.secondaryText)
                Row(Modifier.padding(top = 6.dp).horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    SelectChip("当前词单", scopeKey == "list") { scopeKey = "list" }
                    SelectChip("弱项词", scopeKey == "weak") { scopeKey = "weak" }
                    SelectChip("生词本", scopeKey == "starred") { scopeKey = "starred" }
                }
                val emptyHint = when (scopeKey) {
                    "weak" -> "请先将单词不熟程度标记到 2 以上。"
                    "starred" -> "生词本中已无可用单词。"
                    else -> "当前词单暂无单词。"
                }
                Text(if (scopeWords.isEmpty()) emptyHint else "共 ${scopeWords.size} 个单词", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 8.dp))
                SectionCard(Modifier.padding(top = 14.dp)) {
                    Text("拼词设置", style = AppType.footnote, color = palette.secondaryText)
                    Row(Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        SelectChip("総仮名", formName == SpellingForm.KANA.name) { formName = SpellingForm.KANA.name }
                        SelectChip("漢字表記", formName == SpellingForm.JAPANESE.name) { formName = SpellingForm.JAPANESE.name }
                    }
                    Row(Modifier.padding(top = 10.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        SelectChip("点选", inputMode == "tap") { inputMode = "tap" }
                        SelectChip("输入", inputMode == "type") { inputMode = "type" }
                    }
                }
                Spacer(Modifier.height(16.dp))
                Box(Modifier.fillMaxWidth().height(48.dp).clip(RoundedCornerShape(12.dp)).background(if (scopeWords.isEmpty()) palette.softFill else palette.accentFill), contentAlignment = Alignment.Center) {
                    Text(
                        "开始拼词", color = if (scopeWords.isEmpty()) palette.secondaryText else Color.White, style = AppType.calloutBold,
                        modifier = Modifier.fillMaxSize().clickable(enabled = scopeWords.isNotEmpty()) {
                            index = 0; correctCount = 0; wrongCount = 0; picked.clear(); typed = ""; checked = false; showHint = false; finished = false; seed++; started = true
                        },
                    )
                }
            }
            return@Column
        }
        if (finished) {
            Column(Modifier.fillMaxSize().padding(24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                Text("拼词练习完成", style = AppType.title)
                Text("正确 $correctCount 题 · 错误 $wrongCount 次", style = AppType.subheadline, color = palette.secondaryText, modifier = Modifier.padding(top = 6.dp))
                Spacer(Modifier.height(20.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxWidth()) {
                    Box(Modifier.weight(1f).height(46.dp).clip(RoundedCornerShape(12.dp)).background(palette.accentFill).clickable {
                        index = 0; correctCount = 0; wrongCount = 0; picked.clear(); typed = ""; checked = false; showHint = false; finished = false; seed++
                    }, contentAlignment = Alignment.Center) { Text("再来一轮", color = Color.White, style = AppType.calloutBold) }
                    Box(Modifier.weight(1f).height(46.dp).clip(RoundedCornerShape(12.dp)).background(palette.softFill).clickable { started = false; finished = false }, contentAlignment = Alignment.Center) { Text("返回", color = palette.accent, style = AppType.calloutBold) }
                }
            }
            return@Column
        }

        val word = queue[index]
        val target = form.targetText(word).trim()
        val chars = remember(target, index) { target.toList() }
        val normalize: (String) -> String = { s -> form.normalizedAnswer(s) }
        val poolChars = remember(target, index, inputMode) {
            if (inputMode != "tap") emptyList()
            else {
                val list = chars.toMutableList()
                val distractorPool = scopeWords.flatMap { it.w.toList() + it.k.toList() }.distinct()
                var guard = 0
                while (list.size < chars.size + 4 && guard < 200) {
                    guard++
                    if (distractorPool.isNotEmpty()) list.add(distractorPool[Random.nextInt(distractorPool.size)])
                }
                list.shuffled()
            }
        }
        val pickedText = picked.mapNotNull { poolChars.getOrNull(it) }.joinToString("")
        val currentText = if (inputMode == "type") typed else pickedText

        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp)) {
            item {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text("第 ${index + 1} / ${queue.size} 题", style = AppType.subheadline, color = palette.secondaryText, modifier = Modifier.weight(1f))
                    Text("正确 $correctCount", style = AppType.subheadline, color = palette.doneGreen)
                }
                GrowingProgressBar(progress = (index + 1).toFloat() / queue.size, modifier = Modifier.fillMaxWidth().padding(top = 8.dp))
                SectionCard(Modifier.padding(top = 14.dp)) {
                    Text(store.meaning(word), style = AppType.title, modifier = Modifier.fillMaxWidth(), textAlign = TextAlign.Center)
                    if (form == SpellingForm.JAPANESE && word.k.isNotEmpty()) {
                        Text(word.k, style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.fillMaxWidth().padding(top = 4.dp), textAlign = TextAlign.Center)
                    }
                    val kindLabel = if (form == SpellingForm.KANA) "输入総仮名" else "输入漢字表記"
                    Text("${form.title} · ${if (inputMode == "type") kindLabel else "按顺序点选"} · 共 ${chars.size} 个字符", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.fillMaxWidth().padding(top = 10.dp), textAlign = TextAlign.Center)
                    if (showHint) {
                        Text("提示：首字为「${chars.firstOrNull() ?: ""}」，共 ${chars.size} 个字符", style = AppType.footnote, color = palette.accent, modifier = Modifier.fillMaxWidth().padding(top = 6.dp), textAlign = TextAlign.Center)
                    }
                    Box(Modifier.fillMaxWidth().padding(top = 10.dp).clip(RoundedCornerShape(10.dp)).background(palette.softFill).padding(vertical = 12.dp), contentAlignment = Alignment.Center) {
                        val shown = if (checked) target else currentText
                        val color = when {
                            !checked -> if (inputMode == "type") Color.Unspecified else palette.accent
                            normalize(currentText) == normalize(target) -> palette.doneGreen
                            else -> palette.wrong
                        }
                        Text(
                            if (shown.isEmpty() && inputMode == "tap") chars.indices.joinToString(" ") { "＿" } else shown.ifEmpty { "＿＿＿" },
                            fontSize = 24.sp, fontWeight = FontWeight.Medium, color = color, textAlign = TextAlign.Center,
                        )
                    }
                    if (checked) {
                        val ok = normalize(currentText) == normalize(target)
                        Text(if (ok) "✓ 正确：$target" else "✗ 参考答案：$target（你的答案：${currentText.ifEmpty { "空" }}）", style = AppType.subheadlineBold, color = if (ok) palette.doneGreen else palette.wrong, modifier = Modifier.fillMaxWidth().padding(top = 8.dp), textAlign = TextAlign.Center)
                        if (ok) {
                            vm.speech.speakWord(word, settings.vocabLibrary, settings.speechRate)
                        } else if (word.k.isNotEmpty()) {
                            Text("读音：${word.k}", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.fillMaxWidth().padding(top = 4.dp), textAlign = TextAlign.Center)
                        }
                    }
                }
                if (!checked) {
                    if (inputMode == "type") {
                        OutlinedTextField(
                            value = typed, onValueChange = { typed = it }, singleLine = true,
                            placeholder = { Text(if (form == SpellingForm.KANA) "输入仮名…" else "输入漢字…") },
                            textStyle = TextStyle(fontSize = 20.sp, textAlign = TextAlign.Center),
                            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                            keyboardActions = KeyboardActions(onDone = {
                                if (typed.isNotBlank()) {
                                    checked = true
                                    if (normalize(typed) == normalize(target)) correctCount++ else wrongCount++
                                }
                            }),
                            modifier = Modifier.fillMaxWidth().padding(top = 10.dp),
                        )
                        Text("点「检查」或回车提交。", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 6.dp))
                    } else {
                        Text("按顺序点选。", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 8.dp))
                        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            poolChars.forEachIndexed { pi, ch ->
                                val usedInAnswer = pickedText.count { it == ch }
                                val maxUse = poolChars.count { it == ch } - usedInAnswer
                                Box(
                                    Modifier.size(46.dp).clip(RoundedCornerShape(10.dp)).background(if (maxUse <= 0) palette.softFill.copy(alpha = 0.4f) else palette.card)
                                        .border(1.dp, palette.separator, RoundedCornerShape(10.dp)).clickable(enabled = maxUse > 0) { picked.add(pi) },
                                    contentAlignment = Alignment.Center,
                                ) { Text(ch.toString(), fontSize = 22.sp, color = if (maxUse <= 0) palette.tertiaryText else Color.Unspecified) }
                            }
                        }
                        Row(Modifier.padding(top = 10.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            SelectChip("删除", false) { if (picked.isNotEmpty()) picked.removeAt(picked.lastIndex) }
                            SelectChip("清空", false) { picked.clear() }
                        }
                    }
                    Row(Modifier.padding(top = 10.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        SelectChip("提示", showHint) { showHint = true }
                        SelectChip("显示答案", checked) {
                            checked = true; wrongCount += 0
                        }
                    }
                    val canCheck = currentText.isNotBlank() && currentText.length == chars.size
                    Box(Modifier.fillMaxWidth().padding(top = 12.dp).height(48.dp).clip(RoundedCornerShape(12.dp)).background(if (canCheck) palette.accentFill else palette.softFill).clickable(enabled = canCheck) {
                        checked = true
                        val ok = normalize(currentText) == normalize(target)
                        if (ok) correctCount++ else wrongCount++
                    }, contentAlignment = Alignment.Center) {
                        Text("检查", color = if (canCheck) Color.White else palette.secondaryText, style = AppType.calloutBold)
                    }
                } else {
                    val ok = normalize(currentText) == normalize(target)
                    Box(Modifier.fillMaxWidth().padding(top = 14.dp).height(48.dp).clip(RoundedCornerShape(12.dp)).background(palette.accentFill).clickable {
                        val last = index == queue.lastIndex
                        if (last) finished = true else { index++; picked.clear(); typed = ""; checked = false; showHint = false }
                    }, contentAlignment = Alignment.Center) {
                        Text(if (index == queue.lastIndex) "查看结果" else if (ok) "下一题" else "继续下一题", color = Color.White, style = AppType.calloutBold)
                    }
                }
            }
        }
    }
}
