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
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.awaitEachGesture
import com.nihonlist.app.ui.components.GlassBackdrop
import com.nihonlist.app.ui.components.glassClickable
import com.nihonlist.app.ui.components.glassPressForward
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
    /** 透镜基础 / 按压膨胀时的染色透明度。 */
    var lensTintBase = 0.075f
    var lensTintPressed = 0.02f
    /** 按压膨胀进度（带过冲），前景层据此放大当前选中标签的图标/文字。 */
    var pressAmount by mutableStateOf(0f)
    /** 当前手指按住的标签下标（-1 表示未按住），按压时该标签图标也随气泡放大。 */
    var pressedIndex by mutableStateOf(-1)
    /** 页面 ComposeView（静止玻璃采样源）/ 采样舞台（气泡采样源：页面 + 标签前景副本）。 */
    var restSource: android.view.ViewGroup? = null
    var bubbleSource: android.view.ViewGroup? = null
    /** 只在按压时显示的前景副本 ComposeView（供气泡采样图标/文字）。 */
    var sampleChrome: android.view.View? = null
    /** 按压气泡玻璃 View（位于顶层 bubbleOverlay）。 */
    var bubbleGlass: com.qmdeve.liquidglass.widget.LiquidGlassView? = null
}

private var lensPressAnim: android.animation.ValueAnimator? = null
private var lensPressAmount = 0f

/**
 * 按压标签栏时透镜膨胀成“液态放大镜”（对应 iOS 26 标签栏按压效果）：
 * 静止透镜（采样页面）隐藏，气泡玻璃（采样 页面 + 标签前景副本）显示并横向 1.52x / 纵向 1.26x 过冲膨胀，
 * 图标/文字与页面内容一起被折射、边缘出现彩虹；松手从当前位置回弹收拢，结束后切回静止透镜。
 */
private fun animateLensPress(pressed: Boolean) {
    val bubble = TabBarChrome.bubbleGlass ?: return
    lensPressAnim?.cancel()
    val from = lensPressAmount
    val to = if (pressed) 1f else 0f
    val anim = android.animation.ValueAnimator.ofFloat(from, to)
    anim.duration = if (pressed) 300L else 260L
    anim.interpolator = android.view.animation.OvershootInterpolator(if (pressed) 2.2f else 1.6f)
    anim.addUpdateListener { a ->
        val v = a.animatedValue as Float
        lensPressAmount = v
        TabBarChrome.pressAmount = v.coerceIn(0f, 1.3f)
        // 横向拉伸比纵向更大，形成 iOS 那种横跨约 1.5 格、略微鼓出胶囊的液态气泡
        bubble.scaleX = (1f + 0.52f * v).coerceAtLeast(0.8f)
        bubble.scaleY = (1f + 0.26f * v).coerceAtLeast(0.8f)
    }
    anim.addListener(object : android.animation.AnimatorListenerAdapter() {
        override fun onAnimationEnd(animation: android.animation.Animator) {
            // 松手回弹结束后再切回静止透镜（气泡已随 pillX 滑到新标签位置）
            if (!pressed && lensPressAmount <= 0.001f) {
                TabBarChrome.bubbleGlass?.alpha = 0f
                TabBarChrome.lensGlass?.alpha = 1f
                TabBarChrome.sampleChrome?.alpha = 0f
            }
        }
    })
    if (pressed) {
        TabBarChrome.lensGlass?.alpha = 0f
        TabBarChrome.sampleChrome?.alpha = 1f
        bubble.alpha = 1f
    }
    anim.start()
    lensPressAnim = anim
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

private fun tabLensWidth(tabWidth: Dp): Dp = tabWidth * TAB_LENS_WIDTH_RATIO
private fun tabLensX(index: Int, tabWidth: Dp): Dp = tabWidth * index + (tabWidth - tabLensWidth(tabWidth)) / 2

/** 玻璃层（内容 ComposeView 内）：只负责整条胶囊玻璃与选中透镜的渲染。 */
@Composable
private fun BottomGlassBar(currentRoute: String?, onSelect: (String) -> Unit) {
    val palette = LocalPalette.current
    SideEffect {
        TabBarChrome.route = currentRoute
        TabBarChrome.onSelect = onSelect
        TabBarChrome.lensTintBase = if (palette.isDark) 0.10f else 0.075f
        TabBarChrome.lensTintPressed = if (palette.isDark) 0.04f else 0.02f
    }
    BoxWithConstraints(
        Modifier.fillMaxWidth().height(TAB_BAR_HEIGHT).widthIn(max = 520.dp),
    ) {
        val tabWidth = maxWidth / TABS.size
        val lensWidth = tabLensWidth(tabWidth)
        val maxLensX = tabWidth * TABS.size - lensWidth
        val selectedIndex = TABS.indexOfFirst { it.route == currentRoute }.coerceAtLeast(0)
        // 选中标签的液态玻璃透镜：点击切换时弹簧滑动；按住拖动时透镜跟随手指（对应 iOS 26 标签栏交互玻璃）
        val dragX = TabBarChrome.dragX
        val pillAnim = remember(tabWidth) { androidx.compose.animation.core.Animatable(tabLensX(selectedIndex, tabWidth), Dp.VectorConverter) }
        val targetPillX = tabLensX(selectedIndex, tabWidth)
        // 拖动时动画值紧跟手指；松手后 dragX 归空，从松手位置平滑收拢到目标标签
        LaunchedEffect(dragX) { if (dragX != null) pillAnim.snapTo(dragX) }
        LaunchedEffect(targetPillX, tabWidth, dragX == null) {
            if (dragX == null && pillAnim.value != targetPillX) {
                pillAnim.animateTo(targetPillX, spring(dampingRatio = 0.82f, stiffness = 420f))
            }
        }
        val pillX = (dragX ?: pillAnim.value).coerceIn(0.dp, maxLensX)
        SideEffect { TabBarChrome.lensX = pillX }
        val lensScale by androidx.compose.animation.core.animateFloatAsState(if (dragX != null) 1.04f else 1f, label = "lensScale")
        // 整条胶囊玻璃：对齐 iOS —— 近乎全透明白玻璃 + 轻模糊 + 底部柔和投影，几乎看不到色散彩边
        GlassBackdrop(
            Modifier.matchParentSize(),
            cornerRadius = null,
            tintColor = Color.White,
            tintAlpha = if (palette.isDark) 0.08f else 0.40f,
            refractionHeight = 12.dp,
            refractionOffset = 10.dp,
            dispersion = 0.05f,
            blurRadius = 24f,
            shadowElevation = 6.dp,
            shadowAlpha = 0.45f,
            borderColor = if (palette.isDark) Color.White.copy(alpha = 0.12f) else Color.Black.copy(alpha = 0.10f),
            interactive = false,
        )
        // 选中玻璃透镜：对齐 iOS —— 浅色下是中性灰（黑底低透明 7.5%）+ 模糊，深色下是浅灰白（白底 10%）
        Box(Modifier.offset(x = pillX, y = TAB_LENS_TOP).width(lensWidth).height(TAB_LENS_HEIGHT)
            .graphicsLayer { scaleX = lensScale; scaleY = lensScale }) {
            // 静止透镜：采样页面（不含标签前景），图标/文字在它上层保持清晰
            GlassBackdrop(
                Modifier.matchParentSize(),
                cornerRadius = TAB_LENS_HEIGHT / 2,
                tintColor = if (palette.isDark) Color.White else Color.Black,
                tintAlpha = if (palette.isDark) 0.10f else 0.075f,
                refractionHeight = 12.dp,
                refractionOffset = 10.dp,
                dispersion = 0.05f,
                blurRadius = 20f,
                shadowElevation = 7.dp,
                shadowAlpha = 0.08f,
                borderColor = if (palette.isDark) Color.White.copy(alpha = 0.10f) else Color.Black.copy(alpha = 0.07f),
                interactive = false,
                onView = { TabBarChrome.lensGlass = it },
            )
            // 按压气泡（静止时 alpha=0）：采样“页面 + 标签前景副本”，图标/文字与页面内容一起进入折射
            GlassBackdrop(
                Modifier.matchParentSize(),
                cornerRadius = TAB_LENS_HEIGHT / 2,
                tintColor = if (palette.isDark) Color.White else Color.Black,
                tintAlpha = if (palette.isDark) 0.04f else 0.02f,
                refractionHeight = 20.dp,
                refractionOffset = 20.dp,
                dispersion = 0.9f,
                blurRadius = 1f,
                shadowElevation = 0.dp,
                borderColor = if (palette.isDark) Color.White.copy(alpha = 0.10f) else Color.Black.copy(alpha = 0.07f),
                interactive = false,
                bubbleLayer = true,
                onView = { v -> v.alpha = 0f; TabBarChrome.bubbleGlass = v },
            )
        }
    }
}

/** 前景层（最顶层透明 ComposeView 内）：标签图标/文字与点击、拖拽手势，画在玻璃之上保持清晰。 */
@Composable
fun TabBarChromeLayer() {
    if (!TabBarChrome.visible) return
    val palette = LocalPalette.current
    val unselected = if (palette.isDark) Color.White else Color.Black
    val currentRoute = TabBarChrome.route
    val dragX = TabBarChrome.dragX
    val density = androidx.compose.ui.platform.LocalDensity.current
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.BottomCenter) {
        Box(Modifier.navigationBarsPadding().padding(horizontal = TAB_BAR_HPADDING, vertical = TAB_BAR_VPADDING)) {
            BoxWithConstraints(Modifier.fillMaxWidth().height(TAB_BAR_HEIGHT).widthIn(max = 520.dp)) {
                val tabWidth = maxWidth / TABS.size
                val lensWidth = tabLensWidth(tabWidth)
                val maxLensX = tabWidth * TABS.size - lensWidth
                val selectedIndex = TABS.indexOfFirst { it.route == currentRoute }.coerceAtLeast(0)
                // 拖动过程中透镜中心经过的标签高亮
                val activeIndex = dragX?.let { x -> ((x + lensWidth / 2) / tabWidth).toInt().coerceIn(0, TABS.lastIndex) } ?: selectedIndex
                Row(
                    Modifier.matchParentSize().padding(horizontal = TAB_ROW_PADDING)
                        .pointerInput(tabWidth) {
                            awaitEachGesture {
                                val down = awaitFirstDown(requireUnconsumed = false)
                                TabBarChrome.pressedIndex = ((down.position.x.toDp() + TAB_ROW_PADDING) / tabWidth).toInt().coerceIn(0, TABS.lastIndex)
                                animateLensPress(true)
                                try {
                                    val slop = viewConfiguration.touchSlop
                                    var dragging = false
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
                                            // 手指相对标签栏左边缘的位置 - 透镜半宽 = 透镜左边缘
                                            TabBarChrome.dragX = (startX.toDp() + TAB_ROW_PADDING - lensWidth / 2).coerceIn(0.dp, maxLensX)
                                        }
                                        if (dragging) {
                                            TabBarChrome.dragX = ((TabBarChrome.dragX ?: 0.dp) + dx.toDp()).coerceIn(0.dp, maxLensX)
                                            change.consume()
                                        }
                                    }
                                    if (dragging) {
                                        val center = (TabBarChrome.dragX ?: 0.dp) + lensWidth / 2
                                        val idx = (center / tabWidth).toInt().coerceIn(0, TABS.lastIndex)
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
                    val pressAmount = TabBarChrome.pressAmount
                    val pressedIndex = TabBarChrome.pressedIndex
                    TABS.forEach { tab ->
                        val tabIndex = TABS.indexOf(tab)
                        // 按压膨胀时选中标签与按住的标签图标/文字随气泡一起放大（对应 iOS 按压时气泡内的图标被放大）
                        val contentScale = when {
                            pressAmount == 0f -> 1f
                            tabIndex == selectedIndex -> 1f + 0.28f * pressAmount
                            tabIndex == pressedIndex -> 1f + 0.18f * pressAmount
                            else -> 1f
                        }
                        Column(
                            modifier = Modifier.weight(1f).fillMaxHeight()
                                .graphicsLayer { scaleX = contentScale; scaleY = contentScale }
                                .clip(RoundedCornerShape(TAB_LENS_HEIGHT / 2)).glassClickable { TabBarChrome.onSelect(tab.route) },
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.Center,
                        ) {
                            val highlighted = tabIndex == activeIndex
                            Icon(tab.icon, contentDescription = tab.title, tint = if (highlighted) palette.accent else unselected, modifier = Modifier.size(23.dp))
                            Text(
                                tab.title,
                                fontSize = 11.sp,
                                fontWeight = if (highlighted) FontWeight.SemiBold else FontWeight.Medium,
                                color = if (highlighted) palette.accent else unselected,
                                modifier = Modifier.padding(top = 2.dp),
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