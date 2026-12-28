package com.nihonlist.app.ui.components

import android.content.Context
import android.graphics.Canvas
import android.graphics.RenderEffect
import android.graphics.RenderNode
import android.graphics.RuntimeShader
import android.graphics.Shader
import android.os.Build
import android.view.View
import android.view.ViewGroup
import android.view.ViewTreeObserver
import androidx.annotation.RequiresApi

/**
 * 标签栏按压气泡玻璃（对齐 iOS 26 交互式液态玻璃的按压气泡）。
 *
 * 与库里的 LiquidGlassView 不同，这个 View 把“膨胀 / 放大 / 折射 / 色散 / 染色”全部放在着色器里做：
 *  - 视图布局矩形固定为最大气泡尺寸（居中于透镜），不缩放视图本身，所以采样对齐始终正确；
 *  - `press` 动画值驱动：气泡形状横向 1.52x / 纵向 1.26x 膨胀（可过冲），内容整体光学放大（zoom），
 *    边缘带折射位移与色散彩虹，染色随按压变浅。
 * 采样源为“舞台”（页面 ComposeView + 标签前景副本），所以图标、文字和页面内容会一起被折射放大。
 */
@RequiresApi(Build.VERSION_CODES.TIRAMISU)
class BubbleLensView(context: Context, private val source: ViewGroup) : View(context) {

    companion object {
        /** 视图布局相对静止透镜的最大倍率（需覆盖弹簧过冲峰值）。 */
        const val MAX_SCALE_X = 1.72f
        const val MAX_SCALE_Y = 1.42f
        private const val EXPAND_X = 0.52f
        private const val EXPAND_Y = 0.26f
        private val SHADER = """
            uniform shader content;
            uniform float2 viewSize;
            uniform float2 centerOffset;
            uniform float2 shapeSize;
            uniform float cornerRadius;
            uniform float refractionHeight;
            uniform float refractionAmount;
            uniform float chromaticAberration;
            uniform float3 tintColor;
            uniform float tintAlpha;

            float sdRoundedRect(float2 p, float2 halfSize, float radius) {
                float2 q = abs(p) - (halfSize - float2(radius));
                return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
            }

            float safeSign(float v) { return v < 0.0 ? -1.0 : 1.0; }

            float2 gradSd(float2 p, float2 halfSize, float radius) {
                float2 q = abs(p) - (halfSize - float2(radius));
                if (q.x >= 0.0 || q.y >= 0.0) {
                    float2 outside = max(q, 0.0);
                    float l = length(outside);
                    if (l > 0.001) return float2(safeSign(p.x), safeSign(p.y)) * (outside / l);
                    float useX = step(q.y, q.x);
                    return float2(useX * safeSign(p.x), (1.0 - useX) * safeSign(p.y));
                }
                float gx = step(q.y, q.x);
                return float2(safeSign(p.x) * gx, safeSign(p.y) * (1.0 - gx));
            }

            float circleMap(float x) { return 1.0 - sqrt(1.0 - x * x); }

            half4 main(float2 coord) {
                float2 center = viewSize * 0.5 + centerOffset;
                float2 p = coord - center;
                float2 halfSize = shapeSize * 0.5;
                float sd = sdRoundedRect(p, halfSize, cornerRadius);
                if (sd > 0.0) return half4(0.0);
                float aa = clamp(-sd, 0.0, 1.0);

                // iOS 实测：玻璃中心（距边缘 >= 折射带宽度）完全平坦不折射，只有靠近边缘才弯折
                float2 baseCoord = coord;
                half4 color;
                if (-sd >= refractionHeight) {
                    color = content.eval(baseCoord);
                } else {
                    float d = circleMap(1.0 - (-sd) / refractionHeight) * refractionAmount;
                    float2 grad = gradSd(p, halfSize, cornerRadius);
                    float2 refracted = baseCoord + d * grad;
                    float disp = chromaticAberration * ((p.x * p.y) / max(halfSize.x * halfSize.y, 1.0));
                    float2 dcoord = d * grad * disp;
                    color = half4(0.0);
                    half4 c;
                    c = content.eval(refracted + dcoord);
                    color.r += c.r / 3.5; color.a += c.a / 7.0;
                    c = content.eval(refracted + dcoord * (2.0 / 3.0));
                    color.r += c.r / 3.5; color.g += c.g / 7.0; color.a += c.a / 7.0;
                    c = content.eval(refracted + dcoord * (1.0 / 3.0));
                    color.r += c.r / 3.5; color.g += c.g / 3.5; color.a += c.a / 7.0;
                    c = content.eval(refracted);
                    color.g += c.g / 3.5; color.a += c.a / 7.0;
                    c = content.eval(refracted - dcoord * (1.0 / 3.0));
                    color.g += c.g / 3.5; color.b += c.b / 3.0; color.a += c.a / 7.0;
                    c = content.eval(refracted - dcoord * (2.0 / 3.0));
                    color.b += c.b / 3.0; color.a += c.a / 7.0;
                    c = content.eval(refracted - dcoord);
                    color.r += c.r / 7.0; color.b += c.b / 3.0; color.a += c.a / 7.0;
                }
                color.rgb = mix(color.rgb, tintColor, tintAlpha);
                // 边缘高光：受光斜面的叠加式白光（iOS 实测没有内侧暗线，高光在浅色白底上会自然消失）
                float hl = clamp(1.0 - (-sd) / (6.0 * max(1.0, halfSize.y / 91.0)), 0.0, 1.0);
                hl = hl * hl;
                float topness = clamp(0.5 - p.y / max(halfSize.y, 1.0), 0.0, 1.0);
                color.rgb = mix(color.rgb, float3(1.0), hl * topness * 0.30);
                // 边缘 1px 抗锯齿（预乘 alpha 输出）
                return half4(color.rgb * aa, color.a * aa);
            }
        """.trimIndent()
    }

    private val node = RenderNode("BubbleLens")
    private val shader = RuntimeShader(SHADER)
    private var cachedBlurSigma = -1f
    private var cachedBlur: RenderEffect? = null
    private val locH = IntArray(2)
    private val locT = IntArray(2)

    /** 按压动画进度（0=收起，1=完全膨胀，带弹簧过冲时可略大于 1）。 */
    var press: Float = 0f
        set(value) {
            field = value
            invalidate()
        }

    /** 气泡形状中心的水平偏移（px）：整条导航栏按压时轻微放大，透镜中心随之偏移，气泡要跟着对齐。 */
    var shiftX = 0f
        set(value) {
            field = value
            invalidate()
        }

    var tintR = 0f
    var tintG = 0f
    var tintB = 0f
    var tintAlphaBase = 0.075f
    var tintAlphaPressed = 0.02f

    private val preDraw = ViewTreeObserver.OnPreDrawListener {
        // 静止（alpha=0）时不采样，避免白白每帧录制整页
        if (alpha != 0f) recordAndUpdate()
        true
    }

    init {
        setWillNotDraw(false)
    }

    override fun onAttachedToWindow() {
        super.onAttachedToWindow()
        viewTreeObserver.addOnPreDrawListener(preDraw)
    }

    override fun onDetachedFromWindow() {
        viewTreeObserver.removeOnPreDrawListener(preDraw)
        super.onDetachedFromWindow()
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        node.setPosition(0, 0, w, h)
    }

    private fun recordAndUpdate() {
        val w = width
        val h = height
        if (w == 0 || h == 0) return
        val canvas = node.beginRecording(w, h)
        getLocationInWindow(locH)
        source.getLocationInWindow(locT)
        canvas.translate(-(locH[0] - locT[0]).toFloat(), -(locH[1] - locT[1]).toFloat())
        source.draw(canvas)
        node.endRecording()

        val density = resources.displayMetrics.density
        val p = press.coerceAtLeast(0f)
        val pc = p.coerceIn(0f, 1.2f)
        val pc1 = pc.coerceAtMost(1f)
        val baseW = w / MAX_SCALE_X
        val baseH = h / MAX_SCALE_Y
        val shapeW = baseW * (1f + EXPAND_X * p)
        val shapeH = baseH * (1f + EXPAND_Y * p)
        shader.setFloatUniform("viewSize", floatArrayOf(w.toFloat(), h.toFloat()))
        shader.setFloatUniform("centerOffset", floatArrayOf(shiftX, 0f))
        shader.setFloatUniform("shapeSize", floatArrayOf(shapeW, shapeH))
        shader.setFloatUniform("cornerRadius", shapeH / 2f)
        // 对齐 iOS 实测：折射只发生在靠近边缘的窄带内，中心区域（含居中的图标）完全不折射
        shader.setFloatUniform("refractionHeight", shapeH * 0.22f)
        shader.setFloatUniform("refractionAmount", (10f + 7f * pc1) * density)
        shader.setFloatUniform("chromaticAberration", 0.05f + 0.75f * pc1)
        shader.setFloatUniform("tintColor", floatArrayOf(tintR, tintG, tintB))
        shader.setFloatUniform("tintAlpha", tintAlphaBase + (tintAlphaPressed - tintAlphaBase) * pc1)
        val shaderEffect = RenderEffect.createRuntimeShaderEffect(shader, "content")
        // 模糊只在收拢后半段（press < 0.55）逐渐出现：滑动中的气泡（press≈0.68）保持清晰，收拢时平滑升到静止透镜的 9px
        val blur = 9f * ((0.55f - p) / 0.55f).coerceIn(0f, 1f)
        val effect = if (blur > 0.4f) {
            val q = kotlin.math.round(blur * 2f) / 2f
            if (q != cachedBlurSigma) {
                cachedBlurSigma = q
                cachedBlur = RenderEffect.createBlurEffect(q, q, Shader.TileMode.CLAMP)
            }
            RenderEffect.createChainEffect(shaderEffect, cachedBlur ?: shaderEffect)
        } else shaderEffect
        node.setRenderEffect(effect)
    }

    override fun onDraw(canvas: Canvas) {
        if (!canvas.isHardwareAccelerated()) return
        canvas.drawRenderNode(node)
    }
}
