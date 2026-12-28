package com.nihonlist.app.ui.nav

import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.ui.unit.Dp
import androidx.compose.runtime.setValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.animation.core.VectorConverter
import kotlinx.coroutines.launch
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import kotlin.math.roundToInt
import kotlin.coroutines.resume
import android.widget.FrameLayout
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.awaitEachGesture
import com.nihonlist.app.ui.components.GlassBackdrop
import com.nihonlist.app.ui.components.glassClickable
import com.nihonlist.app.ui.components.glassPressForward
import com.nihonlist.app.ui.components.BubbleLensView
import com.nihonlist.app.ui.components.tuneRefraction
import androidx.compose.ui.draw.shadow
import androidx.compose.foundation.layout.offset
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AutoStories
import androidx.compose.material.icons.filled.Description
import androidx.compose.material.icons.filled.FormatListBulleted
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.MenuBook
import androidx.compose.material.icons.filled.School
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.navigation.NavBackStackEntry
import androidx.navigation.NavController
import androidx.navigation.NavGraph.Companion.findStartDestination
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import com.nihonlist.app.AppViewModel
import com.nihonlist.app.ui.components.GlassCapsule
import com.nihonlist.app.ui.components.ToastHost
import com.nihonlist.app.ui.screens.AboutScreen
import com.nihonlist.app.ui.screens.AISettingsScreen
import com.nihonlist.app.ui.screens.DataSettingsScreen
import com.nihonlist.app.ui.screens.DictationScreen
import com.nihonlist.app.ui.screens.DictionarySettingsScreen
import com.nihonlist.app.ui.screens.ExamOverviewScreen
import com.nihonlist.app.ui.screens.ExamRecordsScreen
import com.nihonlist.app.ui.screens.ExamScreen
import com.nihonlist.app.ui.screens.GrammarBookScreen
import com.nihonlist.app.ui.screens.GrammarDetailScreen
import com.nihonlist.app.ui.screens.GrammarQuizScreen
import com.nihonlist.app.ui.screens.GrammarScreen
import com.nihonlist.app.ui.screens.GrammarSettingsScreen
import com.nihonlist.app.ui.screens.GrammarSpellingScreen
import com.nihonlist.app.ui.screens.HomeScreen
import com.nihonlist.app.ui.screens.KanaScreen
import com.nihonlist.app.ui.screens.KnownListScreen
import com.nihonlist.app.ui.screens.NewPlanScreen
import com.nihonlist.app.ui.screens.PlanCenterScreen
import com.nihonlist.app.ui.screens.PracticeSettingsScreen
import com.nihonlist.app.ui.screens.PronunciationSettingsScreen
import com.nihonlist.app.ui.screens.QuizScreen
import com.nihonlist.app.ui.screens.SearchScreen
import com.nihonlist.app.ui.screens.SettingsScreen
import com.nihonlist.app.ui.screens.SetupScreen
import com.nihonlist.app.ui.screens.SpellingScreen
import com.nihonlist.app.ui.screens.ExamDetailScreen
import com.nihonlist.app.ui.screens.NoteListScreen
import com.nihonlist.app.ui.screens.NoteEditorScreen
import com.nihonlist.app.ui.screens.StorageScreen
import com.nihonlist.app.ui.screens.LearningDataScreen
import com.nihonlist.app.ui.screens.SentenceAnalysisScreen
import com.nihonlist.app.ui.screens.StatsScreen
import com.nihonlist.app.ui.screens.WordDetailScreen
import com.nihonlist.app.ui.screens.WordSettingsScreen
import com.nihonlist.app.ui.screens.WordbookScreen
import com.nihonlist.app.ui.screens.WordsScreen
import com.nihonlist.app.ui.screens.WrongBookScreen
import com.nihonlist.app.ui.theme.LocalPalette
import ui.feice.mochi.effect.glass.LocalMochiBackdrop
import ui.feice.mochi.effect.glass.MochiBackdrop
import ui.feice.mochi.effect.glass.mochiBackdropSource
import ui.feice.mochi.effect.glass.rememberMochiBackdrop

object Routes {
    const val HOME = "home"
    const val WORDS = "words"
    const val GRAMMAR = "grammar"
    const val EXAM = "exam"
    const val SETUP = "setup"
    const val QUIZ = "quiz/{scope}/{mode}"
    const val DICTATION = "dictation"
    const val SPELLING = "spelling"
    const val WORD_DETAIL = "word/{wordId}"
    const val GRAMMAR_DETAIL = "grammar/{pointId}"
    const val GRAMMAR_QUIZ = "grammarQuiz"
    const val GRAMMAR_SPELLING = "grammarSpelling"
    const val WORDBOOK = "wordbook"
    const val GRAMMARBOOK = "grammarbook"
    const val WRONGBOOK = "wrongbook"
    const val FAVORITES = "favorites"
    const val KNOWN = "known?list={list}"
    const val STATS = "stats"
    const val SETTINGS = "settings"
    const val WORD_SETTINGS = "wordSettings"
    const val GRAMMAR_SETTINGS = "grammarSettings"
    const val PRACTICE_SETTINGS = "practiceSettings"
    const val PRON_SETTINGS = "pronSettings"
    const val AI_SETTINGS = "aiSettings"
    const val ONLINE_DICT_SETTINGS = "onlineDictSettings"
    const val DATA_SETTINGS = "dataSettings"
    const val ABOUT = "about"
    const val KANA = "kana"
    const val SEARCH = "search"
    const val PLAN_CENTER = "planCenter"
    const val NEW_PLAN = "newPlan/{subject}"
    const val PLAN_CONFIG = "planConfig/{sourceId}"
    fun planConfig(sourceId: String): String = "planConfig/${android.net.Uri.encode(sourceId)}"
    const val EXAM_OVERVIEW = "examOverview/{examKey}"
    const val EXAM_DETAIL = "examDetail/{examKey}/{mode}"
    fun examDetail(examKey: String, mode: String): String = "examDetail/${android.net.Uri.encode(examKey)}/$mode"
    const val EXAM_RECORDS = "examRecords"
    const val SENTENCE_ANALYSIS = "sentenceAnalysis"
    const val NOTES = "notes"
    const val NOTE_EDITOR = "noteEditor/{key}"
    fun noteEditor(key: String): String = "noteEditor/${android.net.Uri.encode(key)}"
    const val STORAGE = "storage"
    const val LEARNING_DATA = "learningData"

    fun quiz(scope: String, mode: String) = "quiz/$scope/$mode"
    fun wordDetail(id: String) = "word/${Uri.encode(id)}"
    fun grammarDetail(id: String) = "grammar/${Uri.encode(id)}"
    fun knownList(list: Int?) = if (list == null) "known" else "known?list=$list"
    fun newPlan(subject: String) = "newPlan/$subject"
    fun examOverview(key: String) = "examOverview/${Uri.encode(key)}"
}

private data class Tab(val route: String, val title: String, val icon: ImageVector)

private val TABS = listOf(
    Tab(Routes.HOME, "首页", Icons.Filled.Home),
    Tab(Routes.WORDS, "单词", Icons.Filled.MenuBook),
    Tab(Routes.GRAMMAR, "语法", Icons.Filled.FormatListBulleted),
    Tab(Routes.EXAM, "真题", Icons.Filled.Description),
)

/**
 * 底部标签栏前景（图标/文字/手势）与玻璃层分属两个 ComposeView：
 * 玻璃层仍在内容 ComposeView 里（实际渲染到 overlay 层），前景层放在最上方的透明 ComposeView 中。
 * 这样强折射参数只作用于玻璃背后的页面内容，不会把标签文字和图标一起折射出重影（对应 iOS 26 标签栏的层级）。
 */
object TabBarChrome {
    var visible by mutableStateOf(false)
    var route by mutableStateOf<String?>(null)
    var onSelect: (String) -> Unit = {}
    var dragX by mutableStateOf<Dp?>(null)
    /** 透镜当前水平位置（相对标签栏左边缘，含弹簧动画），供前景层转发按压高光时换算坐标。 */
    var lensX: Dp = 4.dp
    var lensGlass: com.qmdeve.liquidglass.widget.LiquidGlassView? = null
    /** 按压气泡玻璃（自研双通道着色器 View，位于最上层 bubbleOverlay）。 */
    var bubbleLens: com.nihonlist.app.ui.components.BubbleLensView? = null
    /** 气泡是否激活（含飞行/急刹阶段）：激活时图标高亮跟随气泡覆盖（被气泡盖住的图标变强调色，旧标签离开气泡后立即变黑）。 */
    var coverActive by mutableStateOf(false)
    /** 各标签被气泡覆盖的程度 0..1（按透镜中心与气泡半宽计算）。 */
    var coverMask by mutableStateOf(floatArrayOf(0f, 0f, 0f, 0f))
    /** 按压动画进度（带过冲），前景层据此放大选中/按住标签的图标与文字（对应 iOS 按压时图标放大）。 */
    var pressAmount by mutableStateOf(0f)
    /** 当前手指按住的标签下标（-1 表示未按住）。 */
    var pressedIndex by mutableStateOf(-1)
    /** 导航栏胶囊玻璃 View（按压/切换时整条胶囊轻微放大，对齐 iOS 实测 +1.7% 宽 / +1% 高）。 */
    var barGlass: com.qmdeve.liquidglass.widget.LiquidGlassView? = null
    /** 按压会话是否激活（DOWN 时同步置 true，淡入静止透镜结束后置 false），避免快速点击时动画还没 tick 导致切换误判为非按压。 */
    var pressActive = false
}

/** iOS 实测：按压/切换时整条导航栏胶囊放大约 +1.7% 宽、+1% 高，随后弹簧回落。 */
private const val BAR_PRESS_SCALE_X = 0.017f
private const val BAR_PRESS_SCALE_Y = 0.010f

private var lensPressAnim: android.animation.ValueAnimator? = null
private var lensFadeAnim: android.animation.ValueAnimator? = null
/** 落地交接淡入淡出：气泡淡出、静止透镜（落地灰按钮）继承形变淡入。 */
private var landingFadeAnim: android.animation.ValueAnimator? = null
private var lensPressAmount = 0f

/** 气泡收拢到 press=0（外观已与静止透镜一致）后直接切换成静止透镜：不交叉淡入，任何时刻都只有一枚透镜存在。 */
private fun finishBubbleToRest() {
    lensFadeAnim?.cancel()
    landingFadeAnim?.cancel()
    landingFadeAnim = null
    TabBarChrome.bubbleLens?.let {
        it.alpha = 0f
        it.stretchX = 1f
        it.stretchY = 1f
    }
    TabBarChrome.lensGlass?.alpha = 1f
    TabBarChrome.pressAmount = 0f
    TabBarChrome.pressActive = false
    TabBarChrome.coverActive = false
}

/**
 * 按压标签栏时透镜膨胀成“液态放大镜”（对应 iOS 26 标签栏按压效果）：
 * 静止透镜（采样页面）隐藏，气泡玻璃（采样 页面 + 底栏胶囊玻璃 + 真实前景图标/文字）显示并横向 1.52x / 纵向 1.26x 过冲膨胀，
 * 气泡内统一两端折射色散（图标/文字/胶囊不单独放大）；松手从当前位置回弹收拢后切回静止透镜。
 */
private fun animateLensPress(pressed: Boolean) {
    if (pressed) TabBarChrome.pressActive = true
    val bubble = TabBarChrome.bubbleLens ?: return
    // 按压清透态采样整条底栏；松手回缩时退回纯页面采样（页面磨砂+清晰前景），不会把底栏胶囊也糊进蒙版里
    bubble.sampleBar = pressed
    lensPressAnim?.cancel()
    val from = lensPressAmount
    val to = if (pressed) 1f else 0f
    val anim = android.animation.ValueAnimator.ofFloat(from, to)
    anim.duration = if (pressed) 320L else 280L
    anim.interpolator = android.view.animation.OvershootInterpolator(if (pressed) 2.2f else 1.6f)
    anim.addUpdateListener { a ->
        val v = a.animatedValue as Float
        lensPressAmount = v
        bubble.press = v
        TabBarChrome.pressAmount = v.coerceIn(0f, 1.3f)
    }
    anim.addListener(object : android.animation.AnimatorListenerAdapter() {
        private var cancelled = false
        override fun onAnimationCancel(animation: android.animation.Animator) { cancelled = true }
        override fun onAnimationEnd(animation: android.animation.Animator) {
            if (cancelled) return
            // 松手回弹收拢到静止尺寸后，再与静止透镜交叉淡入淡出
            if (!pressed && lensPressAmount <= 0.001f) {
                TabBarChrome.pressAmount = 0f
                finishBubbleToRest()
            }
        }
    })
    if (pressed) {
        // 静止透镜 → 气泡：press=0 时气泡外观与静止透镜一致，直接切换后由 press 动画拉伸成气泡（单一形状 morph，不叠加两枚透镜）
        lensFadeAnim?.cancel()
        landingFadeAnim?.cancel()
        landingFadeAnim = null
        TabBarChrome.lensGlass?.alpha = 0f
        TabBarChrome.coverActive = true
        bubble.alpha = 1f
    }
    anim.start()
    lensPressAnim = anim
}

/** 以挂起方式把气泡 press 从 from 动画到 to（供切换标签的 选中态→气泡→滑动→收拢→选中态 序列使用）。 */
private suspend fun animatePressTo(
    bubble: com.nihonlist.app.ui.components.BubbleLensView,
    from: Float,
    to: Float,
    durationMs: Long,
    interpolator: android.animation.TimeInterpolator,
) {
    val anim = android.animation.ValueAnimator.ofFloat(from, to)
    anim.duration = durationMs
    anim.interpolator = interpolator
    anim.addUpdateListener { a ->
        val v = a.animatedValue as Float
        lensPressAmount = v
        bubble.press = v
        TabBarChrome.pressAmount = v.coerceIn(0f, 1.3f)
    }
    lensPressAnim = anim
    kotlinx.coroutines.suspendCancellableCoroutine { cont ->
        anim.addListener(object : android.animation.AnimatorListenerAdapter() {
            override fun onAnimationEnd(animation: android.animation.Animator) {
                if (cont.isActive) cont.resume(Unit)
            }
            override fun onAnimationCancel(animation: android.animation.Animator) {
                if (cont.isActive) cont.cancel()
            }
        })
        cont.invokeOnCancellation { anim.cancel() }
        anim.start()
    }
    if (lensPressAnim === anim) lensPressAnim = null
}

@Composable
fun NihonListApp() {
    val vm: AppViewModel = viewModel()
    val state by vm.state.collectAsStateWithLifecycle()
    val ui by vm.ui.collectAsStateWithLifecycle()
    val palette = LocalPalette.current

    Box(Modifier.fillMaxSize().background(palette.background)) {
        if (!state.ready) {
            Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                Text("NihonList", style = com.nihonlist.app.ui.theme.AppType.largeTitle)
                Text("正在准备词库…", style = com.nihonlist.app.ui.theme.AppType.subheadline, color = palette.secondaryText, modifier = Modifier.padding(top = 10.dp))
                CircularProgressIndicator(color = palette.accent, modifier = Modifier.padding(top = 18.dp).size(28.dp))
            }
            return@Box
        }

        val navController = rememberNavController()
        val needsSetup = !state.setupSkipped && state.wordPlans.isEmpty() && state.grammarPlans.isEmpty()
        val startDestination = remember { if (needsSetup) Routes.SETUP else Routes.HOME }
        val backStack by navController.currentBackStackEntryAsState()
        val currentRoute = backStack?.destination?.route
        val isTab = TABS.any { it.route == currentRoute }
        val backdrop: MochiBackdrop = rememberMochiBackdrop(palette.background)

        // 整个界面作为毛玻璃来源，玻璃组件（顶栏按钮 / 底部导航 / 卡片）作为其兄弟节点读取同一 backdrop
        BoxWithConstraints(Modifier.fillMaxSize().mochiBackdropSource(backdrop)) {
            val isWideScreen = maxWidth >= 600.dp
            val showTabBar = isTab && !isWideScreen
            // 前景标签栏由独立的顶层 ComposeView 渲染（见 MainActivity），这里同步显隐
            DisposableEffect(showTabBar) {
                TabBarChrome.visible = showTabBar
                onDispose { TabBarChrome.visible = false }
            }
            CompositionLocalProvider(LocalMochiBackdrop provides backdrop) {
                Row(Modifier.fillMaxSize()) {
                    if (isWideScreen && isTab) {
                        LeftGlassRail(currentRoute = currentRoute, onSelect = { route -> navController.switchTab(route) }, backdrop = backdrop)
                    }
                NavHost(
                    navController = navController,
                    startDestination = startDestination,
                    modifier = Modifier.weight(1f).fillMaxHeight(),
                ) {
                    composable(Routes.SETUP) { SetupScreen(vm, navController) }
                    composable(Routes.HOME) { HomeScreen(vm, navController) }
                    composable(Routes.WORDS) { WordsScreen(vm, navController) }
                    composable(Routes.GRAMMAR) { GrammarScreen(vm, navController) }
                    composable(Routes.EXAM) { ExamScreen(vm, navController) }

                    composable(
                        Routes.QUIZ,
                        arguments = listOf(navArgument("scope") { type = NavType.StringType }, navArgument("mode") { type = NavType.StringType }),
                    ) { entry -> QuizScreen(vm, navController, entry.arg("scope"), entry.arg("mode")) }
                    composable(Routes.DICTATION) { DictationScreen(vm, navController) }
                    composable(Routes.SPELLING) { SpellingScreen(vm, navController) }

                    composable(Routes.WORD_DETAIL, arguments = listOf(navArgument("wordId") { type = NavType.StringType })) { entry ->
                        WordDetailScreen(vm, navController, Uri.decode(entry.arg("wordId")))
                    }
                    composable(Routes.GRAMMAR_DETAIL, arguments = listOf(navArgument("pointId") { type = NavType.StringType })) { entry ->
                        GrammarDetailScreen(vm, navController, Uri.decode(entry.arg("pointId")))
                    }
                    composable(Routes.GRAMMAR_QUIZ) { GrammarQuizScreen(vm, navController) }
                    composable(Routes.GRAMMAR_SPELLING) { GrammarSpellingScreen(vm, navController) }

                    composable(Routes.WORDBOOK) { WordbookScreen(vm, navController) }
                    composable(Routes.GRAMMARBOOK) { GrammarBookScreen(vm, navController) }
                    composable(Routes.WRONGBOOK) { WrongBookScreen(vm, navController) }
                    composable(Routes.FAVORITES) { WrongBookScreen(vm, navController, initialTab = "favorite") }
                    composable(Routes.KNOWN, arguments = listOf(navArgument("list") { type = NavType.StringType; nullable = true; defaultValue = null })) { entry ->
                        KnownListScreen(vm, navController, entry.arg("list")?.toIntOrNull())
                    }
                    composable(Routes.STATS) { StatsScreen(vm, navController) }
                    composable(Routes.SETTINGS) { SettingsScreen(vm, navController) }
                    composable(Routes.WORD_SETTINGS) { WordSettingsScreen(vm, navController) }
                    composable(Routes.GRAMMAR_SETTINGS) { GrammarSettingsScreen(vm, navController) }
                    composable(Routes.PRACTICE_SETTINGS) { PracticeSettingsScreen(vm, navController) }
                    composable(Routes.PRON_SETTINGS) { PronunciationSettingsScreen(vm, navController) }
                    composable(Routes.AI_SETTINGS) { AISettingsScreen(vm, navController) }
                    composable(Routes.ONLINE_DICT_SETTINGS) { DictionarySettingsScreen(vm, navController) }
                    composable(Routes.DATA_SETTINGS) { DataSettingsScreen(vm, navController) }
                    composable(Routes.ABOUT) { AboutScreen(vm, navController) }
                    composable(Routes.KANA) { KanaScreen(vm, navController) }
                    composable(Routes.SEARCH) { SearchScreen(vm, navController) }
                    composable(Routes.PLAN_CENTER) { PlanCenterScreen(vm, navController) }
                    composable(Routes.NEW_PLAN, arguments = listOf(navArgument("subject") { type = NavType.StringType })) { entry ->
                        NewPlanScreen(vm, navController, entry.arg("subject"), null)
                    }
                    composable(Routes.PLAN_CONFIG, arguments = listOf(navArgument("sourceId") { type = NavType.StringType })) { entry ->
                        NewPlanScreen(vm, navController, null, Uri.decode(entry.arg("sourceId")))
                    }
                    composable(Routes.EXAM_OVERVIEW, arguments = listOf(navArgument("examKey") { type = NavType.StringType })) { entry ->
                        ExamOverviewScreen(vm, navController, Uri.decode(entry.arg("examKey")))
                    }
                    composable(Routes.EXAM_RECORDS) { ExamRecordsScreen(vm, navController) }
                    composable(Routes.STORAGE) { StorageScreen(vm, navController) }
                    composable(Routes.NOTES) { NoteListScreen(vm, navController) }
                    composable(Routes.NOTE_EDITOR, arguments = listOf(navArgument("key") { type = NavType.StringType })) { entry ->
                        NoteEditorScreen(vm, navController, Uri.decode(entry.arguments?.getString("key").orEmpty()))
                    }
                    composable(Routes.LEARNING_DATA) { LearningDataScreen(vm, navController) }
                    composable(Routes.EXAM_DETAIL, arguments = listOf(
                        navArgument("examKey") { type = NavType.StringType },
                        navArgument("mode") { type = NavType.StringType },
                    )) { entry ->
                        ExamDetailScreen(vm, navController, Uri.decode(entry.arguments?.getString("examKey").orEmpty()), entry.arguments?.getString("mode") ?: "practice")
                    }
                    composable(Routes.SENTENCE_ANALYSIS) { SentenceAnalysisScreen(vm, navController) }
                }
                }

                if (isTab && !isWideScreen) {
                    Box(Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(horizontal = 18.dp, vertical = 10.dp)) {
                        BottomGlassBar(currentRoute = currentRoute, onSelect = { route -> navController.switchTab(route) })
                    }
                }
            }
        }

        ToastHost(ui.toast) { vm.store.clearToast() }
    }
}

/** 平板宽屏（≥600dp）：底部标签栏改为左侧液态玻璃导航栏。 */
@Composable
private fun LeftGlassRail(currentRoute: String?, onSelect: (String) -> Unit, backdrop: MochiBackdrop?) {
    val palette = LocalPalette.current
    Box(Modifier.fillMaxHeight().padding(start = 10.dp, top = 16.dp, bottom = 16.dp).navigationBarsPadding()) {
        GlassCapsule(backdrop = backdrop, modifier = Modifier.width(84.dp).fillMaxHeight().widthIn(max = 420.dp)) {
            Column(Modifier.fillMaxSize().padding(vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(6.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                TABS.forEach { tab ->
                    val selected = tab.route == currentRoute
                    Column(
                        modifier = Modifier.fillMaxWidth().weight(1f).clip(RoundedCornerShape(26.dp)).clickable { onSelect(tab.route) },
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center,
                    ) {
                        Icon(tab.icon, contentDescription = tab.title, tint = if (selected) palette.accent else palette.secondaryText, modifier = Modifier.size(24.dp))
                        Text(tab.title, fontSize = 11.sp, fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal, color = if (selected) palette.accent else palette.secondaryText)
                    }
                }
            }
        }
    }
}

/** 底部标签栏尺寸（对齐 iOS 26 系统 TabView：胶囊高 57pt，选中透镜约 52pt 高、占标签格宽度的 64%）。 */
private val TAB_BAR_HEIGHT = 58.dp
private val TAB_LENS_HEIGHT = 52.dp
private val TAB_LENS_TOP = 3.dp
private const val TAB_LENS_WIDTH_RATIO = 0.95f
private val TAB_BAR_HPADDING = 18.dp
private val TAB_BAR_VPADDING = 10.dp
private val TAB_ROW_PADDING = 4.dp

// 标签格宽必须扣除前景 Row 的左右 padding（TAB_ROW_PADDING），否则两端标签的透镜/气泡中心会比
// 图标文字实际所在列中心偏外（首页偏左、真题偏右，最多 ~3dp）。tabLensX 返回相对底栏左边缘的透镜左缘。
private fun tabCellWidth(barWidth: Dp): Dp = (barWidth - TAB_ROW_PADDING * 2) / TABS.size
private fun tabLensWidth(cellWidth: Dp): Dp = cellWidth * TAB_LENS_WIDTH_RATIO
private fun tabLensX(index: Int, cellWidth: Dp): Dp =
    TAB_ROW_PADDING + cellWidth * index + (cellWidth - tabLensWidth(cellWidth)) / 2

/** 玻璃层（内容 ComposeView 内）：只负责整条胶囊玻璃与选中透镜的渲染。 */
@Composable
private fun BottomGlassBar(currentRoute: String?, onSelect: (String) -> Unit) {
    val palette = LocalPalette.current
    SideEffect {
        TabBarChrome.route = currentRoute
        TabBarChrome.onSelect = onSelect
        TabBarChrome.bubbleLens?.let { b ->
            // 浅色：静止透镜 = 约 38% 灰底(#D2D2D6)；深色：黑色 45% 把药丸压深一点（与更白的导航栏拉开层次）；按压时退到 ~2% 变清透气泡
            val t = if (palette.isDark) Color.Black else Color(0xFFD2D2D6)
            b.tintR = t.red
            b.tintG = t.green
            b.tintB = t.blue
            b.tintAlphaBase = if (palette.isDark) 0.45f else 0.38f
            b.tintAlphaPressed = if (palette.isDark) 0.03f else 0.02f
        }
    }
    val density = androidx.compose.ui.platform.LocalDensity.current
    val pressAmount = TabBarChrome.pressAmount
    BoxWithConstraints(
        Modifier.fillMaxWidth().height(TAB_BAR_HEIGHT).widthIn(max = 520.dp),
    ) {
        val tabWidth = tabCellWidth(maxWidth)
        val barWidth = maxWidth
        val lensWidth = tabLensWidth(tabWidth)
        val minLensX = tabLensX(0, tabWidth)
        val maxLensX = tabLensX(TABS.lastIndex, tabWidth)
        val selectedIndex = TABS.indexOfFirst { it.route == currentRoute }.coerceAtLeast(0)
        // 选中标签的液态玻璃透镜：点击切换时弹簧滑动；按住拖动时透镜跟随手指（对应 iOS 26 标签栏交互玻璃）
        val dragX = TabBarChrome.dragX
        val pillAnim = remember(tabWidth) { androidx.compose.animation.core.Animatable(tabLensX(selectedIndex, tabWidth), Dp.VectorConverter) }
        // 飞行拉伸进度（0→1 与位移同步，stretchX 峰值在中段）与到位急刹进度（0→1：收窄+鼓高→回落）
        val moveT = remember { androidx.compose.animation.core.Animatable(0f) }
        val sloshT = remember { androidx.compose.animation.core.Animatable(0f) }
        val targetPillX = tabLensX(selectedIndex, tabWidth)
        // 拖动时动画值紧跟手指；松手后 dragX 归空，从松手位置平滑收拢到目标标签
        LaunchedEffect(dragX) { if (dragX != null) pillAnim.snapTo(dragX) }
        val pressedIndexNow = TabBarChrome.pressedIndex
        // 手指按住/拖动期间不跑切换动画，并打断仍在飞行/急刹中的上一段动画：
        // pressedIndex 进 key —— 再次按下时旧协程被取消，气泡停在当前位置由按压态接管（清透放大）；
        // 否则上一段切换的落地退霜会在按住期间继续跑：clear 气泡被退成灰药丸，极端时气泡被隐藏、只剩经过的图标/文字变色。
        LaunchedEffect(targetPillX, tabWidth, dragX == null, pressedIndexNow) {
            if (dragX != null || pressedIndexNow >= 0) {
                // 清掉被打断的飞行拉伸/急刹进度，避免残留形变叠加到按压态
                landingFadeAnim?.cancel()
                landingFadeAnim = null
                moveT.snapTo(0f)
                sloshT.snapTo(0f)
                return@LaunchedEffect
            }
            if (pillAnim.value != targetPillX) {
                val bubble = TabBarChrome.bubbleLens
                val bubbleActive = TabBarChrome.pressActive || lensPressAmount > 0.001f || (bubble?.alpha ?: 0f) > 0.01f
                if (bubbleActive && bubble != null) {
                    // 切换动画（比首版提速约 40%，总时长约 0.47s，对齐 iOS 的更利落手感）：
                    // 1) 气泡进入清透放大态（press≈0.62：清透玻璃 + 两端色散）
                    lensPressAnim?.cancel()
                    lensFadeAnim?.cancel()
                    TabBarChrome.lensGlass?.alpha = 0f
                    TabBarChrome.coverActive = true
                    bubble.alpha = 1f
                    bubble.sampleBar = true
                    bubble.stretchX = 1f
                    bubble.stretchY = 1f
                    // 复位上一次可能被中途打断的急刹进度，避免残留的鼓出/收窄叠加到新的飞行上
                    sloshT.snapTo(0f)
                    animatePressTo(bubble, lensPressAmount, 0.62f, 45L, android.view.animation.DecelerateInterpolator())
                    // 2) 沿移动方向拉长并滑向新标签（约 170ms，途中水平拉伸峰值 ~1.34，图标随气泡经过依次变强调色）
                    moveT.snapTo(0f)
                    val moveJob = launch {
                        moveT.animateTo(1f, androidx.compose.animation.core.tween(durationMillis = 170, easing = androidx.compose.animation.core.FastOutSlowInEasing))
                    }
                    pillAnim.animateTo(targetPillX, androidx.compose.animation.core.tween(durationMillis = 170, easing = androidx.compose.animation.core.FastOutSlowInEasing))
                    moveJob.join()
                    // 3) 到位：气泡淡出、静止透镜（落地灰按钮）继承气泡当前形状平滑接管并收回静止尺寸（约 140ms 完成），
                    //    不再做上下鼓出回落，避免"到位后往上抽一下"。
                    // 退霜阶段改用纯页面采样（叠加清晰前景）：若继续采样底栏合成图，会把胶囊+图标一起模糊成一块
                    // 随后再消失的“模糊蒙版”；纯页面磨砂+清晰前景 = 静止透镜的样子，交接无蒙版
                    bubble.sampleBar = false
                    sloshT.snapTo(0f)
                    val sloshJob = launch {
                        // 先等气泡->灰按钮淡入接管完成再起急刹形变，从 0 平滑过渡到峰值再回落，
                        // 避免灰按钮一出现就顶着 17% 的鼓高再缩回去（之前看起来像“往上抽搐一下”）
                        sloshT.animateTo(1f, androidx.compose.animation.core.tween(durationMillis = 140, easing = androidx.compose.animation.core.LinearEasing))
                    }
                    // 落地灰按钮（静止透镜）继承气泡的当前形状/大小与弹簧急刹形变：气泡 90ms 淡出、透镜同步淡入，
                    // 两者共用同一 slosh 形变（气泡 stretchX/Y / 透镜 graphicsLayer），交接期间形状大小完全一致
                    val lensView = TabBarChrome.lensGlass
                    landingFadeAnim?.cancel()
                    landingFadeAnim = android.animation.ValueAnimator.ofFloat(0f, 1f).apply {
                        duration = 70L
                        interpolator = android.view.animation.DecelerateInterpolator()
                        addUpdateListener { a ->
                            val v = a.animatedValue as Float
                            bubble.alpha = 1f - v
                            lensView?.alpha = v
                        }
                        start()
                    }
                    animatePressTo(bubble, lensPressAmount, 0f, 80L, android.view.animation.DecelerateInterpolator())
                    sloshJob.join()
                    // 4) 形状已收回静止尺寸 → 切回静止透镜（此时透镜已完全接管）
                    finishBubbleToRest()
                } else {
                    pillAnim.animateTo(targetPillX, spring(dampingRatio = 0.82f, stiffness = 420f))
                }
            }
        }
        val pillX = (dragX ?: pillAnim.value).coerceIn(minLensX, maxLensX)
        val moveTv = moveT.value
        // 飞行拉伸进度（气泡与落地灰按钮共用同一组形变，交接时形状/大小完全继承）。
        // 到位后不再额外叠加"收窄鼓高再回落"的急刹振荡：原先它会表现为药丸到位后往上抽一下再落回。
        val flightNow = kotlin.math.sin(Math.PI * moveTv).toFloat()
        SideEffect {
            TabBarChrome.lensX = pillX
            // 整条胶囊随按压轻微放大；气泡中心跟着缩放到新位置
            val p = pressAmount
            TabBarChrome.barGlass?.let { bg ->
                bg.scaleX = 1f + BAR_PRESS_SCALE_X * p
                bg.scaleY = 1f + BAR_PRESS_SCALE_Y * p
            }
            val shiftDp = (pillX + lensWidth / 2f - barWidth / 2f) * BAR_PRESS_SCALE_X * p
            TabBarChrome.bubbleLens?.let { b ->
                b.shiftX = with(density) { shiftDp.toPx() }
                // 飞行：沿移动方向拉长（sin 曲线，峰值 1.34）；到位后由 press 膨胀平滑收回静止尺寸，不再上下弹跳
                b.stretchX = 1f + 0.34f * flightNow
                b.stretchY = 1f
            }
            // 图标高亮跟随气泡覆盖（iOS 实测）：被气泡盖住的标签变强调色；旧标签离开气泡后立即变黑（图标/文字本身不再放大）
            TabBarChrome.coverMask = if (!TabBarChrome.coverActive) FloatArray(TABS.size) else {
                val pClamped = p.coerceIn(0f, 1f)
                val stretchNow = 1f + 0.34f * kotlin.math.sin(Math.PI * moveTv).toFloat()
                val half = lensWidth * (1f + 0.37f * pClamped) * stretchNow / 2f
                val cDp = pillX + lensWidth / 2f
                FloatArray(TABS.size) { i ->
                    val tabC = TAB_ROW_PADDING + tabWidth * i + tabWidth / 2f
                    val d = kotlin.math.abs((tabC - cDp).value) / tabWidth.value
                    val hs = (half / tabWidth).toFloat()
                    ((hs - 0.02f - d) / 0.22f).coerceIn(0f, 1f)
                }
            }
        }
        val lensScale by androidx.compose.animation.core.animateFloatAsState(if (dragX != null) 1.04f else 1f, label = "lensScale")
        // 落地灰按钮继承气泡当前形状：用布局尺寸/位置实现膨胀(1+0.37p, 1+0.26p)并保持中心不变；
        // 不用 graphicsLayer 缩放外框，否则 GlassHost 里的玻璃 View 按 positionInRoot 定位会带缩放偏移，(上下错位)
        val inheritPress = pressAmount.coerceIn(0f, 1.3f)
        val lensBoxW = lensWidth * (1f + 0.37f * inheritPress)
        val lensBoxH = TAB_LENS_HEIGHT * (1f + 0.26f * inheritPress)
        // 整条胶囊玻璃（iOS 真机实测取样）：浅色下 ≈ 78% 浅灰白 #F6F6F8 + 模糊（白底 254→248、淡紫底 241→245），
        // 背后文字只剩很淡的虚影；深色下白 8%。底部柔和投影 + 细描边。模糊半径按反馈先 16→8dp、再调低到 5dp，背后内容更通透
        GlassBackdrop(
            Modifier.matchParentSize(),
            cornerRadius = null,
            tintColor = if (palette.isDark) Color.White else Color(0xFFF6F6F8),
            tintAlpha = if (palette.isDark) 0.15f else 0.78f,
            refractionHeight = 12.dp,
            refractionOffset = 10.dp,
            dispersion = 0.05f,
            blurRadius = 5f,
            shadowElevation = 6.dp,
            shadowAlpha = 0.45f,
            borderColor = if (palette.isDark) Color.White.copy(alpha = 0.12f) else Color.Black.copy(alpha = 0.10f),
            interactive = false,
            onView = { TabBarChrome.barGlass = it },
        )
        // 选中玻璃透镜（iOS 真机实测取样）：静止时是均匀浅灰药丸——约 38% 灰底 #D2D2D6（白底 254→234、淡紫底 241→227）
        // 叠加 16dp 模糊把背后文字溶解（比 24dp 更通透，与气泡落地灰药丸的 BLUR_REST_DP=16 一致）；无描边。按压时由气泡接管变清透玻璃。
        Box(Modifier.offset(x = pillX, y = TAB_LENS_TOP).width(lensWidth).height(TAB_LENS_HEIGHT)
            .graphicsLayer { scaleX = lensScale; scaleY = lensScale }) {
            // 静止透镜/落地灰按钮：采样页面（不含标签前景），图标/文字在它上层保持清晰。
            // 外框保持静止尺寸（气泡布局跟随外框），只有玻璃本体按继承形状在框内居中伸缩
            GlassBackdrop(
                Modifier.align(Alignment.Center).width(lensBoxW).height(lensBoxH),
                cornerRadius = lensBoxH / 2,
                tintColor = if (palette.isDark) Color.Black else Color(0xFFD2D2D6),
                tintAlpha = if (palette.isDark) 0.45f else 0.38f,
                refractionHeight = 12.dp,
                refractionOffset = 10.dp,
                dispersion = 0.05f,
                blurRadius = 16f,
                // 保留 7dp elevation 仅用于 Z 序（高于胶囊 6dp），shadowAlpha=0 使其不投影（pack：不加阴影）
                shadowElevation = 7.dp,
                shadowAlpha = 0f,
                // 无描边：与落地退霜的灰药丸保持一致
                borderColor = Color.Transparent,
                interactive = false,
                onView = { TabBarChrome.lensGlass = it },
            )
            // 按压气泡（自研着色器玻璃，静止时 alpha=0）：布局为最大气泡矩形，居中于透镜
            Box(Modifier.matchParentSize().onGloballyPositioned { coords ->
                val view = TabBarChrome.bubbleLens ?: return@onGloballyPositioned
                val w = coords.size.width
                val h = coords.size.height
                if (w <= 0 || h <= 0) return@onGloballyPositioned
                val pos = coords.positionInRoot()
                val cx = pos.x + w / 2f
                val cy = pos.y + h / 2f
                val bw = (w * BubbleLensView.MAX_SCALE_X).roundToInt()
                val bh = (h * BubbleLensView.MAX_SCALE_Y).roundToInt()
                val left = (cx - bw / 2f).roundToInt()
                val top = (cy - bh / 2f).roundToInt()
                val lp = (view.layoutParams as? FrameLayout.LayoutParams) ?: FrameLayout.LayoutParams(bw, bh)
                if (lp.width != bw || lp.height != bh || lp.leftMargin != left || lp.topMargin != top) {
                    lp.width = bw
                    lp.height = bh
                    lp.leftMargin = left
                    lp.topMargin = top
                    view.layoutParams = lp
                }
            })
        }
    }
}

/** 前景层（最顶层透明 ComposeView）：标签图标/文字与点击、拖拽手势。 */
@Composable
fun TabBarChromeLayer() {
    if (!TabBarChrome.visible) return
    val palette = LocalPalette.current
    val unselected = if (palette.isDark) Color.White else Color.Black
    val currentRoute = TabBarChrome.route
    val dragX = TabBarChrome.dragX
    val pressAmount = TabBarChrome.pressAmount
    val coverActive = TabBarChrome.coverActive
    val coverMask = TabBarChrome.coverMask
    val density = androidx.compose.ui.platform.LocalDensity.current
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.BottomCenter) {
        Box(Modifier.navigationBarsPadding().padding(horizontal = TAB_BAR_HPADDING, vertical = TAB_BAR_VPADDING)) {
            BoxWithConstraints(Modifier.fillMaxWidth().height(TAB_BAR_HEIGHT).widthIn(max = 520.dp)) {
                val tabWidth = tabCellWidth(maxWidth)
                val lensWidth = tabLensWidth(tabWidth)
                val minLensX = tabLensX(0, tabWidth)
                val maxLensX = tabLensX(TABS.lastIndex, tabWidth)
                val selectedIndex = TABS.indexOfFirst { it.route == currentRoute }.coerceAtLeast(0)
                // 拖动过程中透镜中心经过的标签高亮（dragX 为底栏坐标，需先减去 Row padding 再看落在哪一格）
                val activeIndex = dragX?.let { x -> ((x + lensWidth / 2 - TAB_ROW_PADDING) / tabWidth).toInt().coerceIn(0, TABS.lastIndex) } ?: selectedIndex
                Row(
                    Modifier.matchParentSize().padding(horizontal = TAB_ROW_PADDING)
                        // 整条导航栏按压放大时图标/文字一起轻微放大（对齐 iOS）
                        .graphicsLayer {
                            scaleX = 1f + BAR_PRESS_SCALE_X * pressAmount
                            scaleY = 1f + BAR_PRESS_SCALE_Y * pressAmount
                        }
                        .pointerInput(tabWidth) {
                            awaitEachGesture {
                                val down = awaitFirstDown(requireUnconsumed = false)
                                // 手势坐标在扣除 padding 的 Row 内容区里，直接按格宽取下标
                                TabBarChrome.pressedIndex = (down.position.x.toDp() / tabWidth).toInt().coerceIn(0, TABS.lastIndex)
                                animateLensPress(true)
                                var dragging = false
                                try {
                                    val slop = viewConfiguration.touchSlop
                                    var acc = 0f
                                    var startX = down.position.x
                                    while (true) {
                                        val ev = awaitPointerEvent()
                                        val change = ev.changes.firstOrNull { it.id == down.id } ?: break
                                        if (!change.pressed) break
                                        val dx = change.positionChange().x
                                        acc += dx
                                        if (!dragging && kotlin.math.abs(acc) > slop) {
                                            dragging = true
                                            startX = change.position.x - acc
                                            // 手指相对底栏左边缘的位置 - 透镜半宽 = 透镜左边缘（限制在各标签列中心，避免透镜滑到胶囊端点）
                                            TabBarChrome.dragX = (startX.toDp() + TAB_ROW_PADDING - lensWidth / 2).coerceIn(minLensX, maxLensX)
                                        }
                                        if (dragging) {
                                            TabBarChrome.dragX = ((TabBarChrome.dragX ?: 0.dp) + dx.toDp()).coerceIn(minLensX, maxLensX)
                                            change.consume()
                                        }
                                    }
                                    if (dragging) {
                                        val center = (TabBarChrome.dragX ?: 0.dp) + lensWidth / 2
                                        val idx = ((center - TAB_ROW_PADDING) / tabWidth).toInt().coerceIn(0, TABS.lastIndex)
                                        // 先清空拖动位置（玻璃层从松手点平滑收拢），再切换标签
                                        TabBarChrome.dragX = null
                                        TabBarChrome.onSelect(TABS[idx].route)
                                    }
                                } finally {
                                    TabBarChrome.pressedIndex = -1
                                    animateLensPress(false)
                                }
                            }
                        },
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    val pressedIndex = TabBarChrome.pressedIndex
                    TABS.forEach { tab ->
                        val tabIndex = TABS.indexOf(tab)
                        // 气泡激活时：只做覆盖高亮（变强调色），图标/文字本身不二次放大；
                        // 放大感来自整条底栏的轻微缩放（Row graphicsLayer）以及气泡两端的边缘折射
                        // 气泡未激活时（降级路径）：选中标签图标随按压放大
                        val covered = if (coverActive) coverMask.getOrElse(tabIndex) { 0f } else 0f
                        val highlighted = if (coverActive) covered > 0.4f else tabIndex == activeIndex
                        val contentScale = when {
                            coverActive -> 1f
                            pressAmount == 0f -> 1f
                            tabIndex == selectedIndex -> 1f + 0.20f * pressAmount
                            tabIndex == pressedIndex -> 1f + 0.10f * pressAmount
                            else -> 1f
                        }
                        Column(
                            modifier = Modifier.weight(1f).fillMaxHeight()
                                .graphicsLayer { scaleX = contentScale; scaleY = contentScale }
                                .clip(RoundedCornerShape(TAB_LENS_HEIGHT / 2)).glassClickable { TabBarChrome.onSelect(tab.route) },
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.Center,
                        ) {
                            Icon(tab.icon, contentDescription = tab.title, tint = if (highlighted) palette.accent else unselected, modifier = Modifier.size(24.dp))
                            Text(
                                tab.title,
                                fontSize = 9.sp,
                                lineHeight = 10.sp,
                                fontWeight = if (highlighted) FontWeight.SemiBold else FontWeight.Medium,
                                color = if (highlighted) palette.accent else unselected,
                                modifier = Modifier.padding(top = 0.dp),
                            )
                        }
                    }
                }
            }
        }
    }
}

private fun NavController.switchTab(route: String) {
    navigate(route) {
        popUpTo(graph.findStartDestination().id) { saveState = true }
        launchSingleTop = true
        restoreState = true
    }
}

fun NavController.go(route: String) { navigate(route) }

fun NavController.back() { popBackStack() }

fun NavController.resetTo(route: String) {
    navigate(route) {
        popUpTo(graph.findStartDestination().id) { inclusive = true }
        launchSingleTop = true
    }
}

private fun NavBackStackEntry.arg(name: String): String = arguments?.getString(name) ?: ""