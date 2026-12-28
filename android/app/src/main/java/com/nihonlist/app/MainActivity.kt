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
import com.nihonlist.app.ui.components.GlassHost
import com.nihonlist.app.ui.components.LocalGlassHost
import com.nihonlist.app.ui.nav.NihonListApp
import com.nihonlist.app.ui.nav.TabBarChromeLayer
import com.nihonlist.app.ui.theme.LocalPalette
import com.nihonlist.app.ui.theme.NihonListTheme

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()

        // 内容 ComposeView 作为液态玻璃的采样源；玻璃 View 叠放在同级 overlay 层，
        // 这样采样源不包含玻璃自身（避免 RenderNode 自引用），玻璃也能盖在滚动内容之上。
        val root = FrameLayout(this)
        val composeView = ComposeView(this)
        // overlay 只负责显示玻璃，不能消费真实触摸（玻璃按压效果由 Compose 侧转发合成事件触发）
        val overlay = object : FrameLayout(this) {
            override fun dispatchTouchEvent(ev: android.view.MotionEvent?): Boolean = false
            override fun onInterceptTouchEvent(ev: android.view.MotionEvent?): Boolean = false
        }
        root.addView(composeView, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        root.addView(overlay, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        // 顶层前景 ComposeView：只渲染底部标签栏的图标/文字与手势，画在玻璃之上（玻璃只折射其背后的页面内容）
        val chromeView = ComposeView(this).apply { setBackgroundColor(android.graphics.Color.TRANSPARENT) }
        root.addView(chromeView, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        setContentView(root)
        val glassHost = GlassHost(composeView, overlay)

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
