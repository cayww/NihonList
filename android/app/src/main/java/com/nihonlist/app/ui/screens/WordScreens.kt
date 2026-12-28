package com.nihonlist.app.ui.screens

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
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Grade
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.StarBorder
import androidx.compose.material.icons.filled.VolumeUp
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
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
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.nihonlist.app.AppViewModel
import com.nihonlist.app.data.GrammarPoint
import com.nihonlist.app.data.JLPTLevel
import com.nihonlist.app.data.Sentence
import com.nihonlist.app.data.SearchTextNormalizer
import com.nihonlist.app.data.VocabLibrary
import com.nihonlist.app.data.VocabWord
import com.nihonlist.app.data.WrongBookEntry
import com.nihonlist.app.data.AIService
import com.nihonlist.app.ui.components.BadgeTag
import com.nihonlist.app.ui.components.EmptyHint
import com.nihonlist.app.ui.components.GlassIconButton
import com.nihonlist.app.ui.components.SectionCard
import com.nihonlist.app.ui.components.SelectChip
import com.nihonlist.app.ui.components.SubPageBar
import com.nihonlist.app.ui.nav.Routes
import com.nihonlist.app.ui.nav.back
import com.nihonlist.app.ui.nav.go
import com.nihonlist.app.ui.theme.AppType
import com.nihonlist.app.ui.theme.LocalPalette
import kotlinx.coroutines.launch
import ui.feice.mochi.effect.glass.LocalMochiBackdrop

/** 单词详情（对应 iOS Views/DictionarySheet.swift）。 */
@Composable
fun WordDetailScreen(vm: AppViewModel, nav: NavController, wordId: String) {
    val state by vm.state.collectAsStateWithLifecycle()
    val settings by vm.settings.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val backdrop = LocalMochiBackdrop.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val store = vm.store
    val word = store.word(wordId)
    if (word == null) {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            SubPageBar("单词详情", onBack = { nav.back() })
            EmptyHint("未找到该单词")
        }
        return
    }
    val ws = state.wordStates[wordId]
    val starred = ws?.starredAt != null
    val hardness = ws?.hardness ?: 0
    val knownIdx = store.knownListIndex(wordId)
    val meaning = store.meaning(word)
    var editing by rememberSaveable { mutableStateOf(false) }
    var aiLoading by remember { mutableStateOf(false) }
    var noteEditing by remember { mutableStateOf(false) }
    val aiKey = "word:${word.id}"
    val ai = state.aiExplanations[aiKey]
    val note = state.notes[aiKey]

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar(title = "单词详情", onBack = { nav.back() }, actions = {
            GlassIconButton(backdrop, if (starred) Icons.Filled.Star else Icons.Filled.StarBorder, "生词本", {
                vm.launch { store.toggleStar(wordId) }
            }, tint = if (starred) palette.accent else null, size = 34.dp)
        })
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp)) {
            item(key = "head") {
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(vertical = 8.dp)) {
                    Column(Modifier.weight(1f)) {
                        Text(word.w, fontSize = 32.sp, fontWeight = FontWeight.Bold)
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            if (word.k != word.w) Text(word.k, fontSize = 17.sp, color = palette.secondaryText)
                            word.a?.trim()?.takeIf { it.isNotEmpty() }?.let { Text(it, fontSize = 17.sp, fontWeight = FontWeight.Medium, color = palette.accent) }
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.padding(top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                            word.l.takeIf { it.isNotEmpty() }?.let { BadgeTag(it) }
                            word.fr?.let { Text("词频 #$it", style = AppType.caption, color = palette.secondaryText) }
                            if (knownIdx != null) Text("已掌握 · 词单${knownIdx + 1}", style = AppType.caption, color = palette.doneGreen)
                        }
                    }
                    GlassIconButton(backdrop, Icons.Filled.VolumeUp, "朗读", { vm.speech.speakWord(word, settings.vocabLibrary, settings.speechRate) }, size = 44.dp, tint = palette.accent)
                }
                SectionCard {
                    Text("释义", style = AppType.footnote, color = palette.secondaryText)
                    Text(meaning, style = AppType.title, modifier = Modifier.padding(top = 4.dp))
                    if (!ws?.meaningOverride.isNullOrEmpty()) Text("（自定义释义）", style = AppType.caption, color = palette.secondaryText)
                    Spacer(Modifier.height(10.dp))
                    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        SelectChip("编辑释义", false) { editing = true }
                        SelectChip(if (starred) "移出生词本" else "加入生词本", starred) { vm.launch { store.toggleStar(wordId) } }
                        if (knownIdx != null) SelectChip("取消已掌握", true) { vm.launch { store.cancelKnown(wordId) } }
                        SelectChip(if (aiLoading) "AI 思考中…" else "AI 释义", ai != null) {
                            if (!aiLoading) {
                                aiLoading = true
                                scope.launch {
                                    val res = AIService.explainWord(word, meaning, store.currentSettings)
                                    res.onSuccess { content -> store.putAIExplanation(aiKey, "word", wordId, content, store.currentSettings.aiProvider.title, store.currentSettings.aiModel) }
                                        .onFailure { store.showToast(it.message ?: "AI 请求失败") }
                                    aiLoading = false
                                }
                            }
                        }
                    }
                    Spacer(Modifier.height(10.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text("不会程度 $hardness", style = AppType.subheadline, color = palette.secondaryText, modifier = Modifier.weight(1f))
                        SelectChip("−1", false) { vm.launch { store.adjustHardness(wordId, -1) } }
                        Spacer(Modifier.width(6.dp))
                        SelectChip("+1", false) { vm.launch { store.adjustHardness(wordId, 1) } }
                        Spacer(Modifier.width(6.dp))
                        SelectChip("掌握", knownIdx != null) {
                            vm.launch { if (knownIdx != null) store.cancelKnown(wordId) else store.markKnown(wordId, (store.currentWordTask()?.listIndex ?: 0)) }
                        }
                    }
                }
            }
            if (ai != null) {
                item(key = "ai") {
                    SectionCard(Modifier.padding(top = 12.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(Icons.Filled.AutoAwesome, contentDescription = null, tint = Color(0xFF8B5CF6), modifier = Modifier.size(16.dp))
                            Spacer(Modifier.width(6.dp))
                            Text("AI 释义", style = AppType.headline, modifier = Modifier.weight(1f))
                            Text("重新生成", style = AppType.footnote, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable {
                                if (!aiLoading) {
                                    aiLoading = true
                                    scope.launch {
                                        AIService.explainWord(word, meaning, store.currentSettings)
                                            .onSuccess { c -> store.putAIExplanation(aiKey, "word", wordId, c, store.currentSettings.aiProvider.title, store.currentSettings.aiModel) }
                                            .onFailure { store.showToast(it.message ?: "AI 请求失败") }
                                        aiLoading = false
                                    }
                                }
                            })
                        }
                        Text(ai.content, style = AppType.subheadline, modifier = Modifier.padding(top = 8.dp))
                        Text("${ai.provider ?: ""} · ${ai.model ?: ""}", style = AppType.caption, color = palette.tertiaryText, modifier = Modifier.padding(top = 6.dp))
                    }
                }
            }
            word.s?.takeIf { it.isNotEmpty() }?.let { sentences ->
                item(key = "examples") {
                    SectionCard(Modifier.padding(top = 12.dp)) {
                        Text("例句", style = AppType.headline)
                        sentences.forEachIndexed { i, s ->
                            SentenceRow(s) { vm.speech.speakExample(s.j, com.nihonlist.app.util.GrammarSpeech.exampleText(s.j), com.nihonlist.app.util.ExampleKind.EXAMPLES, settings.speechRate) }
                            if (i != sentences.lastIndex) Spacer(Modifier.height(10.dp))
                        }
                    }
                }
            }
            if (settings.enabledDictionaries.isNotEmpty()) {
                item(key = "dicts") {
                    SectionCard(Modifier.padding(top = 12.dp)) {
                        Text("在线词典", style = AppType.headline)
                        Row(Modifier.padding(top = 8.dp).horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            settings.enabledDictionaries.forEach { dict ->
                                SelectChip(dict.name, false) {
                                    val url = dict.url.replace("@word@", Uri.encode(word.w))
                                    runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
                                }
                            }
                        }
                    }
                }
            }
            item(key = "note") {
                SectionCard(Modifier.padding(top = 12.dp, bottom = 30.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text("笔记", style = AppType.headline, modifier = Modifier.weight(1f))
                        Text(if (note == null) "添加" else "编辑", style = AppType.footnote, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable { noteEditing = true })
                    }
                    Text(note?.content?.ifEmpty { "（空）" } ?: "还没有笔记，点为该单词添加一条笔记。", style = AppType.subheadline, color = if (note == null) palette.secondaryText else Color.Unspecified, modifier = Modifier.padding(top = 6.dp))
                }
            }
        }
    }

    if (editing) {
        var text by remember { mutableStateOf(ws?.meaningOverride ?: "") }
        val base = word.m
        AlertDialog(
            onDismissRequest = { editing = false },
            containerColor = palette.card,
            title = { Text("编辑释义", style = AppType.headline) },
            text = {
                Column {
                    Text("原释义：$base", style = AppType.footnote, color = palette.secondaryText)
                    Spacer(Modifier.height(8.dp))
                    OutlinedTextField(value = text, onValueChange = { text = it }, placeholder = { Text(base) }, minLines = 2)
                }
            },
            confirmButton = { TextButton(onClick = { vm.launch { store.setWordMeaning(word, text) }; editing = false }) { Text("保存", color = palette.accent) } },
            dismissButton = { TextButton(onClick = { editing = false }) { Text("取消", color = palette.secondaryText) } },
        )
    }
    if (noteEditing) {
        var text by remember { mutableStateOf(note?.content ?: "") }
        AlertDialog(
            onDismissRequest = { noteEditing = false },
            containerColor = palette.card,
            title = { Text("笔记 · ${word.w}", style = AppType.headline) },
            text = { OutlinedTextField(value = text, onValueChange = { text = it }, minLines = 4, placeholder = { Text("写下记忆点、例句或易混词…") }) },
            confirmButton = {
                TextButton(onClick = {
                    vm.launch { if (text.isBlank()) store.deleteNote(aiKey) else store.saveNote(aiKey, (note ?: com.nihonlist.app.data.UserNote()).copy(content = text)) }
                    noteEditing = false
                }) { Text("保存", color = palette.accent) }
            },
            dismissButton = { TextButton(onClick = { noteEditing = false }) { Text("取消", color = palette.secondaryText) } },
        )
    }
}

@Composable
fun SentenceRow(s: Sentence, onClick: () -> Unit) {
    val palette = LocalPalette.current
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(8.dp)).clickable(onClick = onClick).padding(vertical = 2.dp)) {
        Text(s.j, style = AppType.body)
        if (!s.r.isNullOrEmpty()) Text(s.r, style = AppType.footnote, color = palette.secondaryText)
        Text(s.z, style = AppType.subheadline, color = palette.secondaryText)
    }
}

/** 生词本（对应 iOS Views/WordbookView.swift）。 */
@Composable
fun WordbookScreen(vm: AppViewModel, nav: NavController) {
    val state by vm.state.collectAsStateWithLifecycle()
    val settings by vm.settings.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val store = vm.store
    val ids = remember(state.wordStates) { store.starredWordIDs() }
    val words = remember(state.wordStates, vm.contentVersion.value) { ids.mapNotNull { store.word(it) } }

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar(title = "生词本（${words.size}）", onBack = { nav.back() }, actions = {
            Text("听写", style = AppType.subheadline, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable { nav.go(Routes.DICTATION) }.padding(horizontal = 8.dp, vertical = 6.dp))
        })
        if (words.isEmpty()) {
            EmptyHint("生词本为空。\n在词单或单词详情里点 ☆ 即可把单词加入生词本。")
        } else {
            LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 6.dp)) {
                items(words, key = { it.id }) { word ->
                    val display = store.meaning(word)
                    val hardness = store.hardness(word.id)
                    Row(Modifier.fillMaxWidth().padding(vertical = 2.dp), verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.weight(1f)) {
                            WordRow(
                                index = 0, word = word, display = display, hardness = hardness,
                                mode = settings.displayMode, singleStyle = settings.singleStyle, revealed = true,
                                onTap = { vm.speech.speakWord(word, settings.vocabLibrary, settings.speechRate) },
                                onLongPress = { nav.go(Routes.wordDetail(word.id)) },
                                onRevealToggle = {},
                            )
                        }
                        Icon(
                            Icons.Filled.Star, contentDescription = "移出生词本", tint = palette.accent,
                            modifier = Modifier.size(30.dp).clip(RoundedCornerShape(8.dp)).clickable { vm.launch { store.toggleStar(word.id) } }.padding(5.dp),
                        )
                    }
                }
            }
        }
    }
}

/** 已掌握列表（对应 iOS Views/KnownListView.swift）：按词单分组，支持恢复到原词单。 */
@Composable
fun KnownListScreen(vm: AppViewModel, nav: NavController, listIndex: Int?) {
    val state by vm.state.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val store = vm.store
    val plan = store.plan
    val groups: List<Pair<Int, List<VocabWord>>> = remember(state.wordPlans, plan, vm.contentVersion.value) {
        val p = plan ?: return@remember emptyList()
        p.known.entries.mapNotNull { (k, ids) ->
            val idx = k.toIntOrNull() ?: return@mapNotNull null
            if (listIndex != null && idx != listIndex) return@mapNotNull null
            val ws = ids.mapNotNull { store.word(it) }
            if (ws.isEmpty()) null else idx to ws
        }.sortedBy { it.first }
    }
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar(title = if (listIndex != null) "已掌握 · 词单${listIndex + 1}" else "已掌握", onBack = { nav.back() })
        if (groups.isEmpty()) EmptyHint("还没有标记为「已掌握」的单词。\n在单词详情里点「掌握」即可移入这里。")
        else LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 6.dp)) {
            groups.forEach { (idx, words) ->
                item(key = "h-$idx") { Text("词单${idx + 1} · ${words.size} 词", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(vertical = 6.dp)) }
                items(words, key = { it.id }) { w ->
                    Row(Modifier.fillMaxWidth().padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(w.w + if (w.k != w.w) "  ${w.k}" else "", style = AppType.body)
                            Text(w.m, style = AppType.footnote, color = palette.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                        Text("恢复", style = AppType.subheadline, color = palette.accent, modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable { vm.launch { store.restoreKnown(w.id, idx) } }.padding(6.dp))
                    }
                }
            }
        }
    }
}

/** 错题本 / 收藏本（对应 iOS Views/WrongBookView.swift）。 */
@Composable
fun WrongBookScreen(vm: AppViewModel, nav: NavController, initialTab: String = "wrong") {
    val state by vm.state.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    var tab by rememberSaveable { mutableStateOf(initialTab) }
    val entries = state.wrongBook.filter { if (tab == "wrong") !it.isFavorite else it.isFavorite }
    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar("错题本", onBack = { nav.back() })
        Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            SelectChip("错题本", tab == "wrong") { tab = "wrong" }
            SelectChip("收藏本", tab == "favorite") { tab = "favorite" }
        }
        if (entries.isEmpty()) {
            EmptyHint(if (tab == "wrong") "暂无错题。\n真题练习中答错的题目会自动收录到这里。" else "暂无收藏。\n在真题练习里收藏的题目会出现在这里。")
        } else {
            LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 6.dp)) {
                items(entries, key = { it.id }) { entry -> WrongEntryCard(entry) { vm.launch { vm.store.deleteWrongBookEntry(entry.id) } } }
            }
        }
    }
}

@Composable
private fun WrongEntryCard(entry: WrongBookEntry, onDelete: () -> Unit) {
    val palette = LocalPalette.current
    var expanded by rememberSaveable(entry.id) { mutableStateOf(false) }
    SectionCard(Modifier.padding(vertical = 5.dp).clickable { expanded = !expanded }) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("${entry.examTag ?: "JLPT"} · ${entry.examTitle ?: entry.examKey ?: ""}", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.weight(1f))
            Icon(Icons.Filled.Delete, contentDescription = "删除", tint = palette.secondaryText, modifier = Modifier.size(18.dp).clickable(onClick = onDelete))
        }
        if (!entry.stem.isNullOrEmpty()) Text(entry.stem, style = AppType.body, modifier = Modifier.padding(top = 6.dp))
        if (!entry.material.isNullOrEmpty()) Text(entry.material, style = AppType.subheadline, color = palette.secondaryText, modifier = Modifier.padding(top = 4.dp), maxLines = if (expanded) 20 else 3, overflow = TextOverflow.Ellipsis)
        val options = entry.options.orEmpty()
        options.forEachIndexed { i, opt ->
            val color = when {
                !expanded -> Color.Unspecified
                i == entry.correctIndex -> palette.doneGreen
                i == entry.selectedIndex -> palette.wrong
                else -> Color.Unspecified
            }
            Text("${i + 1}. $opt", style = AppType.subheadline, color = color, modifier = Modifier.padding(top = 4.dp))
        }
        if (expanded && !entry.analysis.isNullOrEmpty()) {
            Text(entry.analysis, style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(top = 6.dp))
        }
    }
}

/** 全局搜索（对应 iOS Views/StudySearchView.swift）：词库、语法、笔记。 */
@Composable
fun SearchScreen(vm: AppViewModel, nav: NavController) {
    val state by vm.state.collectAsStateWithLifecycle()
    val contentVersion by vm.contentVersion.collectAsStateWithLifecycle()
    val palette = LocalPalette.current
    val store = vm.store
    var query by rememberSaveable { mutableStateOf("") }
    var scope by rememberSaveable { mutableStateOf("all") }
    val normalized = remember(query) { SearchTextNormalizer.normalize(query.trim()) }

    val wordResults: List<VocabWord> = remember(normalized, contentVersion, query) {
        if (normalized.isEmpty() || scope == "grammar") emptyList()
        else {
            val out = ArrayList<VocabWord>()
            val seen = HashSet<String>()
            for (lib in VocabLibrary.entries) {
                val data = vm.content.vocab(lib)
                for (w in data.words) {
                    val hay = SearchTextNormalizer.normalize(w.w + "\n" + w.k + "\n" + w.m + "\n" + w.a.orEmpty())
                    if (hay.contains(normalized) && seen.add(w.id)) out.add(w)
                    if (out.size >= 80) break
                }
                if (out.size >= 80) break
            }
            out
        }
    }
    val grammarResults: List<GrammarPoint> = remember(normalized, contentVersion, query) {
        if (normalized.isEmpty() || scope == "words") emptyList()
        else {
            val out = ArrayList<GrammarPoint>()
            for (lib in com.nihonlist.app.data.GrammarLibrary.entries) {
                for (g in vm.content.grammar(lib).items) {
                    val hay = SearchTextNormalizer.normalize(g.pattern + "\n" + g.meaning + "\n" + g.kana + "\n" + g.category)
                    if (hay.contains(normalized)) out.add(g)
                    if (out.size >= 60) break
                }
                if (out.size >= 60) break
            }
            out
        }
    }
    val noteResults: Map<String, com.nihonlist.app.data.UserNote> = remember(normalized, state.notes) {
        if (normalized.isEmpty() || scope != "all") emptyMap()
        else state.notes.filter { (_, n) -> SearchTextNormalizer.normalize(n.content).contains(normalized) }
    }

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        SubPageBar("全局搜索", onBack = { nav.back() })
        OutlinedTextField(
            value = query, onValueChange = { query = it }, singleLine = true,
            placeholder = { Text("搜索单词、语法或笔记（支持简体 / 假名 / 半角）") },
            leadingIcon = { Icon(Icons.Filled.Search, contentDescription = null) },
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp),
        )
        Row(Modifier.padding(horizontal = 16.dp, vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            SelectChip("全部", scope == "all") { scope = "all" }
            SelectChip("单词", scope == "words") { scope = "words" }
            SelectChip("语法", scope == "grammar") { scope = "grammar" }
        }
        if (normalized.isEmpty()) {
            EmptyHint("输入关键词开始搜索。\n例：简体中文「学习」、假名「べんきょう」或半角数字。")
        } else {
            LazyColumn(Modifier.fillMaxSize().navigationBarsPadding(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 4.dp)) {
                if (wordResults.isNotEmpty()) {
                    item { Text("单词（${wordResults.size}${if (wordResults.size >= 80) "+" else ""}）", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(vertical = 6.dp)) }
                    items(wordResults, key = { "w-${it.id}" }) { w ->
                        val display = store.meaning(w)
                        Row(Modifier.fillMaxWidth().clickable { nav.go(Routes.wordDetail(w.id)) }.padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                Text(w.w + if (w.k != w.w) "  ${w.k}" else "", style = AppType.body)
                                Text(display, style = AppType.footnote, color = palette.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            }
                            if (w.l.isNotEmpty()) BadgeTag(w.l)
                        }
                    }
                }
                if (grammarResults.isNotEmpty()) {
                    item { Text("语法（${grammarResults.size}${if (grammarResults.size >= 60) "+" else ""}）", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(vertical = 6.dp)) }
                    items(grammarResults, key = { "g-${it.id}" }) { g ->
                        Row(Modifier.fillMaxWidth().clickable { nav.go(Routes.grammarDetail(g.id)) }.padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f)) {
                                Text(g.pattern, style = AppType.body)
                                Text(g.displayMeaning, style = AppType.footnote, color = palette.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            }
                            if (g.level.isNotEmpty()) BadgeTag(g.level, palette.doneGreen)
                        }
                    }
                }
                if (noteResults.isNotEmpty()) {
                    item { Text("笔记（${noteResults.size}）", style = AppType.footnote, color = palette.secondaryText, modifier = Modifier.padding(vertical = 6.dp)) }
                    items(noteResults.entries.toList(), key = { "n-${it.key}" }) { entry ->
                        val key = entry.key
                        val n = entry.value
                        val target = key.substringAfter(':')
                        Row(
                            Modifier.fillMaxWidth().clickable {
                                when {
                                    key.startsWith("word:") -> nav.go(Routes.wordDetail(target))
                                    key.startsWith("grammar:") -> nav.go(Routes.grammarDetail(target))
                                }
                            }.padding(vertical = 8.dp),
                        ) {
                            Column {
                                Text(n.displayTitle, style = AppType.body)
                                Text(n.content, style = AppType.footnote, color = palette.secondaryText, maxLines = 2, overflow = TextOverflow.Ellipsis)
                            }
                        }
                    }
                }
                if (wordResults.isEmpty() && grammarResults.isEmpty() && noteResults.isEmpty()) {
                    item { EmptyHint("没有找到与「$query」匹配的内容。") }
                }
            }
        }
    }
}

/** 供其他文件引用的 JLP 级别标题。 */
fun levelTitle(raw: String): String = JLPTLevel.fromRaw(raw)?.title ?: (if (raw.isEmpty()) "其他词汇" else raw)