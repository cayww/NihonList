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
 *  1) 页面通道（pageSources）：按顺序采样 页面 ComposeView + overlay 底栏玻璃层 + 真实前景图标/文字，
 *     即整条底部导航栏作为同一幅画面进入气泡，做模糊、两端边缘折射色散、染色；1:1 不放大；
 *     - 静止（press=0）：16dp 模糊 + 38% 灰底 #D2D2D6、无白边 → 均匀浅灰药丸（与静止透镜一致）；
 *     - 按压/飞行（press>0）：底色退到 2%、**无模糊**（清透玻璃）、形状清透放大，只在左右两端窄带弯折出彩色色散。
 *  2) 图标通道（chromeSource=真实前景层，气泡可见期间始终绘制）：以 1:1 清晰前景叠加在玻璃之上（落地/退霜阶段保持图标文字锐利），与页面通道共用同一 SDF/两端折射，
 *     但**不模糊、不染色、也不做任何放大**（1:1 采样）——对齐 iOS：长按放大感来自底栏整体轻微放大 + 两端边缘折射，
 *     图标/文字本身不会在气泡内二次放大，只随气泡覆盖变强调色。
 *     落地退霜阶段（press→0）仍在灰药丸之上按 1:1 绘制图标/文字，直到气泡交回静止透镜，避免图标短暂消失。
 *
 * 形状（iOS 60fps 实测，1320px）：
 *  - 静止 286x164px；按压/气泡 横向 ×1.37、纵向 ×1.26；飞行途中沿移动方向额外拉长（stretchX 峰值 ~1.34）；
 *  - 到位急刹（slosh）：宽度略收窄（-8%）的同时高度鼓出（+17%），再阻尼回落还原——像车厢里的水。
 */
@RequiresApi(Build.VERSION_CODES.TIRAMISU)
class BubbleLensView(
    context: Context,
    private val pageSources: List<View>,
    /** 叠在页面之上的底栏采样源（overlay 胶囊玻璃 + 真实前景图标/文字），仅清透按压/飞行阶段参与采样。 */
    private val barSources: List<View> = emptyList(),
    private val chromeSource: View? = null,
) : View(context) {

    companion object {
        /** 视图布局相对静止透镜的最大倍率（需覆盖膨胀、拉伸与急刹鼓出）。 */
        const val MAX_SCALE_X = 1.85f
        const val MAX_SCALE_Y = 1.65f
        private const val EXPAND_X = 0.37f
        private const val EXPAND_Y = 0.26f

        private const val STRENGTH_REST_DP = 10f   // 静止：与静止透镜 10dp 偏移一致
        private const val STRENGTH_PRESS_DP = 28f
        private const val BAND_REST_DP = 12f
        private const val BAND_PRESS_DP = 14f    // 彩色边缘只出现在紧贴玻璃边缘的窄带内，图标主体保持清晰
        private const val VERTICAL_BAND_DP = 18f        // 上下边缘折射带宽度（放大内收区域，让边缘弯曲段连到内收部分）
        private const val VERTICAL_STRENGTH_SCALE = 1.8f  // 上下向内收缩位移强度倍率（加大内收幅度）
        private const val VERTICAL_CHROMA_SCALE = 3.0f    // 上下边缘色散（彩虹彩边）增强
        private const val CHROMA_REST_DP = 1.5f
        private const val CHROMA_PRESS_DP = 5.0f
        // 静止态模糊按 dp 换算（16dp，与静止透镜 GlassBackdrop blurRadius=16f 一致，双方同步调低更通透）；
        // 按压/飞行态气泡完全不加模糊（BLUR_PRESS_DP=0），玻璃清透、图标文字锐利。
        private const val BLUR_REST_DP = 16f
        private const val BLUR_PRESS_PX = 0f
        // 任何状态（静止/按压/飞行/落地）都不画白色描边线：浅色下白边本就不明显，深色下会变成一圈突兀的亮边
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
            uniform float allEdges;
            uniform float verticalBand;
            uniform float verticalStrength;
            uniform float verticalChroma;

            float sdRB(float2 p, float2 b, float r) {
                r = min(r, min(b.x, b.y));
                float2 q = abs(p) - b + float2(r);
                return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
            }

            // 左右两端：按到左/右极值的水平距离取折射带。
            float endBand(float2 p, float2 b, float band) {
                return clamp((b.x - abs(p.x)) / max(band, 1.0), 0.0, 1.0);
            }
        """

        /** 页面通道：模糊（由前置 RenderEffect 高斯模糊完成）+ 色散 + 染色 + 方向性边缘光（无白色描边线）。 */
        private val SHADER = (COMMON + """
            uniform shader content;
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

                // 左右两端：按到极值的水平距离取折射带，沿用内侧采样（内容压缩到端边）。
                float tX = endBand(p, b, band);
                float kX = pow(1.0 - pow(tX, 0.30), 2.0);
                // 上下边缘：仅清透态采样底栏时(allEdges=1)开启。改为向外采样(+g)，把气泡外上方/下方的页面与
                // 底栏胶囊上下边缘吸进气泡内并压缩，表现为底栏上下边缘在气泡内缩小内收、带色散彩边；
                // 落地/淡出阶段(allEdges=0)上下不折射。
                float tY = clamp((b.y - abs(p.y)) / max(verticalBand, 1.0), 0.0, 1.0);
                float kY = allEdges * pow(1.0 - pow(tY, 0.30), 2.0);
                float2 refr = g * (kY * verticalStrength - kX * strength);
                float2 ca = g * (kY * verticalChroma - kX * chroma);

                // 1:1 采样：只叠加两端折射位移，内部不放大（长按放大感由底栏整体缩放 + 两端折射体现）
                // 光学放大（默认 zoom=1；点按切换 tab 的飞行态适度放大气泡内容，对齐 iOS 切换时图标/文字随气泡放大）
                float2 bp = center + (coord - center) / zoom + refr;
                half4 cr = content.eval(bp + ca);
                half4 cg = content.eval(bp);
                half4 cb = content.eval(bp - ca);
                half3 s = half3(cr.r, cg.g, cb.b);

                // 中性提亮 + 顶部内阴影（不带蓝色偏：三个通道同值；随 press 渐入，静止时与静止透镜一致）
                half3 col = mix(s, s * 1.04 + half3(0.015), grade);
                col += smoothstep(b.y * 0.35, -b.y * 1.1, p.y) * half3(0.055) * grade;
                col = mix(col, tintColor, tintAlpha);

                // 方向性边缘光
                float2 Ld = float2(cos(lightAng), sin(lightAng));
                float rim = 1.0 - smoothstep(0.0, 7.0, -d);
                col += light * rim * pow(max(dot(g, Ld), 0.0), 2.0);
                col += light * 0.45 * rim * pow(max(dot(g, -Ld), 0.0), 3.0);

                float inside = 1.0 - smoothstep(-0.8, 0.8, d);
                return half4(col * inside, inside);
            }
        """).trimIndent()

        /** 图标通道：同一两端折射/色散，但不模糊、不染色、不放大（图标/文字保持原大小与纯色，仅贴边窄带色散）。 */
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

                // 左右两端：按到极值的水平距离取折射带，沿用内侧采样（内容压缩到端边）。
                float tX = endBand(p, b, band);
                float kX = pow(1.0 - pow(tX, 0.30), 2.0);
                // 上下边缘：仅清透态采样底栏时(allEdges=1)开启。改为向外采样(+g)，把气泡外上方/下方的页面与
                // 底栏胶囊上下边缘吸进气泡内并压缩，表现为底栏上下边缘在气泡内缩小内收、带色散彩边；
                // 落地/淡出阶段(allEdges=0)上下不折射。
                float tY = clamp((b.y - abs(p.y)) / max(verticalBand, 1.0), 0.0, 1.0);
                float kY = allEdges * pow(1.0 - pow(tY, 0.30), 2.0);
                float2 refr = g * (kY * verticalStrength - kX * strength);
                float2 ca = g * (kY * verticalChroma - kX * chroma);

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

    /**
     * 形状放大进度覆盖值：<0 跟随 press（长按/按压；点按当前 tab 同样膨胀）；
     * 切换 tab 时固定为「与导航栏等高」的扁胶囊（AppNav.SWITCH_EXPAND）：不额外放大，只沿目标方向拉伸。
     */
    var expand = -1f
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

    /** 气泡内容光学放大倍率（1=不放大；点按切换 tab 飞行中略放大，长按按压保持 1）。 */
    var zoom = 1f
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

    /**
     * true（按压/飞行清透态）：页面通道采样「页面 + overlay 底栏玻璃 + 真实前景」，整条底栏进入气泡；
     * false（松手/落地退霜/淡出态）：只采样页面，避免把底栏胶囊与图标一起糊成一块模糊蒙版
     * （落地灰药丸应由 页面磨砂 + 顶部 1:1 清晰前景 组成，与静止透镜一致）。
     */
    var sampleBar = true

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

    private fun applyCommon(sh: RuntimeShader, w: Int, h: Int, pc: Float, shapeW: Float, shapeH: Float, density: Float, allEdges: Float) {
        sh.setFloatUniform("viewSize", floatArrayOf(w.toFloat(), h.toFloat()))
        sh.setFloatUniform("centerOffset", floatArrayOf(shiftX, 0f))
        sh.setFloatUniform("shapeSize", floatArrayOf(shapeW, shapeH))
        sh.setFloatUniform("cornerRadius", shapeH / 2f)
        sh.setFloatUniform("strength", (STRENGTH_REST_DP + (STRENGTH_PRESS_DP - STRENGTH_REST_DP) * pc) * density)
        sh.setFloatUniform("band", (BAND_REST_DP + (BAND_PRESS_DP - BAND_REST_DP) * pc) * density)
        sh.setFloatUniform("chroma", (CHROMA_REST_DP + (CHROMA_PRESS_DP - CHROMA_REST_DP) * pc) * density)
        sh.setFloatUniform("zoom", zoom)
        sh.setFloatUniform("allEdges", allEdges)
        sh.setFloatUniform("verticalBand", VERTICAL_BAND_DP * density)
        sh.setFloatUniform("verticalStrength", (STRENGTH_REST_DP + (STRENGTH_PRESS_DP - STRENGTH_REST_DP) * pc) * density * VERTICAL_STRENGTH_SCALE)
        sh.setFloatUniform("verticalChroma", (CHROMA_REST_DP + (CHROMA_PRESS_DP - CHROMA_REST_DP) * pc) * density * VERTICAL_CHROMA_SCALE)
    }

    private fun recordAndUpdate() {
        val w = width
        val h = height
        if (w == 0 || h == 0) return
        // 清透态采样整条底栏；松手/落地/淡出态只采样页面（灰药丸=页面磨砂+清晰前景，不出现模糊蒙版）
        val sources = if (sampleBar && barSources.isNotEmpty()) pageSources + barSources else pageSources
        recordInto(node, sources, w, h)

        val density = resources.displayMetrics.density
        val p = press.coerceAtLeast(0f)
        val pc = p.coerceIn(0f, 1f)
        val baseW = w / MAX_SCALE_X
        val baseH = h / MAX_SCALE_Y
        // 形状放大：默认跟随 press；点按其他 tab 切换时 expand=SWITCH_EXPAND（与导航栏等高），只沿切换方向拉伸
        val ex = if (expand >= 0f) expand else p
        val shapeW = baseW * (1f + EXPAND_X * ex) * stretchX
        val shapeH = baseH * (1f + EXPAND_Y * ex) * stretchY

        // 上下边缘折射只在“放大到超出导航栏”时启用：expand 约 0.78 起渐入（此时气泡高度≈62.5dp > 胶囊 58dp）；
        // 点按其他 tab 切换时 expand=SWITCH_EXPAND（高度=胶囊 58dp），不启用上下折射，不会画出缩小内收的导航栏
        val allEdges = if (sampleBar && barSources.isNotEmpty()) ((ex - 0.78f) / 0.22f).coerceIn(0f, 1f) else 0f
        applyCommon(shader, w, h, pc, shapeW, shapeH, density, allEdges)
        // 退霜曲线：press 越高越清透；静止态用 16dp 高斯模糊与静止透镜一致（退霜压在 press 后段，不拖慢变清）。
        // 模糊交给 RenderNode 的原生高斯模糊；按压（pc=1）时 blurPx=0，直接只跑着色器，气泡内完全无模糊。
        val restBlurPx = BLUR_REST_DP * density
        val defrost = 1f - pc
        val blurPx = BLUR_PRESS_PX + (restBlurPx - BLUR_PRESS_PX) * defrost * defrost * defrost
        shader.setFloatUniform("lightAng", LIGHT_ANGLE)
        shader.setFloatUniform("light", LIGHT_STRENGTH * pc)
        shader.setFloatUniform("grade", pc)
        shader.setFloatUniform("tintColor", floatArrayOf(tintR, tintG, tintB))
        shader.setFloatUniform("tintAlpha", tintAlphaBase + (tintAlphaPressed - tintAlphaBase) * pc)
        val shaderEffect = RenderEffect.createRuntimeShaderEffect(shader, "content")
        node.setRenderEffect(
            if (blurPx >= 0.5f) {
                val blurEffect = RenderEffect.createBlurEffect(blurPx, blurPx, android.graphics.Shader.TileMode.CLAMP)
                RenderEffect.createChainEffect(shaderEffect, blurEffect)
            } else {
                shaderEffect
            }
        )

        // 图标通道在气泡可见的整个周期内都要绘制：气泡位于最上层，页面通道的玻璃（含落地退霜后的灰药丸）
        // 会盖住下面的真实前景层；若清透态一结束就停画图标通道，落地收拢阶段图标/文字会消失一小段。
        // 图标/文字 1:1 采样（不放大）、中心区无折射，与静止透镜上方的真实前景层逐像素一致，交接给静止透镜时无跳变。
        val chrome = chromeSource
        if (chrome != null) {
            recordInto(chromeNode, listOf(chrome), w, h)
            applyCommon(chromeShader, w, h, pc, shapeW, shapeH, density, allEdges)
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
