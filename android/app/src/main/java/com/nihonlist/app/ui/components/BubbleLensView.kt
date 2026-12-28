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
 * 标签栏液态透镜 / 按压气泡（按 iOS 27 真机 60fps 录屏逐帧还原）。
 *
 * 双通道渲染（同一个 View 内两个 RenderNode）：
 *  1) 页面通道（pageSources）：采样页面 ComposeView，做放大（zoom）、模糊、折射色散、染色；
 *     - 静止（press=0）：24dp 大模糊 + 38% 灰底 #D2D2D6、无白边 → 均匀浅灰药丸（与静止透镜一致）；
 *     - 按压/飞行（press>0）：底色退到 2%、模糊 24→6px、形状清透放大并沿边缘弯折出彩色色散。
 *  2) 图标通道（chromeSource，气泡可见期间始终绘制）：采样标签前景副本（图标/文字），与页面通道共用同一 SDF/放大/边缘折射，
 *     但**不模糊、不染色**——对齐 iOS：气泡采样包含导航栏本身，图标/文字在气泡内清晰放大，只在贴近边缘的窄带被弯折出色散。
 *     落地退霜阶段（press→0）zoom 回到 1，仍在灰药丸之上绘制图标/文字，直到气泡交回静止透镜，避免图标短暂消失。
 *
 * 形状（iOS 60fps 实测，1320px）：
 *  - 静止 286x164px；按压/气泡 横向 ×1.37、纵向 ×1.26；飞行途中沿移动方向额外拉长（stretchX 峰值 ~1.34）；
 *  - 到位急刹（slosh）：宽度略收窄（-8%）的同时高度鼓出（+17%），再阻尼回落还原——像车厢里的水。
 */
@RequiresApi(Build.VERSION_CODES.TIRAMISU)
class BubbleLensView(context: Context, private val pageSources: List<View>, private val chromeSource: View? = null) : View(context) {

    companion object {
        /** 视图布局相对静止透镜的最大倍率（需覆盖膨胀、拉伸与急刹鼓出）。 */
        const val MAX_SCALE_X = 1.85f
        const val MAX_SCALE_Y = 1.65f
        private const val EXPAND_X = 0.37f
        private const val EXPAND_Y = 0.26f
        /** 气泡内光学放大（iOS 飞行时图标/文字约放大 1.25~1.4 倍）。 */
        private const val ZOOM_PRESS = 0.30f

        private const val STRENGTH_REST_DP = 10f   // 静止：与静止透镜 10dp 偏移一致
        private const val STRENGTH_PRESS_DP = 24f
        private const val BAND_REST_DP = 12f
        private const val BAND_PRESS_DP = 12f    // 彩色边缘只出现在紧贴玻璃边缘的窄带内，图标主体保持清晰
        private const val CHROMA_REST_DP = 1.5f
        private const val CHROMA_PRESS_DP = 3.5f
        // 静止态模糊按 dp 换算（24dp，与静止透镜 GlassBackdrop blurRadius=24f 一致），否则在 560dpi 上
        // 只有 ~7dp，落地灰药丸会透出扭曲文字纹理，切回静止透镜时出现纹理跳变。
        private const val BLUR_REST_DP = 24f
        private const val BLUR_PRESS_PX = 6f
        private const val EDGE_WIDTH_DP = 1.5f
        // 静止/落地退霜灰药丸没有白边（iOS 实测），白边只在按压/飞行清透态随 press 渐入
        private const val EDGE_OPACITY_REST = 0f
        private const val EDGE_OPACITY_PRESS = 0.85f
        private const val LIGHT_ANGLE = -2.2f
        private const val LIGHT_STRENGTH = 0.35f

        /** 几何 + 光学公共片段（两条着色器共用）。 */
        private const val COMMON = """
            uniform float2 viewSize;
            uniform float2 centerOffset;
            uniform float2 shapeSize;
            uniform float cornerRadius;
            uniform float strength;
            uniform float band;
            uniform float chroma;
            uniform float zoom;

            float sdRB(float2 p, float2 b, float r) {
                r = min(r, min(b.x, b.y));
                float2 q = abs(p) - b + float2(r);
                return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
            }
        """

        /** 页面通道：模糊（由前置 RenderEffect 高斯模糊完成）+ 色散 + 染色 + 边缘光/白边。 */
        private val SHADER = (COMMON + """
            uniform shader content;
            uniform float edgeW;
            uniform float edgeOp;
            uniform float lightAng;
            uniform float light;
            uniform float grade;
            uniform float3 tintColor;
            uniform float tintAlpha;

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

                // 光学放大：气泡内采样坐标向中心收缩后再叠加边缘折射位移（底层 content 已由链式 RenderEffect 高斯模糊）
                float2 bp = center + (coord - center) / zoom + refr;
                half4 cr = content.eval(bp + ca);
                half4 cg = content.eval(bp);
                half4 cb = content.eval(bp - ca);
                half3 s = half3(cr.r, cg.g, cb.b);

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
        """).trimIndent()

        /** 图标通道：同一放大/折射/色散，但不模糊、不染色（图标主体保持纯色清晰，仅贴边窄带色散）。 */
        private val CHROME_SHADER = (COMMON + """
            uniform shader content;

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

                float2 sp = center + (coord - center) / zoom + refr;
                half4 cr = content.eval(sp + ca);
                half4 cg = content.eval(sp);
                half4 cb = content.eval(sp - ca);
                half3 rgb = half3(cr.r, cg.g, cb.b);
                half inside = 1.0 - smoothstep(-0.8, 0.8, d);
                half a = max(cr.a, max(cg.a, cb.a)) * inside;
                return half4(rgb * inside, a);
            }
        """).trimIndent()
    }

    private val node = RenderNode("BubbleLens")
    private val chromeNode = RenderNode("BubbleLensChrome")
    private val shader = RuntimeShader(SHADER)
    private val chromeShader = RuntimeShader(CHROME_SHADER)
    private val locH = IntArray(2)
    private val locT = IntArray(2)
    /** 本帧是否已录制图标通道（气泡可见期间每帧都录制，含落地退霜阶段）。 */
    private var chromeValid = false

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

    /** 飞行途中沿水平方向的拉伸倍率（iOS 实测：移动时顺方向拉长，峰值 ~1.34）。 */
    var stretchX = 1f
        set(value) {
            field = value
            invalidate()
        }

    /** 急刹时的纵向拉伸（高度鼓出，峰值 ~1.17）；横向收窄由 stretchX<1 表达。 */
    var stretchY = 1f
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
        chromeNode.setPosition(0, 0, w, h)
    }

    private fun recordInto(target: RenderNode, sources: List<View>, w: Int, h: Int) {
        val canvas = target.beginRecording(w, h)
        getLocationInWindow(locH)
        for (s in sources) {
            if (s.width == 0) continue
            s.getLocationInWindow(locT)
            canvas.save()
            canvas.translate(-(locH[0] - locT[0]).toFloat(), -(locH[1] - locT[1]).toFloat())
            s.draw(canvas)
            canvas.restore()
        }
        target.endRecording()
    }

    private fun applyCommon(sh: RuntimeShader, w: Int, h: Int, pc: Float, shapeW: Float, shapeH: Float, density: Float) {
        sh.setFloatUniform("viewSize", floatArrayOf(w.toFloat(), h.toFloat()))
        sh.setFloatUniform("centerOffset", floatArrayOf(shiftX, 0f))
        sh.setFloatUniform("shapeSize", floatArrayOf(shapeW, shapeH))
        sh.setFloatUniform("cornerRadius", shapeH / 2f)
        sh.setFloatUniform("strength", (STRENGTH_REST_DP + (STRENGTH_PRESS_DP - STRENGTH_REST_DP) * pc) * density)
        sh.setFloatUniform("band", (BAND_REST_DP + (BAND_PRESS_DP - BAND_REST_DP) * pc) * density)
        sh.setFloatUniform("chroma", (CHROMA_REST_DP + (CHROMA_PRESS_DP - CHROMA_REST_DP) * pc) * density)
        sh.setFloatUniform("zoom", 1f + ZOOM_PRESS * pc)
    }

    private fun recordAndUpdate() {
        val w = width
        val h = height
        if (w == 0 || h == 0) return
        recordInto(node, pageSources, w, h)

        val density = resources.displayMetrics.density
        val p = press.coerceAtLeast(0f)
        val pc = p.coerceIn(0f, 1f)
        val baseW = w / MAX_SCALE_X
        val baseH = h / MAX_SCALE_Y
        val shapeW = baseW * (1f + EXPAND_X * p) * stretchX
        val shapeH = baseH * (1f + EXPAND_Y * p) * stretchY

        applyCommon(shader, w, h, pc, shapeW, shapeH, density)
        // 退霜曲线：press 越高越清透；静止态用 24dp 高斯模糊与静止透镜一致（退霜压在 press 后段，不拖慢变清）。
        // 模糊交给 RenderNode 的原生高斯模糊（与 Java/Compose 着色器链式组合），比着色器里 9 点采样更平滑，
        // 高对比文字在落地灰药丸里不会留下鬼影网格，切回静止透镜时没有纹理跳变。
        val restBlurPx = BLUR_REST_DP * density
        val defrost = 1f - pc
        val blurPx = BLUR_PRESS_PX + (restBlurPx - BLUR_PRESS_PX) * defrost * defrost * defrost
        shader.setFloatUniform("edgeW", EDGE_WIDTH_DP * density)
        shader.setFloatUniform("edgeOp", EDGE_OPACITY_REST + (EDGE_OPACITY_PRESS - EDGE_OPACITY_REST) * pc)
        shader.setFloatUniform("lightAng", LIGHT_ANGLE)
        shader.setFloatUniform("light", LIGHT_STRENGTH * pc)
        shader.setFloatUniform("grade", pc)
        shader.setFloatUniform("tintColor", floatArrayOf(tintR, tintG, tintB))
        shader.setFloatUniform("tintAlpha", tintAlphaBase + (tintAlphaPressed - tintAlphaBase) * pc)
        val blurEffect = RenderEffect.createBlurEffect(blurPx, blurPx, android.graphics.Shader.TileMode.CLAMP)
        node.setRenderEffect(
            RenderEffect.createChainEffect(RenderEffect.createRuntimeShaderEffect(shader, "content"), blurEffect)
        )

        // 图标通道在气泡可见的整个周期内都要绘制：气泡位于最上层，页面通道的玻璃（含落地退霜后的灰药丸）
        // 会盖住下面的真实前景层；若清透态一结束就停画图标通道，落地收拢阶段图标/文字会消失一小段。
        // press→0 时 zoom=1、中心区无折射，与静止透镜上方的真实前景层逐像素一致，交接给静止透镜时无跳变。
        val chrome = chromeSource
        if (chrome != null) {
            recordInto(chromeNode, listOf(chrome), w, h)
            applyCommon(chromeShader, w, h, pc, shapeW, shapeH, density)
            chromeNode.setRenderEffect(RenderEffect.createRuntimeShaderEffect(chromeShader, "content"))
            chromeValid = true
        }
    }

    override fun onDraw(canvas: Canvas) {
        if (!canvas.isHardwareAccelerated()) return
        canvas.drawRenderNode(node)
        if (chromeSource != null && chromeValid) {
            canvas.drawRenderNode(chromeNode)
        }
    }
}
