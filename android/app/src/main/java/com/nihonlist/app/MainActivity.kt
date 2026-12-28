package com.nihonlist.app

import android.os.Bundle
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
        //   stage（采样舞台）：页面 ComposeView → overlay（常驻玻璃：底栏胶囊 / 静止透镜 / 顶栏按钮，采样页面）
        //   chromeView（真实标签图标/文字/手势）
        //   bubbleOverlay（按压气泡玻璃，位于最上层；清透态采样 = 页面 + chromeView 真实前景图标/文字。
        //                  不采样 overlay：否则气泡内会再叠出底栏胶囊玻璃与静止透镜的第二层灰影/重影）
        val root = FrameLayout(this)
        val stage = FrameLayout(this)
        val composeView = ComposeView(this)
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
        // 气泡玻璃在最上层（高于真实前景层）：气泡内绘制它自己采样并经着色器折射后的清透玻璃画面
        root.addView(bubbleOverlay, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        setContentView(root)
        val glassHost = GlassHost(composeView, overlay)
        // 按压气泡：自研着色器玻璃——清透态页面通道采样「页面 + 真实前景图标/文字」（不含 overlay 的底栏玻璃），
        // 气泡里看到的是被折射的页面内容与前景标签；图标通道在气泡可见期间以 1:1 清晰叠加前景
        if (android.os.Build.VERSION.SDK_INT >= 33) {
            // 清透态=页面+前景图标/文字采样（不采样 overlay 底栏玻璃）；落地/松手态自动退回纯页面采样
            val bubbleLens = BubbleLensView(this, listOf(composeView), listOf(chromeView), chromeView).apply { alpha = 0f }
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
    }

    override fun onStop() {
        super.onStop()
        (application as NihonListApplication).container.speech.onAppBackgrounded()
    }
}
