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
        //   stage（采样舞台）：页面 ComposeView → overlay（常驻玻璃：胶囊 / 静止透镜 / 顶栏按钮，采样页面）
        //   bubbleOverlay（按压气泡玻璃，只采样页面 ComposeView；放在前景层之下，图标/文字始终由真实前景层在上方绘制保持清晰）
        //   chromeView（真实标签图标/文字/手势，画在玻璃之上保持清晰）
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
        // 气泡玻璃在前景层之下：图标/文字始终由最上方真实前景层绘制（清晰、不被气泡模糊/遮挡），与 iOS 一致
        root.addView(bubbleOverlay, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        root.addView(chromeView, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
        setContentView(root)
        val glassHost = GlassHost(composeView, overlay)
        // 按压气泡：自研着色器玻璃（只采样页面；图标在顶层前景层保持清晰，不参与模糊/色散，与 iOS 一致）
        if (android.os.Build.VERSION.SDK_INT >= 33) {
            val bubbleLens = BubbleLensView(this, listOf(composeView)).apply { alpha = 0f }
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
