package com.nihonlist.app

import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.Surface
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.ComposeView
import com.nihonlist.app.ui.components.BubbleLensView
import com.nihonlist.app.ui.components.GlassHost
import com.nihonlist.app.ui.components.LocalGlassHost
import com.nihonlist.app.ui.nav.NihonListApp
import com.nihonlist.app.ui.nav.TabBarChrome
import com.nihonlist.app.ui.nav.TabBarChromeLayer
import com.nihonlist.app.ui.theme.LocalPalette
import com.nihonlist.app.ui.theme.NihonListTheme

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()

        // 层级（自下而上）：
        //   stage（采样舞台）：sampleChrome（标签前景副本，垫在最底层被页面遮住，仅供气泡图标通道采样）
        //                      → 页面 ComposeView → overlay（常驻玻璃：胶囊 / 静止透镜 / 顶栏按钮，采样页面）
        //   chromeView（真实标签图标/文字/手势）
        //   bubbleOverlay（按压气泡玻璃：页面通道 + 图标通道，位于最上层——气泡内由它绘制放大/折射后的图标，天然覆盖下面的真实图标）
        val root = FrameLayout(this)
        val stage = FrameLayout(this)
        val composeView = ComposeView(this)
        // 前景副本：与真实前景同一套 TabBarChromeLayer，仅在气泡激活时通过 TabBarChrome 高亮状态着色；垫在页面之下被遮挡
        val sampleChrome = ComposeView(this).apply {
            setBackgroundColor(android.graphics.Color.TRANSPARENT)
            // 仅用于图标通道采样，不参与无障碍语义（真实前景层已提供标签语义）
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
        }
        stage.addView(sampleChrome, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        stage.addView(composeView, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        // overlay / bubbleOverlay 只负责显示玻璃，不能消费真实触摸
        val overlay = object : FrameLayout(this) {
            override fun dispatchTouchEvent(ev: android.view.MotionEvent?): Boolean = false
            override fun onInterceptTouchEvent(ev: android.view.MotionEvent?): Boolean = false
        }
        stage.addView(overlay, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        val chromeView = ComposeView(this).apply { setBackgroundColor(android.graphics.Color.TRANSPARENT) }
        val bubbleOverlay = object : FrameLayout(this) {
            override fun dispatchTouchEvent(ev: android.view.MotionEvent?): Boolean = false
            override fun onInterceptTouchEvent(ev: android.view.MotionEvent?): Boolean = false
        }
        root.addView(stage, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        root.addView(chromeView, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        // 气泡玻璃在最上层（高于真实前景层）：气泡内图标/文字由图标通道自行采样渲染（放大+贴边色散），气泡外透明露出真实前景
        root.addView(bubbleOverlay, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        setContentView(root)
        val glassHost = GlassHost(composeView, overlay)
        TabBarChrome.sampleChrome = sampleChrome
        // 按压气泡：自研着色器玻璃（页面通道采样页面，图标通道采样前景副本）
        if (android.os.Build.VERSION.SDK_INT >= 33) {
            val bubbleLens = BubbleLensView(this, listOf(composeView), sampleChrome).apply { alpha = 0f }
            bubbleOverlay.addView(bubbleLens, FrameLayout.LayoutParams(0, 0))
            TabBarChrome.bubbleLens = bubbleLens
        }

        composeView.setContent {
            CompositionLocalProvider(LocalGlassHost provides glassHost) {
                NihonListTheme {
                    Surface(modifier = Modifier.fillMaxSize(), color = LocalPalette.current.background) {
                        NihonListApp()
                    }
                }
            }
        }
        chromeView.setContent {
            NihonListTheme {
                TabBarChromeLayer()
            }
        }
        sampleChrome.setContent {
            NihonListTheme {
                TabBarChromeLayer(sample = true)
            }
        }
    }

    override fun onStop() {
        super.onStop()
        (application as NihonListApplication).container.speech.onAppBackgrounded()
    }
}
