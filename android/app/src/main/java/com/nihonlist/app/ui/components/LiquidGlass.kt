package com.nihonlist.app.ui.components

import android.os.Build
import android.os.SystemClock
import android.view.MotionEvent
import android.widget.FrameLayout
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.runtime.Composable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.nihonlist.app.ui.theme.LocalPalette
import com.qmdeve.liquidglass.widget.LiquidGlassView
import kotlin.math.roundToInt

/**
 * 液态玻璃宿主：内容 ComposeView 作为采样源（source），玻璃 View 统一叠放在 overlay 层。
 * 对应 iOS 26 的 `.glassEffect(.regular)`：Android 13+ 由 AndroidLiquidGlassView 做真实折射/色散，
 * Android 12/12L 退化为半透明渐变 + 高光描边。
 */
class GlassHost(
    val source: android.view.ViewGroup,
    val overlay: FrameLayout,
    /** 按压气泡玻璃的采样源（页面 + 标签栏前景副本），使其能折射标签图标/文字。 */
    val bubbleSource: android.view.ViewGroup? = null,
    /** 按压气泡玻璃所在的顶层 overlay（位于标签前景之上）。 */
    val bubbleOverlay: FrameLayout? = null,
)

val LocalGlassHost = staticCompositionLocalOf<GlassHost?> { null }

/** 玻璃背景层：铺在内容下方（通过 overlay 渲染），[cornerRadius] 为 null 表示胶囊/圆形（高度一半）。 */
@Composable
fun GlassBackdrop(
    modifier: Modifier = Modifier,
    cornerRadius: Dp? = null,
    tintAlpha: Float? = null,
    /** 覆盖染色色相（默认浅色白 / 深色近黑）；iOS 选中透镜是浅色下的中性灰（黑底低透明）。 */
    tintColor: Color? = null,
    /** 投影高度：在 overlay 的玻璃 View 上投射，避免 Compose 层阴影被玻璃采样后把玻璃染灰。 */
    shadowElevation: Dp = 0.dp,
    /** 投影浓度（0–1），Android 默认 elevation 阴影比 iOS 重，按需调淡。 */
    shadowAlpha: Float = 1f,
    /** 玻璃边缘 1px 内描边（iOS 玻璃胶囊/透镜边缘有一圈很淡的深色细线）。 */
    borderColor: Color = Color.Transparent,
    refractionHeight: Dp = 12.dp,
    refractionOffset: Dp = 8.dp,
    dispersion: Float = 0.22f,
    blurRadius: Float = 0.01f,
    interactive: Boolean = true,
    /** 是否由本层自己把 Compose 触摸转发给玻璃 View；玻璃层与前景层分离时由前景层转发，这里设为 false。 */
    pressSelf: Boolean = true,
    /** 渲染到顶层 bubbleOverlay 并采样 bubbleSource（包含标签图标/文字），用于按压气泡。 */
    bubbleLayer: Boolean = false,
    onView: ((LiquidGlassView) -> Unit)? = null,
) {
    val palette = LocalPalette.current
    val shape = RoundedCornerShape(cornerRadius ?: 50.dp)
    val host = LocalGlassHost.current

    if (Build.VERSION.SDK_INT < 33 || host == null) {
        // Android 12 / 12L 降级：无折射，使用半透明渐变 + 高光描边近似系统超薄材质。
        val top = if (palette.isDark) Color.White.copy(alpha = 0.10f) else Color.White.copy(alpha = 0.66f)
        val bottom = if (palette.isDark) Color(0xFF1C1C1E).copy(alpha = 0.58f) else Color.White.copy(alpha = 0.46f)
        val stroke = if (palette.isDark) Color.White.copy(alpha = 0.14f) else Color.White.copy(alpha = 0.7f)
        Box(
            modifier.clip(shape)
                .background(Brush.verticalGradient(listOf(top, bottom)), shape)
                .border(0.5.dp, stroke, shape),
        )
        return
    }

    val context = LocalContext.current
    val density = LocalDensity.current
    val view = remember { LiquidGlassView(context) }
    val borderView = remember { GlassBorderView(context) }
    var appliedRadius by remember { mutableFloatStateOf(-1f) }
    val useBubble = bubbleLayer && host.bubbleOverlay != null && host.bubbleSource != null

    DisposableEffect(host) {
        view.bind(if (useBubble) host.bubbleSource!! else host.source)
        (if (useBubble) host.bubbleOverlay!! else host.overlay).addView(view, FrameLayout.LayoutParams(0, 0))
        if (borderColor.alpha > 0f) {
            borderView.paint.color = borderColor.toArgb()
            borderView.strokePx = with(density) { 0.5.dp.toPx() }
            view.addView(borderView, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))
        }
        if (shadowElevation > 0.dp) {
            view.outlineProvider = object : android.view.ViewOutlineProvider() {
                override fun getOutline(v: android.view.View, outline: android.graphics.Outline) {
                    val r = if (appliedRadius > 0f) appliedRadius else v.height / 2f
                    outline.setRoundRect(0, 0, v.width, v.height, r)
                }
            }
            view.elevation = with(density) { shadowElevation.toPx() }
            if (Build.VERSION.SDK_INT >= 28) {
                val a = (shadowAlpha.coerceIn(0f, 1f) * 255).toInt()
                view.outlineSpotShadowColor = android.graphics.Color.argb(a, 0, 0, 0)
                view.outlineAmbientShadowColor = android.graphics.Color.argb(a, 0, 0, 0)
            }
        }
        onView?.invoke(view)
        onDispose {
            (view.parent as? android.view.ViewGroup)?.removeView(view)
        }
    }

    val tint = tintColor ?: if (palette.isDark) Color(0xFF161618) else Color.White
    val alpha = tintAlpha ?: if (palette.isDark) 0.42f else 0.30f
    SideEffect {
        // 交互式液态玻璃（对应 iOS .glassEffect(.regular.interactive())）：按下时玻璃放大并出现跟随高光
        view.setTouchEffectEnabled(interactive)
        view.setTintColorRed(tint.red)
        view.setTintColorGreen(tint.green)
        view.setTintColorBlue(tint.blue)
        view.setTintAlpha(alpha)
        view.setBlurRadius(blurRadius)
        view.setDispersion(dispersion)
        // 库的 setter 会把折射高度钳制在 12–50dp、折射偏移钳制在 20–120dp；小尺寸胶囊/圆按钮若用默认的
        // 70dp 偏移会在边缘把自身前景文字折射出重影，所以这里按控件尺寸设定折射范围并直接写回字段。
        tuneRefraction(view, with(density) { refractionHeight.toPx() }, with(density) { refractionOffset.toPx() })
    }

    // 把 Compose 侧的按压/拖动转发给 overlay 里的玻璃 View，触发库自带的按压高光与缩放（不拦截 Compose 点击）
    val pressModifier = if (interactive && pressSelf && Build.VERSION.SDK_INT >= 33) Modifier.pointerInput(Unit) {
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false)
            val t0 = SystemClock.uptimeMillis()
            val e1 = MotionEvent.obtain(t0, t0, MotionEvent.ACTION_DOWN, down.position.x, down.position.y, 0)
            view.dispatchTouchEvent(e1); e1.recycle()
            var upX = down.position.x
            var upY = down.position.y
            while (true) {
                val ev = awaitPointerEvent()
                val change = ev.changes.firstOrNull { it.id == down.id } ?: break
                if (!change.pressed) { upX = change.position.x; upY = change.position.y; break }
                val mv = MotionEvent.obtain(t0, SystemClock.uptimeMillis(), MotionEvent.ACTION_MOVE, change.position.x, change.position.y, 0)
                view.dispatchTouchEvent(mv); mv.recycle()
            }
            val e2 = MotionEvent.obtain(t0, SystemClock.uptimeMillis(), MotionEvent.ACTION_UP, upX, upY, 0)
            view.dispatchTouchEvent(e2); e2.recycle()
        }
    } else Modifier

    Box(
        modifier.then(pressModifier).onGloballyPositioned { coords ->
            val w = coords.size.width
            val h = coords.size.height
            if (w <= 0 || h <= 0) return@onGloballyPositioned
            val pos = coords.positionInRoot()
            val left = pos.x.roundToInt()
            val top = pos.y.roundToInt()
            val lp = (view.layoutParams as? FrameLayout.LayoutParams) ?: FrameLayout.LayoutParams(w, h)
            if (lp.width != w || lp.height != h || lp.leftMargin != left || lp.topMargin != top) {
                lp.width = w
                lp.height = h
                lp.leftMargin = left
                lp.topMargin = top
                view.layoutParams = lp
            }
            val radius = cornerRadius?.let { with(density) { it.toPx() } } ?: (h / 2f)
            if (appliedRadius != radius) {
                appliedRadius = radius
                view.setCornerRadius(radius)
                if (borderColor.alpha > 0f) {
                    borderView.radiusPx = radius
                    borderView.invalidate()
                }
                if (shadowElevation > 0.dp) view.invalidateOutline()
            }
        },
    )
}

internal fun tuneRefraction(view: LiquidGlassView, heightPx: Float, offsetPx: Float, dispersion: Float = Float.NaN) {
    try {
        val cls = LiquidGlassView::class.java
        val fh = cls.getDeclaredField("refractionHeight").apply { isAccessible = true }
        val fo = cls.getDeclaredField("refractionOffset").apply { isAccessible = true }
        val fd = cls.getDeclaredField("dispersion").apply { isAccessible = true }
        fh.setFloat(view, heightPx)
        fo.setFloat(view, -offsetPx)
        view.setDispersion(if (dispersion.isNaN()) fd.getFloat(view) else dispersion)
    } catch (_: Throwable) {
        // 反射失败时退回库默认折射参数（20dp / 12dp），不影响玻璃基本效果
        view.setRefractionHeight(heightPx)
        view.setRefractionOffset(offsetPx)
        if (!dispersion.isNaN()) view.setDispersion(dispersion)
    }
}

/** 无 Material 水波纹（ink ripple）的点击：用于液态玻璃元素，避免水波纹与玻璃效果冲突。 */
@Composable
fun Modifier.glassClickable(enabled: Boolean = true, onClick: () -> Unit): Modifier =
    clickable(interactionSource = remember { MutableInteractionSource() }, indication = null, enabled = enabled, onClick = onClick)

/**
 * 把 Compose 侧的按压/拖动转发给 overlay 里的玻璃 View，触发库自带的按压高光与缩放。
 * 前景层（标签栏图标文字）与玻璃层分属两个 ComposeView 时，由前景层调用并传入玻璃 View。
 * [xOffsetPx] 为玻璃 View 相对手势节点的水平偏移（透镜在标签栏中的位置）。
 */
@Composable
fun Modifier.glassPressForward(viewProvider: () -> LiquidGlassView?, xOffsetPx: () -> Float): Modifier {
    val currentView = rememberUpdatedState(viewProvider)
    val currentOffset = rememberUpdatedState(xOffsetPx)
    return Modifier.pointerInput(Unit) {
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false)
            val view = currentView.value.invoke() ?: return@awaitEachGesture
            val offX = currentOffset.value.invoke()
            val t0 = SystemClock.uptimeMillis()
            val e1 = MotionEvent.obtain(t0, t0, MotionEvent.ACTION_DOWN, down.position.x - offX, down.position.y, 0)
            view.dispatchTouchEvent(e1); e1.recycle()
            var upX = down.position.x - offX
            var upY = down.position.y
            while (true) {
                val ev = awaitPointerEvent()
                val change = ev.changes.firstOrNull { it.id == down.id } ?: break
                if (!change.pressed) { upX = change.position.x - offX; upY = change.position.y; break }
                val mv = MotionEvent.obtain(t0, SystemClock.uptimeMillis(), MotionEvent.ACTION_MOVE, change.position.x - offX, change.position.y, 0)
                view.dispatchTouchEvent(mv); mv.recycle()
            }
            val e2 = MotionEvent.obtain(t0, SystemClock.uptimeMillis(), MotionEvent.ACTION_UP, upX, upY, 0)
            view.dispatchTouchEvent(e2); e2.recycle()
        }
    }
}


/** 画在玻璃 View 之上的 1px 圆角描边（位于 overlay 层，不参与玻璃采样）。 */
private class GlassBorderView(context: android.content.Context) : android.view.View(context) {
    var radiusPx = 0f
    var strokePx = 1f
    val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
        style = android.graphics.Paint.Style.STROKE
    }
    private val rect = android.graphics.RectF()

    override fun onDraw(canvas: android.graphics.Canvas) {
        val inset = strokePx / 2f
        rect.set(inset, inset, width - inset, height - inset)
        paint.strokeWidth = strokePx
        canvas.drawRoundRect(rect, radiusPx, radiusPx, paint)
    }
}
