package com.nihonlist.app.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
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
import com.nihonlist.app.data.ExamProgressStore
import com.nihonlist.app.ui.components.DividerLine
import com.nihonlist.app.ui.components.ScreenBackground
import com.nihonlist.app.ui.components.SubPageBar
import com.nihonlist.app.ui.nav.back
import com.nihonlist.app.ui.theme.AppType
import com.nihonlist.app.ui.theme.LocalPalette
import kotlinx.coroutines.launch

private data class DataClearAction(val title: String, val message: String, val run: suspend () -> Unit)

/** 学习数据（对应 iOS Views/LearningDataSettingsView.swift）：管理并单独清除生词本、语法本、错题本、收藏本、笔记本、答题记录与掌握记录。 */
@Composable
fun LearningDataScreen(vm: AppViewModel, nav: NavController) {
    val context = LocalContext.current
    val palette = LocalPalette.current
    val scope = rememberCoroutineScope()
    val state by vm.store.state.collectAsStateWithLifecycle()
    val progressStore = remember { ExamProgressStore(context) }
    val progress by progressStore.answers.collectAsStateWithLifecycle()
    var pending by remember { mutableStateOf<DataClearAction?>(null) }

    val knownCount = state.wordPlans.values.flatMap { it.known.values.flatten() }.toSet().size
    val wordbookCount = state.wordStates.values.count { it.starredAt != null }
    val grammarMastered = state.grammarStates.values.count { it.mastered }
    val grammarStar = state.grammarStates.values.count { it.starred }
    val wrongCount = state.wrongBook.count { !it.isFavorite }
    val favCount = state.wrongBook.count { it.isFavorite }
    val answersCount = progress.values.sumOf { it.size }
    val noteCount = state.notes.size

    ScreenBackground {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            SubPageBar("学习数据", onBack = { nav.back() })
            LazyColumn(Modifier.fillMaxSize().navigationBarsPadding(), contentPadding = PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(18.dp)) {
                item {
                    SectionBlock("单词", listOf(
                        DataClearRowData("已掌握单词", "$knownCount 词", knownCount == 0) {
                            DataClearAction("清除已掌握单词记录？", "各计划中标记为已掌握的单词会恢复为待学习，生词本与计划进度不受影响。") { vm.store.clearMasteredWords() }
                        },
                        DataClearRowData("生词本", "$wordbookCount 词", wordbookCount == 0) {
                            DataClearAction("清空生词本？", "全部星标单词、改写过的释义与手动添加的单词会被移除，已掌握记录不受影响。") { vm.store.clearWordbook() }
                        },
                    )) { pending = it; scope.launch { } }
                }
                item {
                    SectionBlock("语法", listOf(
                        DataClearRowData("已掌握语法", "$grammarMastered 条", grammarMastered == 0) {
                            DataClearAction("清除已掌握语法记录？", "标记为已掌握的语法会恢复为待学习，语法本与不熟次数不受影响。") { vm.store.clearMasteredGrammar() }
                        },
                        DataClearRowData("语法本", "$grammarStar 条", grammarStar == 0) {
                            DataClearAction("清空语法本？", "语法本中的全部星标语法会被取消，掌握记录与不熟次数不受影响。") { vm.store.clearGrammarBook() }
                        },
                    )) { pending = it }
                }
                item {
                    SectionBlock("题目", listOf(
                        DataClearRowData("错题本", "$wrongCount 道", wrongCount == 0) {
                            DataClearAction("清空错题本？", "手动加入的错题会被清除；同时被收藏的题目会保留在收藏本。") { vm.store.clearWrongBookOnly() }
                        },
                        DataClearRowData("收藏本", "$favCount 道", favCount == 0) {
                            DataClearAction("清空收藏本？", "全部收藏标记会被取消，错题本中的错题保留。") { vm.store.clearFavoritesOnly() }
                        },
                        DataClearRowData("答题记录", "$answersCount 题", answersCount == 0) {
                            DataClearAction("清除答题记录？", "练习与模考的作答统计会被清空，错题本与收藏本不受影响。") { progressStore.resetAll() }
                        },
                    )) { pending = it }
                }
                item {
                    SectionBlock("笔记", listOf(
                        DataClearRowData("笔记本", "$noteCount 篇", noteCount == 0) {
                            DataClearAction("清空笔记本？", "所有文字与手写笔记会被永久删除，且无法恢复。") { vm.store.clearAllNotes() }
                        },
                    )) { pending = it }
                }
            }
        }
    }

    pending?.let { action ->
        AlertDialog(
            onDismissRequest = { pending = null },
            title = { Text(action.title) },
            text = { Text(action.message) },
            confirmButton = {
                Text("清除", color = Color(0xFFE53935), fontWeight = FontWeight.Medium,
                    modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable {
                        pending = null
                        scope.launch { runCatching { action.run() }.onFailure { vm.store.showToast(it.message ?: "清除失败") } }
                    }.padding(8.dp))
            },
            dismissButton = { Text("取消", modifier = Modifier.clip(RoundedCornerShape(8.dp)).clickable { pending = null }.padding(8.dp)) },
        )
    }
}

private class DataClearRowData(val title: String, val value: String, val disabled: Boolean, val action: () -> DataClearAction)

@Composable
private fun SectionBlock(title: String, rows: List<DataClearRowData>, onTap: (DataClearAction) -> Unit) {
    val palette = LocalPalette.current
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(title, style = AppType.footnote.copy(fontWeight = FontWeight.Medium), color = palette.secondaryText, modifier = Modifier.padding(horizontal = 4.dp))
        Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(palette.card)) {
            rows.forEachIndexed { i, r ->
                Row(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(r.title, fontSize = 16.sp, modifier = Modifier.weight(1f))
                    Text(r.value, fontSize = 15.sp, color = palette.secondaryText)
                    Text("清除", fontSize = 15.sp, fontWeight = FontWeight.Medium,
                        color = if (r.disabled) palette.secondaryText.copy(alpha = 0.4f) else palette.accent,
                        modifier = Modifier.clip(RoundedCornerShape(6.dp)).clickable(enabled = !r.disabled) { onTap(r.action()) }.padding(horizontal = 4.dp, vertical = 4.dp))
                }
                if (i != rows.lastIndex) DividerLine(Modifier.padding(start = 14.dp))
            }
        }
    }
}
