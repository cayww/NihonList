package com.nihonlist.app.ui.screens

import android.content.Context
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import com.nihonlist.app.ui.components.glassClickable
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.KeyboardArrowLeft
import androidx.compose.material.icons.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.VolumeUp
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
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
import androidx.compose.ui.graphics.PathMeasure
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavController
import com.nihonlist.app.ui.nav.back
import com.nihonlist.app.AppViewModel
import com.nihonlist.app.ui.components.SelectChip
import com.nihonlist.app.ui.theme.AppType
import com.nihonlist.app.ui.theme.LocalPalette
import kotlinx.coroutines.launch

/** 五十音笔顺数据项。 */
private data class KanaStrokeItem(val hira: String, val display: String, val romaji: String)

/** 从随包 KanjiVG 笔顺数据（assets/data/kana_strokes.json）解析假名笔画，每条路径为一笔。 */
private object KanaStrokeLoader {
    private var raw: Map<String, List<String>>? = null

    fun ensure(context: Context) {
        if (raw != null) return
        raw = runCatching {
            val text = context.assets.open("data/kana_strokes.json").bufferedReader().use { it.readText() }
            val arr = org.json.JSONObject(text)
            val map = HashMap<String, List<String>>(arr.length())
            val keys = arr.keys()
            while (keys.hasNext()) {
                val k = keys.next()
                val a = arr.getJSONArray(k)
                map[k] = (0 until a.length()).map { a.getString(it) }
            }
            map
        }.getOrDefault(emptyMap())
    }

    fun strokes(context: Context, character: String): List<Path> {
        ensure(context)
        val cp = character.codePointAt(0)
        val key = "%04x".format(cp)
        val ds = raw?.get(key) ?: return emptyList()
        return ds.mapNotNull { parsePath(it) }.filter { !it.isEmpty }
    }

    private val tokenRegex = Regex("[A-Za-z]|-?(?:\\d+\\.?\\d*|\\.\\d+)(?:[eE][-+]?\\d+)?")

    private fun parsePath(d: String): Path? {
        val tokens = tokenRegex.findAll(d).map { it.value }.toList()
        if (tokens.isEmpty()) return null
        val path = Path()
        var index = 0
        var command = 'M'
        var cx = 0f; var cy = 0f
        var sx = 0f; var sy = 0f
        fun number(): Float = if (index < tokens.size) (tokens[index++].toFloatOrNull() ?: 0f) else 0f
        fun px(rel: Boolean): Float = number().let { if (rel) cx + it else it }
        fun py(rel: Boolean): Float = number().let { if (rel) cy + it else it }
        while (index < tokens.size) {
            val tok = tokens[index]
            if (tok.length == 1 && tok[0].isLetter()) {
                command = tok[0]
                index++
                if (command == 'Z' || command == 'z') { path.close(); cx = sx; cy = sy }
                continue
            }
            when (command) {
                'M', 'm' -> { val rel = command == 'm'; cx = px(rel); cy = py(rel); sx = cx; sy = cy; path.moveTo(cx, cy); command = if (rel) 'l' else 'L' }
                'L', 'l' -> { val rel = command == 'l'; cx = px(rel); cy = py(rel); path.lineTo(cx, cy) }
                'H', 'h' -> { val x = number(); cx = if (command == 'h') cx + x else x; path.lineTo(cx, cy) }
                'V', 'v' -> { val y = number(); cy = if (command == 'v') cy + y else y; path.lineTo(cx, cy) }
                'C', 'c' -> {
                    val rel = command == 'c'
                    val x1 = px(rel); val y1 = py(rel)
                    val x2 = px(rel); val y2 = py(rel)
                    val x = px(rel); val y = py(rel)
                    path.cubicTo(x1, y1, x2, y2, x, y); cx = x; cy = y
                }
                else -> index++
            }
        }
        return path
    }
}

/** 单个假名的笔顺画布：浅色完整字形打底，已完成笔画与当前笔画用朱红墨色叠加。 */
@Composable
private fun KanaGlyphCanvas(strokes: List<Path>, completed: Int, current: Int, progress: Float, modifier: Modifier = Modifier) {
    val palette = LocalPalette.current
    val base = androidx.compose.material3.LocalContentColor.current
    Canvas(modifier) {
        val side = minOf(size.width, size.height)
        val scale = side / 109f
        val dx = (size.width - side) / 2f
        val dy = (size.height - side) / 2f
        val style = Stroke(width = maxOf(3f, 3.2f * scale), cap = StrokeCap.Round, join = StrokeJoin.Round)
        translate(dx, dy) {
            scale(scale, scale, pivot = Offset.Zero) {
                strokes.forEach { p -> drawPath(p, color = base.copy(alpha = 0.12f), style = style) }
                strokes.forEachIndexed { i, p ->
                    if (i < completed) drawPath(p, color = palette.accent, style = style)
                    else if (i == current && progress > 0f) {
                        val pm = PathMeasure()
                        pm.setPath(p, false)
                        val len = pm.length
                        if (len > 0f) {
                            val seg = Path()
                            pm.getSegment(0f, len * progress.coerceIn(0f, 1f), seg, true)
                            drawPath(seg, color = palette.accent, style = style)
                        }
                    }
                }
            }
        }
    }
}

/** 假名笔顺教学卡片：逐笔描边动画、分步查看、重播与发音（对应 iOS KanaStrokeSheet）。 */
@Composable
private fun KanaStrokeSheet(context: Context, item: KanaStrokeItem, onSpeak: () -> Unit, onDismiss: () -> Unit) {
    val palette = LocalPalette.current
    val scope = rememberCoroutineScope()
    val glyphs = remember(item.display) { item.display.map { ch -> KanaStrokeLoader.strokes(context, ch.toString()) } }
    val totalStrokes = glyphs.sumOf { it.size }
    var completed by remember { mutableIntStateOf(0) }
    var current by remember { mutableIntStateOf(-1) }
    val progress = remember { Animatable(0f) }
    var playToken by remember { mutableIntStateOf(0) }

    val shownCount = if (current >= 0) current + 1 else completed
    val isFinished = completed >= totalStrokes && current < 0
    val statusText = when {
        totalStrokes == 0 -> "暂无笔顺数据"
        current >= 0 -> "第 ${current + 1} / $totalStrokes 笔"
        isFinished -> "共 $totalStrokes 笔 · 已显示全部"
        completed > 0 -> "已显示 $completed / $totalStrokes 笔"
        else -> "共 $totalStrokes 笔"
    }

    LaunchedEffect(playToken) {
        if (playToken == 0) return@LaunchedEffect
        completed = 0; current = -1; progress.snapTo(0f)
        if (totalStrokes == 0) return@LaunchedEffect
        for (i in 0 until totalStrokes) {
            completed = i; current = i; progress.snapTo(0f)
            kotlinx.coroutines.delay(120)
            progress.animateTo(1f, tween(550))
            kotlinx.coroutines.delay(90)
            if (playToken == 0) return@LaunchedEffect
        }
        completed = totalStrokes; current = -1; progress.snapTo(0f)
    }
    var started by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { if (!started) { started = true; onSpeak(); playToken++ } }

    fun step(delta: Int) {
        playToken = 0
        val shown = if (current >= 0) current + 1 else completed
        val target = (shown + delta).coerceIn(0, totalStrokes)
        current = -1
        if (delta > 0 && target > 0) {
            completed = target - 1
            current = target - 1
            scope.launch { progress.snapTo(0f); progress.animateTo(1f, tween(280)); current = -1; completed = target; progress.snapTo(0f) }
        } else {
            completed = target
            scope.launch { progress.snapTo(0f) }
        }
    }

    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.BottomCenter) {
            Column(
                Modifier.fillMaxWidth().heightIn(min = 490.dp).clip(RoundedCornerShape(topStart = 24.dp, topEnd = 24.dp))
                    .background(palette.background).navigationBarsPadding().padding(horizontal = 20.dp).padding(top = 10.dp, bottom = 14.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                    Box(Modifier.size(36.dp, 4.dp).clip(RoundedCornerShape(2.dp)).background(palette.secondaryText.copy(alpha = 0.35f)))
                }
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(item.display, fontSize = 26.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f, fill = false))
                    Text(item.romaji, fontSize = 15.sp, fontWeight = FontWeight.Medium, color = palette.secondaryText)
                    Spacer(Modifier.weight(1f))
                    RoundIconButton(Icons.Filled.VolumeUp, "播放发音", tint = palette.accent) { onSpeak() }
                    RoundIconButton(Icons.Filled.Close, "关闭", tint = palette.secondaryText, onClick = onDismiss)
                }
                Box(
                    Modifier.fillMaxWidth().height(246.dp).clip(RoundedCornerShape(20.dp)).background(palette.card)
                        .pointerInput(item.display) { detectTapGestures { onSpeak() } },
                    contentAlignment = Alignment.Center,
                ) {
                    val glyphSize = if (glyphs.size > 1) 132.dp else 210.dp
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        glyphs.forEachIndexed { g, strokes ->
                            val offset = glyphs.take(g).sumOf { it.size }
                            val count = strokes.size
                            KanaGlyphCanvas(
                                strokes = strokes,
                                completed = (completed - offset).coerceIn(0, count),
                                current = (current - offset).let { if (it in 0 until count) it else -1 },
                                progress = progress.value,
                                modifier = Modifier.size(glyphSize),
                            )
                        }
                    }
                }
                Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                    Text(statusText, fontSize = 13.sp, fontWeight = FontWeight.Medium, color = palette.secondaryText)
                }
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp, Alignment.CenterHorizontally), verticalAlignment = Alignment.CenterVertically) {
                    StepButton("上一笔", Icons.Filled.KeyboardArrowLeft, enabled = shownCount > 0, prominent = false) { step(-1) }
                    StepButton("重播", Icons.Filled.Refresh, enabled = true, prominent = true) { playToken++ }
                    StepButton("下一笔", Icons.Filled.KeyboardArrowRight, enabled = !isFinished && totalStrokes > 0, prominent = false) { step(1) }
                }
            }
        }
    }
}

@Composable
private fun RoundIconButton(icon: ImageVector, label: String, tint: Color, onClick: () -> Unit) {
    val palette = LocalPalette.current
    Box(Modifier.size(38.dp).clip(CircleShape).background(palette.softFill).clickable { onClick() }, contentAlignment = Alignment.Center) {
        Icon(icon, contentDescription = label, tint = tint, modifier = Modifier.size(18.dp))
    }
}

@Composable
private fun StepButton(title: String, icon: ImageVector, enabled: Boolean, prominent: Boolean, onClick: () -> Unit) {
    val palette = LocalPalette.current
    val bg = if (prominent) palette.accentFill else Color.Transparent
    val fg = when {
        !enabled -> palette.tertiaryText.copy(alpha = 0.5f)
        prominent -> Color.White
        else -> palette.accent
    }
    Row(
        Modifier.clip(RoundedCornerShape(10.dp)).background(bg)
            .then(if (!prominent) Modifier.clip(RoundedCornerShape(10.dp)) else Modifier)
            .clickable(enabled = enabled) { onClick() }.padding(horizontal = 12.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Icon(icon, contentDescription = null, tint = fg, modifier = Modifier.size(18.dp))
        Text(title, fontSize = 14.sp, fontWeight = if (prominent) FontWeight.SemiBold else FontWeight.Medium, color = fg)
    }
}

// ---- 数据 ----

private val KANA_BASE_ROWS: List<List<String>> = listOf(
    listOf("あ", "い", "う", "え", "お"),
    listOf("か", "き", "く", "け", "こ"),
    listOf("さ", "し", "す", "せ", "そ"),
    listOf("た", "ち", "つ", "て", "と"),
    listOf("な", "に", "ぬ", "ね", "の"),
    listOf("は", "ひ", "ふ", "へ", "ほ"),
    listOf("ま", "み", "む", "め", "も"),
    listOf("や", "", "ゆ", "", "よ"),
    listOf("ら", "り", "る", "れ", "ろ"),
    listOf("わ", "", "", "", "を"),
)

private class VoicedRow(val voiced: List<String>, val semi: List<String>?)

private val KANA_VOICED_ROWS: List<VoicedRow> = listOf(
    VoicedRow(listOf("が", "ぎ", "ぐ", "げ", "ご"), null),
    VoicedRow(listOf("ざ", "じ", "ず", "ぜ", "ぞ"), null),
    VoicedRow(listOf("だ", "ぢ", "づ", "で", "ど"), null),
    VoicedRow(listOf("ば", "び", "ぶ", "べ", "ぼ"), listOf("ぱ", "ぴ", "ぷ", "ぺ", "ぽ")),
)

private val KANA_YOUON_LIST: List<String> = listOf(
    "きゃ", "きゅ", "きょ", "しゃ", "しゅ", "しょ", "ちゃ", "ちゅ", "ちょ",
    "にゃ", "にゅ", "にょ", "ひゃ", "ひゅ", "ひょ", "みゃ", "みゅ", "みょ",
    "りゃ", "りゅ", "りょ", "ぎゃ", "ぎゅ", "ぎょ", "じゃ", "じゅ", "じょ",
    "びゃ", "びゅ", "びょ", "ぴゃ", "ぴゅ", "ぴょ",
)

private val KANA_KATAKANA_SMALL = mapOf("ゃ" to "ャ", "ゅ" to "ュ", "ょ" to "ョ", "っ" to "ッ")

private val KANA_KATAKANA_MAIN = mapOf(
    "あ" to "ア", "い" to "イ", "う" to "ウ", "え" to "エ", "お" to "オ",
    "か" to "カ", "き" to "キ", "く" to "ク", "け" to "ケ", "こ" to "コ",
    "さ" to "サ", "し" to "シ", "す" to "ス", "せ" to "セ", "そ" to "ソ",
    "た" to "タ", "ち" to "チ", "つ" to "ツ", "て" to "テ", "と" to "ト",
    "な" to "ナ", "に" to "ニ", "ぬ" to "ヌ", "ね" to "ネ", "の" to "ノ",
    "は" to "ハ", "ひ" to "ヒ", "ふ" to "フ", "へ" to "ヘ", "ほ" to "ホ",
    "ま" to "マ", "み" to "ミ", "む" to "ム", "め" to "メ", "も" to "モ",
    "や" to "ヤ", "ゆ" to "ユ", "よ" to "ヨ",
    "ら" to "ラ", "り" to "リ", "る" to "ル", "れ" to "レ", "ろ" to "ロ",
    "わ" to "ワ", "を" to "ヲ", "ん" to "ン",
    "が" to "ガ", "ぎ" to "ギ", "ぐ" to "グ", "げ" to "ゲ", "ご" to "ゴ",
    "ざ" to "ザ", "じ" to "ジ", "ず" to "ズ", "ぜ" to "ゼ", "ぞ" to "ゾ",
    "だ" to "ダ", "ぢ" to "ヂ", "づ" to "ヅ", "で" to "デ", "ど" to "ド",
    "ば" to "バ", "び" to "ビ", "ぶ" to "ブ", "べ" to "ベ", "ぼ" to "ボ",
    "ぱ" to "パ", "ぴ" to "ピ", "ぷ" to "プ", "ぺ" to "ペ", "ぽ" to "ポ",
)

private val KANA_ROMAJI = mapOf(
    "あ" to "a", "い" to "i", "う" to "u", "え" to "e", "お" to "o",
    "か" to "ka", "き" to "ki", "く" to "ku", "け" to "ke", "こ" to "ko",
    "さ" to "sa", "し" to "shi", "す" to "su", "せ" to "se", "そ" to "so",
    "た" to "ta", "ち" to "chi", "つ" to "tsu", "て" to "te", "と" to "to",
    "な" to "na", "に" to "ni", "ぬ" to "nu", "ね" to "ne", "の" to "no",
    "は" to "ha", "ひ" to "hi", "ふ" to "fu", "へ" to "he", "ほ" to "ho",
    "ま" to "ma", "み" to "mi", "む" to "mu", "め" to "me", "も" to "mo",
    "や" to "ya", "ゆ" to "yu", "よ" to "yo",
    "ら" to "ra", "り" to "ri", "る" to "ru", "れ" to "re", "ろ" to "ro",
    "わ" to "wa", "を" to "wo", "ん" to "n",
    "が" to "ga", "ぎ" to "gi", "ぐ" to "gu", "げ" to "ge", "ご" to "go",
    "ざ" to "za", "じ" to "ji", "ず" to "zu", "ぜ" to "ze", "ぞ" to "zo",
    "だ" to "da", "ぢ" to "ji", "づ" to "zu", "で" to "de", "ど" to "do",
    "ば" to "ba", "び" to "bi", "ぶ" to "bu", "べ" to "be", "ぼ" to "bo",
    "ぱ" to "pa", "ぴ" to "pi", "ぷ" to "pu", "ぺ" to "pe", "ぽ" to "po",
    "きゃ" to "kya", "きゅ" to "kyu", "きょ" to "kyo",
    "しゃ" to "sha", "しゅ" to "shu", "しょ" to "sho",
    "ちゃ" to "cha", "ちゅ" to "chu", "ちょ" to "cho",
    "にゃ" to "nya", "にゅ" to "nyu", "にょ" to "nyo",
    "ひゃ" to "hya", "ひゅ" to "hyu", "ひょ" to "hyo",
    "みゃ" to "mya", "みゅ" to "myu", "みょ" to "myo",
    "りゃ" to "rya", "りゅ" to "ryu", "りょ" to "ryo",
    "ぎゃ" to "gya", "ぎゅ" to "gyu", "ぎょ" to "gyo",
    "じゃ" to "ja", "じゅ" to "ju", "じょ" to "jo",
    "びゃ" to "bya", "びゅ" to "byu", "びょ" to "byo",
    "ぴゃ" to "pya", "ぴゅ" to "pyu", "ぴょ" to "pyo",
)

private val KANA_CLIP_OVERRIDES = mapOf(
    "ぢ" to "di", "づ" to "du",
    "しゃ" to "sya", "しゅ" to "syu", "しょ" to "syo",
    "ちゃ" to "cya", "ちゅ" to "cyu", "ちょ" to "cyo",
    "じゃ" to "zya", "じゅ" to "zyu", "じょ" to "zyo",
)

private fun kanaToKatakana(hira: String): String {
    val chars = hira.toList()
    val sb = StringBuilder()
    var i = 0
    while (i < chars.size) {
        val c = chars[i].toString()
        if (i + 1 < chars.size) {
            val s = KANA_KATAKANA_SMALL[chars[i + 1].toString()]
            val m = KANA_KATAKANA_MAIN[c]
            if (s != null && m != null) { sb.append(m).append(s); i += 2; continue }
        }
        sb.append(KANA_KATAKANA_MAIN[c] ?: c)
        i += 1
    }
    return sb.toString()
}

@Composable
private fun KanaGridCell(hira: String, display: String, roman: String, isActive: Boolean, modifier: Modifier = Modifier, onClick: (String) -> Unit) {
    val palette = LocalPalette.current
    if (hira.isEmpty()) {
        Box(modifier.height(46.dp))
        return
    }
    Column(
        modifier.height(46.dp).clip(RoundedCornerShape(8.dp)).background(if (isActive) palette.accent else palette.card)
            .clickable { onClick(display) },
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
    ) {
        Text(display, fontSize = 20.sp, color = if (isActive) Color.White else androidx.compose.material3.LocalContentColor.current)
        Text(roman, fontSize = 11.sp, fontWeight = FontWeight.Medium, color = if (isActive) Color.White.copy(alpha = 0.85f) else palette.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** 五十音表（对应 iOS Views/KanaTableView.swift）：平 / 片假名切换，点按查看笔顺与发音。 */
@Composable
fun KanaScreen(vm: AppViewModel, nav: NavController) {
    val palette = LocalPalette.current
    val context = LocalContext.current
    val settings by vm.settings.collectAsStateWithLifecycle()
    var katakana by remember { mutableStateOf(false) }
    var activeKana by remember { mutableStateOf<String?>(null) }
    var strokeItem by remember { mutableStateOf<KanaStrokeItem?>(null) }
    var showsStrokeOnTap by remember { mutableStateOf(true) }

    LaunchedEffect(Unit) { KanaStrokeLoader.ensure(context) }

    fun speak(hira: String, display: String) {
        if (display.isEmpty()) return
        activeKana = display
        val rate = settings.speechRate
        val clip = KANA_ROMAJI[hira]?.let { KANA_CLIP_OVERRIDES[hira] ?: it }
        if (clip != null) vm.speech.speakKana(clip, display, rate)
        else vm.speech.speak(display, rate = rate)
    }

    fun displayOf(hira: String): String = if (hira.isEmpty() || !katakana) hira else kanaToKatakana(hira)

    Column(Modifier.fillMaxSize().statusBarsPadding()) {
        // 顶栏：居中标题 + 右上角液态玻璃「完成」（对应 iOS sheet 导航栏）
        Box(Modifier.fillMaxWidth().height(48.dp)) {
            Text("五十音表", style = AppType.headline, color = if (palette.isDark) Color.White else Color.Black, modifier = Modifier.align(Alignment.Center))
            Box(
                Modifier.align(Alignment.CenterEnd).padding(end = 16.dp).height(38.dp).widthIn(min = 72.dp).clip(RoundedCornerShape(19.dp))
                    .glassClickable { vm.speech.stop(); vm.speech.stopAsset(); nav.back() },
                contentAlignment = Alignment.Center,
            ) {
                com.nihonlist.app.ui.components.GlassBackdrop(Modifier.matchParentSize(), cornerRadius = 19.dp)
                Text("完成", style = AppType.calloutBold, color = if (palette.isDark) Color.White else Color.Black, modifier = Modifier.padding(horizontal = 14.dp))
            }
        }
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(20.dp)) {
            SegmentedSwitch(
                options = listOf("平假名" to false, "片假名" to true),
                selected = katakana,
                onSelect = { katakana = it },
                modifier = Modifier.fillMaxWidth(),
            )
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Text("点按任意假名查看笔顺与发音", fontSize = 15.sp, color = palette.secondaryText, modifier = Modifier.weight(1f))
                IosSwitch(showsStrokeOnTap) { showsStrokeOnTap = it }
            }

            val cell: @Composable (String, Modifier) -> Unit = { hira, mod ->
                KanaGridCell(
                    hira = hira,
                    display = displayOf(hira),
                    roman = KANA_ROMAJI[hira] ?: "",
                    isActive = hira.isNotEmpty() && activeKana == displayOf(hira),
                    modifier = mod,
                    onClick = { h ->
                        if (showsStrokeOnTap) {
                            activeKana = h
                            strokeItem = KanaStrokeItem(hira, h, KANA_ROMAJI[hira] ?: "")
                        } else speak(hira, h)
                    },
                )
            }

            // 清音
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("清音", fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                KANA_BASE_ROWS.forEach { row ->
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        row.forEach { c -> cell(c, Modifier.weight(1f)) }
                    }
                }
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    for (c in 0 until 5) cell(if (c == 4) "ん" else "", Modifier.weight(1f))
                }
            }
            // 浊音 · 半浊音
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("浊音 · 半浊音", fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                KANA_VOICED_ROWS.forEach { row ->
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        for (c in 0 until 5) {
                            if (row.semi != null) {
                                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                    val v = row.voiced[c]; val s = row.semi[c]
                                    Column(
                                        Modifier.fillMaxWidth().height(46.dp).clip(RoundedCornerShape(8.dp)).background(if (activeKana == displayOf(v)) palette.accent else palette.card)
                                            .clickable { if (showsStrokeOnTap) { activeKana = displayOf(v); strokeItem = KanaStrokeItem(v, displayOf(v), KANA_ROMAJI[v] ?: "") } else speak(v, displayOf(v)) },
                                        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
                                    ) {
                                        Text(displayOf(v), fontSize = 20.sp, color = if (activeKana == displayOf(v)) Color.White else androidx.compose.material3.LocalContentColor.current)
                                        Text(KANA_ROMAJI[v] ?: "", fontSize = 11.sp, fontWeight = FontWeight.Medium, color = if (activeKana == displayOf(v)) Color.White.copy(alpha = 0.85f) else palette.secondaryText, maxLines = 1)
                                    }
                                    Column(
                                        Modifier.fillMaxWidth().height(46.dp).clip(RoundedCornerShape(8.dp)).background(if (activeKana == displayOf(s)) palette.accent else palette.card)
                                            .clickable { if (showsStrokeOnTap) { activeKana = displayOf(s); strokeItem = KanaStrokeItem(s, displayOf(s), KANA_ROMAJI[s] ?: "") } else speak(s, displayOf(s)) },
                                        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
                                    ) {
                                        Text(displayOf(s), fontSize = 20.sp, color = if (activeKana == displayOf(s)) Color.White else androidx.compose.material3.LocalContentColor.current)
                                        Text(KANA_ROMAJI[s] ?: "", fontSize = 11.sp, fontWeight = FontWeight.Medium, color = if (activeKana == displayOf(s)) Color.White.copy(alpha = 0.85f) else palette.secondaryText, maxLines = 1)
                                    }
                                }
                            } else cell(row.voiced[c], Modifier.weight(1f))
                        }
                    }
                }
            }
            // 拗音
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("拗音", fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                KANA_YOUON_LIST.chunked(3).forEach { row ->
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        row.forEach { y ->
                            val text = displayOf(y)
                            val isActive = activeKana == text
                            Column(
                                Modifier.weight(1f).height(46.dp).clip(RoundedCornerShape(8.dp)).background(if (isActive) palette.accent else palette.card)
                                    .clickable { if (showsStrokeOnTap) { activeKana = text; strokeItem = KanaStrokeItem(y, text, KANA_ROMAJI[y] ?: "") } else speak(y, text) },
                                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
                            ) {
                                Text(text, fontSize = 20.sp, color = if (isActive) Color.White else androidx.compose.material3.LocalContentColor.current)
                                Text(KANA_ROMAJI[y] ?: "", fontSize = 11.sp, fontWeight = FontWeight.Medium, color = if (isActive) Color.White.copy(alpha = 0.85f) else palette.secondaryText, maxLines = 1)
                            }
                        }
                        repeat(3 - row.size) { Box(Modifier.weight(1f)) }
                    }
                }
            }
        }
    }

    strokeItem?.let { item ->
        KanaStrokeSheet(
            context = context,
            item = item,
            onSpeak = { speak(item.hira, item.display) },
            onDismiss = { strokeItem = null; activeKana = null; vm.speech.stop(); vm.speech.stopAsset() },
        )
    }
}
