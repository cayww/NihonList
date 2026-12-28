package com.nihonlist.app.ui.components

import android.content.Context
import android.graphics.Canvas
import android.graphics.RenderEffect
import android.graphics.RenderNode
import android.graphics.RuntimeShader
import android.os.Build
import android.view.View
import android.view.ViewTreeObserver
import androidx.annotation.RequiresApi

/**
 * 标签栏按压气泡玻璃（对齐 iOS 26 交互式液态玻璃的按压气泡）。
 *
 * 着色器公式参考《LiquidGlass-Pack v2.0》的 WebGL 片元着色器并移植为 AGSL：
 *  - SDF 圆角矩形 + 中心差分梯度；折射带 t=clamp(-d/band,0,1)，k=(1-t^0.30)^2（位移高度集中在边缘，中心不变）
 *  - 折射采样偏移 -g*k*strength；色散 R/G/B 三通道分别沿 ±g*k*chroma 偏移
 *  - 内部九点平均模糊（按 press 在 24px→6px 之间插值：静止态大模糊溶解文字、按压时清透）
 *  - 外圈 1.5dp 白边（静止 0.30 → 按压 0.85）+ 方向性边缘光；不加阴影；冷白提亮与顶部内阴影随 press 渐入
 *
 * 视图布局矩形固定为最大气泡尺寸（居中于透镜），不缩放视图本身，采样对齐始终正确；
 * `press` 动画值驱动（iOS 实测）：气泡形状横向 1.37x / 纵向 1.26x 膨胀（可过冲），折射/色散/白边光效随之增强。
 * 采样源为“页面 ComposeView”（不含标签前景与磨砂胶囊）：图标/文字在顶层前景层保持清晰不参与模糊/色散（与 iOS 一致），
 * 气泡自己按 press 插值染色/模糊/折射：
 * 静止态（press=0：24px 模糊 + 灰 46% 染色 + 淡白边）与静止透镜一致便于即时交接；按压时退霜清透、边缘弯折出色散。
 */
@RequiresApi(Build.VERSION_CODES.TIRAMISU)
class BubbleLensView(context: Context, private val sources: List<View>) : View(context) {

    companion object {
        /** 视图布局相对静止透镜的最大倍率（需覆盖弹簧过冲峰值）。 */
        // iOS 真机实测（1320x2868 录屏测量）：静止透镜 284x156px，按压气泡 390x198px → 横向 1.37x、纵向 1.25x
        const val MAX_SCALE_X = 1.60f
        const val MAX_SCALE_Y = 1.42f
        private const val EXPAND_X = 0.37f
        private const val EXPAND_Y = 0.26f

        // 参考 LiquidGlass-Pack v2.0 参数表（dp ≈ CSS px）；因气泡采样包含图标/文字（pack 里图标在 canvas 之上不参与折射），
        // 按压时的 strength/chroma 相对 pack 默认（40/12）按比例收敛，避免图标被撕裂
        private const val STRENGTH_REST_DP = 10f   // 静止：与静止透镜 10dp 偏移一致
        private const val STRENGTH_PRESS_DP = 24f
        private const val BAND_REST_DP = 12f
        private const val BAND_PRESS_DP = 12f    // iOS 实测：彩色边缘只出现在紧贴玻璃边缘的窄带内，图标主体保持清晰
        private const val CHROMA_REST_DP = 1.5f
        private const val CHROMA_PRESS_DP = 3.5f
        private const val BLUR_REST_PX = 24f         // 静止：与静止透镜一致（大模糊 + 灰色底 38% → 背后文字完全溶解成均匀灰药丸）
        private const val BLUR_PRESS_PX = 8f        // 按压：气泡清透，背景文字呈柔和虚影
        private const val EDGE_WIDTH_DP = 1.5f
        private const val EDGE_OPACITY_REST = 0.30f  // 静止：极淡白边（iOS 静止透镜几乎看不到描边）
        private const val EDGE_OPACITY_PRESS = 0.85f // 按压：清透边缘的亮白细边
        private const val LIGHT_ANGLE = -2.2f
        private const val LIGHT_STRENGTH = 0.35f

        private val SHADER = """
            uniform shader content;
            uniform float2 viewSize;
            uniform float2 centerOffset;
            uniform float2 shapeSize;
            uniform float cornerRadius;
            uniform float strength;
            uniform float band;
            uniform float chroma;
            uniform float blurPx;
            uniform float edgeW;
            uniform float edgeOp;
            uniform float lightAng;
            uniform float light;
            uniform float grade;
            uniform float3 tintColor;
            uniform float tintAlpha;

            float sdRB(float2 p, float2 b, float r) {
                r = min(r, min(b.x, b.y));
                float2 q = abs(p) - b + float2(r);
                return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
            }

            half3 tapAt(float2 px, float2 ca) {
                half4 cr = content.eval(px + ca);
                half4 cg = content.eval(px);
                half4 cb = content.eval(px - ca);
                return half3(cr.r, cg.g, cb.b);
            }

            half4 main(float2 coord) {
                float2 center = viewSize * 0.5 + centerOffset;
                float2 p = coord - center;
                float2 b = shapeSize * 0.5;
                float d = sdRB(p, b, cornerRadius);
                if (d > 3.0) return half4(0.0);

                float e = 1.5;
                float2 g = normalize(float2(
                    sdRB(p + float2(e, 0.0), b, cornerRadius) - sdRB(p - float2(e, 0.0), b, cornerRadius),
                    sdRB(p + float2(0.0, e), b, cornerRadius) - sdRB(p - float2(0.0, e), b, cornerRadius)
                ) + 1e-6);

                float t = clamp(-d / max(band, 1.0), 0.0, 1.0);
                float k = pow(1.0 - pow(t, 0.30), 2.0);
                float2 refr = -g * k * strength;
                float2 ca = -g * k * chroma;
                // 3x3 九点模糊（平滑虚化：十字 ±bs 与对角 ±0.707bs，避免五点在大半径下出现重影）
                float2 bp = coord + refr;
                float bs = blurPx;
                float dg = bs * 0.7071;
                half3 s = tapAt(bp, ca) * 2.0
                    + tapAt(bp + float2(bs, 0.0), ca) + tapAt(bp - float2(bs, 0.0), ca)
                    + tapAt(bp + float2(0.0, bs), ca) + tapAt(bp - float2(0.0, bs), ca)
                    + tapAt(bp + float2(dg, dg), ca) + tapAt(bp - float2(dg, dg), ca)
                    + tapAt(bp + float2(dg, -dg), ca) + tapAt(bp - float2(dg, -dg), ca);
                s /= 10.0;

                // 冷白提亮 + 顶部内阴影（随 press 渐入，静止时与静止透镜一致）
                half3 col = mix(s, s * 1.06 + half3(0.015, 0.025, 0.048), grade);
                col += smoothstep(b.y * 0.35, -b.y * 1.1, p.y) * half3(0.055, 0.075, 0.105) * grade;
                col = mix(col, tintColor, tintAlpha);

                // 方向性边缘光
                float2 Ld = float2(cos(lightAng), sin(lightAng));
                float rim = 1.0 - smoothstep(0.0, 7.0, -d);
                col += light * rim * pow(max(dot(g, Ld), 0.0), 2.0);
                col += light * 0.45 * rim * pow(max(dot(g, -Ld), 0.0), 3.0);

                // 外圈细白边
                float line = 1.0 - smoothstep(0.0, edgeW, abs(d));
                col = mix(col, half3(1.0), line * edgeOp);

                float inside = 1.0 - smoothstep(-0.8, 0.8, d);
                float a = max(inside, line * edgeOp);
                return half4(col * a, a);
            }
        """.trimIndent()
    }

    private val node = RenderNode("BubbleLens")
    private val shader = RuntimeShader(SHADER)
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
    var tintAlphaBase = 0f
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
        for (s in sources) {
            if (s.alpha == 0f || s.width == 0) continue
            s.getLocationInWindow(locT)
            canvas.save()
            canvas.translate(-(locH[0] - locT[0]).toFloat(), -(locH[1] - locT[1]).toFloat())
            s.draw(canvas)
            canvas.restore()
        }
        node.endRecording()

        val density = resources.displayMetrics.density
        val p = press.coerceAtLeast(0f)
        val pc = p.coerceIn(0f, 1f)
        val baseW = w / MAX_SCALE_X
        val baseH = h / MAX_SCALE_Y
        val shapeW = baseW * (1f + EXPAND_X * p)
        val shapeH = baseH * (1f + EXPAND_Y * p)

        shader.setFloatUniform("viewSize", floatArrayOf(w.toFloat(), h.toFloat()))
        shader.setFloatUniform("centerOffset", floatArrayOf(shiftX, 0f))
        shader.setFloatUniform("shapeSize", floatArrayOf(shapeW, shapeH))
        shader.setFloatUniform("cornerRadius", shapeH / 2f)
        shader.setFloatUniform("strength", (STRENGTH_REST_DP + (STRENGTH_PRESS_DP - STRENGTH_REST_DP) * pc) * density)
        shader.setFloatUniform("band", (BAND_REST_DP + (BAND_PRESS_DP - BAND_REST_DP) * pc) * density)
        shader.setFloatUniform("chroma", (CHROMA_REST_DP + (CHROMA_PRESS_DP - CHROMA_REST_DP) * pc) * density)
        shader.setFloatUniform("blurPx", BLUR_REST_PX + (BLUR_PRESS_PX - BLUR_REST_PX) * pc)
        shader.setFloatUniform("edgeW", EDGE_WIDTH_DP * density)
        shader.setFloatUniform("edgeOp", EDGE_OPACITY_REST + (EDGE_OPACITY_PRESS - EDGE_OPACITY_REST) * pc)
        shader.setFloatUniform("lightAng", LIGHT_ANGLE)
        shader.setFloatUniform("light", LIGHT_STRENGTH * pc)
        shader.setFloatUniform("grade", pc)
        shader.setFloatUniform("tintColor", floatArrayOf(tintR, tintG, tintB))
        shader.setFloatUniform("tintAlpha", tintAlphaBase + (tintAlphaPressed - tintAlphaBase) * pc)
        node.setRenderEffect(RenderEffect.createRuntimeShaderEffect(shader, "content"))
    }

    override fun onDraw(canvas: Canvas) {
        if (!canvas.isHardwareAccelerated()) return
        canvas.drawRenderNode(node)
    }
}
