package com.nihonlist.app.ui.components

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nihonlist.app.ui.theme.LocalPalette
import java.util.Locale

/**
 * 液态玻璃气泡 / 底栏玻璃的可调参数（默认值 = 当前线上手调值）。
 * 调试面板（[GlassTuneOverlay]）实时改写这些字段，[BubbleLensView] 着色器与底栏 GlassBackdrop 每次读取最新值：
 *  - 气泡着色器参数（折射偏移 strength / 折射带高度 band / 色散 chroma / 静止模糊 / 形状膨胀与飞行拉伸、急刹幅度）
 *  - 底栏胶囊玻璃与静止透镜（LiquidGlassView 的 refractionHeight / refractionOffset / dispersion / blur）
 */
object GlassTuning {
    // ===== 气泡着色器（BubbleLensView）=====
    // 静止态取 shayxo《iOS 27 calibration study / measured model》实测值（Tint 50）：
    //   rest 位移峰值 ≈0.343R、恒等半径 ≈0.46R、宽核 sigma 15.5dp、色散 ≈0.006·W；R=透镜圆角半径 26dp。
    // 按压/飞行清透态保留手调强档：气泡要把整条导航栏折进来（胶囊上下边缘被吸进气泡内收并带色散），
    // 实测 held-lens 模型（外带 0.3R）不适用于本着色器，调小后气泡看起来像忽略了导航栏。
    /** 折射偏移：静止态（≈0.343×R26 = 8.9dp；与静止透镜一致） */
    var strengthRest by mutableFloatStateOf(8.9f)
    /** 折射偏移：按压/飞行清透态（32 太陡会让两端图标文字左右滑移，降为 22 仍能明显弯折胶囊边缘） */
    var strengthPress by mutableFloatStateOf(22f)
    /** 折射带高度（横向/两端）：静止（≈0.46R = 12dp，到此处回归恒等） */
    var bandRest by mutableFloatStateOf(12f)
    /** 折射带高度（横向/两端）：按压/飞行（14→22 把位移摊到更宽的带，位移场斜率更缓、不再拖影滑移） */
    var bandPress by mutableFloatStateOf(22f)
    /** 折射带高度（上下边缘，清透态） */
    var verticalBand by mutableFloatStateOf(14f)
    /** 上下内收折射偏移倍率（基于当前 strength；1.8→1.3 减轻圆角处的斜向拉扯） */
    var verticalStrengthScale by mutableFloatStateOf(1.3f)
    /** 上下边缘色散倍率（基于当前 chroma；3.0→2.0 减轻竖向彩色拖影） */
    var verticalChromaScale by mutableFloatStateOf(2.0f)
    /** 色散（dp）：静止（0.006×W15.6dp ≈ 0.1dp） */
    var chromaRest by mutableFloatStateOf(0.1f)
    /** 色散（dp）：按压/飞行（5→2.5，削弱文字边缘的彩色重影与抖动感） */
    var chromaPress by mutableFloatStateOf(2.5f)
    /** 静止态模糊半径（dp）：宽核 sigma 15.5dp */
    var blurRest by mutableFloatStateOf(15.5f)
    /** 形状：按压横向膨胀率 */
    var expandX by mutableFloatStateOf(0.37f)
    /** 形状：按压纵向膨胀率 */
    var expandY by mutableFloatStateOf(0.26f)
    /** 形状：点按切换时气泡固定膨胀进度（与导航栏等高的扁胶囊） */
    var switchExpand by mutableFloatStateOf(0.44f)
    /** 飞行途中横向拉伸峰值 */
    var flightStretch by mutableFloatStateOf(0.56f)
    /** 落地急刹横向收窄 */
    var sloshShorten by mutableFloatStateOf(0.08f)
    /** 落地急刹纵向鼓出 */
    var sloshBulge by mutableFloatStateOf(0.17f)

    // ===== 底栏胶囊玻璃（LiquidGlassView）=====
    // 折射高度/偏移对应库里的 refractionHeight(带高) / refractionAmount(最大位移)：
    // 实测带高 W=0.6R、最大位移 ≈0.343R；胶囊 R=29dp（58dp 高）→ 17.4 / 9.9dp。色散实测 0.006（0.05 过饱和）。
    var barRefractionHeight by mutableFloatStateOf(17.4f)
    var barRefractionOffset by mutableFloatStateOf(9.9f)
    var barDispersion by mutableFloatStateOf(0.006f)
    /** 宽核 sigma 15.5dp（shayxo 2e；liquid_glass_widgets 的 frost=8 是另一种参数化，取实测 sigma） */
    var barBlur by mutableFloatStateOf(15.5f)

    // ===== 静止透镜（LiquidGlassView）=====
    // 透镜 R=26dp → W=0.6R=15.6dp，最大位移 0.343R=8.9dp。
    var lensRefractionHeight by mutableFloatStateOf(15.6f)
    var lensRefractionOffset by mutableFloatStateOf(8.9f)
    var lensDispersion by mutableFloatStateOf(0.006f)
    var lensBlur by mutableFloatStateOf(15.5f)

    // ===== 调参面板状态 =====
    /** 面板是否展开 */
    var panelOpen by mutableStateOf(false)
    /** 面板收起后右上角是否保留小浮标，便于在标签栏页随时点开 */
    var chipVisible by mutableStateOf(false)

    fun reset() {
        strengthRest = 8.9f
        strengthPress = 22f
        bandRest = 12f
        bandPress = 22f
        verticalBand = 14f
        verticalStrengthScale = 1.3f
        verticalChromaScale = 2.0f
        chromaRest = 0.1f
        chromaPress = 2.5f
        blurRest = 15.5f
        expandX = 0.37f
        expandY = 0.26f
        switchExpand = 0.44f
        flightStretch = 0.56f
        sloshShorten = 0.08f
        sloshBulge = 0.17f
        barRefractionHeight = 17.4f
        barRefractionOffset = 9.9f
        barDispersion = 0.006f
        barBlur = 15.5f
        lensRefractionHeight = 15.6f
        lensRefractionOffset = 8.9f
        lensDispersion = 0.006f
        lensBlur = 15.5f
    }
}

/** 玻璃气泡调参面板：覆盖屏幕上方约 2/3，底部标签栏保持可点，改参数即可实时看按压/切换气泡效果。 */
@Composable
fun GlassTuneOverlay() {
    val palette = LocalPalette.current
    if (GlassTuning.panelOpen) {
        BackHandler { GlassTuning.panelOpen = false }
        Box(Modifier.fillMaxSize()) {
            Column(
                Modifier.align(Alignment.TopCenter).fillMaxWidth().fillMaxHeight(0.70f)
                    .clip(RoundedCornerShape(bottomStart = 22.dp, bottomEnd = 22.dp))
                    .background(palette.card),
            ) {
                Row(
                    Modifier.fillMaxWidth().padding(start = 16.dp, end = 10.dp, top = 34.dp, bottom = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text("玻璃气泡参数", color = if (palette.isDark) Color.White else Color.Black, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                    TuneChip("重置") { GlassTuning.reset() }
                    TuneChip("收起") { GlassTuning.panelOpen = false }
                }
                Text(
                    "底部标签栏仍可操作：长按当前标签看按压气泡，点按/拖动切换看飞行与落地。",
                    color = palette.secondaryText, fontSize = 11.sp, modifier = Modifier.padding(horizontal = 16.dp, vertical = 2.dp),
                )
                LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = 16.dp, vertical = 8.dp)) {
                    item { TuneGroup("气泡 · 折射") }
                    item { TuneSlider("折射偏移·按压", GlassTuning.strengthPress, 0f..60f) { GlassTuning.strengthPress = it } }
                    item { TuneSlider("折射偏移·静止", GlassTuning.strengthRest, 0f..40f) { GlassTuning.strengthRest = it } }
                    item { TuneSlider("折射带高度·按压(两端)", GlassTuning.bandPress, 0f..40f) { GlassTuning.bandPress = it } }
                    item { TuneSlider("折射带高度·静止(两端)", GlassTuning.bandRest, 0f..40f) { GlassTuning.bandRest = it } }
                    item { TuneSlider("折射高度·上下边缘", GlassTuning.verticalBand, 0f..48f) { GlassTuning.verticalBand = it } }
                    item { TuneSlider("上下折射强度倍率", GlassTuning.verticalStrengthScale, 0f..4f) { GlassTuning.verticalStrengthScale = it } }
                    item { TuneSlider("上下色散倍率", GlassTuning.verticalChromaScale, 0f..6f) { GlassTuning.verticalChromaScale = it } }
                    item { TuneSlider("色散·按压", GlassTuning.chromaPress, 0f..2f, 2) { GlassTuning.chromaPress = it } }
                    item { TuneSlider("色散·静止", GlassTuning.chromaRest, 0f..2f, 2) { GlassTuning.chromaRest = it } }
                    item { TuneSlider("静止模糊(dp)", GlassTuning.blurRest, 0f..32f) { GlassTuning.blurRest = it } }

                    item { TuneGroup("气泡 · 形状与动画") }
                    item { TuneSlider("按压横向膨胀", GlassTuning.expandX, 0f..0.8f) { GlassTuning.expandX = it } }
                    item { TuneSlider("按压纵向膨胀", GlassTuning.expandY, 0f..0.8f) { GlassTuning.expandY = it } }
                    item { TuneSlider("切换扁胶囊膨胀", GlassTuning.switchExpand, 0f..1f) { GlassTuning.switchExpand = it } }
                    item { TuneSlider("飞行横向拉伸", GlassTuning.flightStretch, 0f..1.2f) { GlassTuning.flightStretch = it } }
                    item { TuneSlider("落地急刹收窄", GlassTuning.sloshShorten, 0f..0.3f) { GlassTuning.sloshShorten = it } }
                    item { TuneSlider("落地急刹鼓出", GlassTuning.sloshBulge, 0f..0.4f) { GlassTuning.sloshBulge = it } }

                    item { TuneGroup("底栏胶囊玻璃（LiquidGlassView）") }
                    item { TuneSlider("折射高度", GlassTuning.barRefractionHeight, 0f..40f) { GlassTuning.barRefractionHeight = it } }
                    item { TuneSlider("折射偏移", GlassTuning.barRefractionOffset, 0f..40f) { GlassTuning.barRefractionOffset = it } }
                    item { TuneSlider("色散", GlassTuning.barDispersion, 0f..0.5f, 3) { GlassTuning.barDispersion = it } }
                    item { TuneSlider("模糊半径", GlassTuning.barBlur, 0f..32f) { GlassTuning.barBlur = it } }

                    item { TuneGroup("静止透镜（LiquidGlassView）") }
                    item { TuneSlider("折射高度", GlassTuning.lensRefractionHeight, 0f..40f) { GlassTuning.lensRefractionHeight = it } }
                    item { TuneSlider("折射偏移", GlassTuning.lensRefractionOffset, 0f..40f) { GlassTuning.lensRefractionOffset = it } }
                    item { TuneSlider("色散", GlassTuning.lensDispersion, 0f..0.5f, 3) { GlassTuning.lensDispersion = it } }
                    item { TuneSlider("模糊半径", GlassTuning.lensBlur, 0f..32f) { GlassTuning.lensBlur = it } }
                }
            }
        }
    } else if (GlassTuning.chipVisible) {
        Box(Modifier.fillMaxSize()) {
            Text(
                "玻璃参数",
                color = Color.White,
                fontSize = 11.sp,
                fontWeight = FontWeight.Medium,
                modifier = Modifier.align(Alignment.TopEnd).padding(top = 74.dp, end = 10.dp)
                    .clip(RoundedCornerShape(12.dp)).background(Color(0xCC1C1C1E))
                    .clickable { GlassTuning.panelOpen = true }
                    .padding(horizontal = 10.dp, vertical = 6.dp),
            )
        }
    }
}

@Composable
private fun TuneChip(label: String, onClick: () -> Unit) {
    val palette = LocalPalette.current
    Text(
        label,
        color = palette.accent,
        fontSize = 13.sp,
        fontWeight = FontWeight.Medium,
        modifier = Modifier.padding(start = 8.dp).clip(RoundedCornerShape(12.dp)).clickable(onClick = onClick).padding(horizontal = 10.dp, vertical = 6.dp),
    )
}

@Composable
private fun TuneGroup(title: String) {
    Text(title, color = LocalPalette.current.accent, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(top = 10.dp, bottom = 2.dp))
}

@Composable
private fun TuneSlider(label: String, value: Float, range: ClosedFloatingPointRange<Float>, digits: Int = 2, onChange: (Float) -> Unit) {
    val palette = LocalPalette.current
    Column(Modifier.fillMaxWidth().padding(vertical = 1.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) {
            Text(label, color = if (palette.isDark) Color.White else Color.Black, fontSize = 13.sp)
            Text(String.format(Locale.US, "%.${digits}f", value), color = palette.secondaryText, fontSize = 12.sp)
        }
        Slider(
            value = value.coerceIn(range.start, range.endInclusive),
            onValueChange = onChange,
            valueRange = range,
            colors = SliderDefaults.colors(thumbColor = palette.accent, activeTrackColor = palette.accent, inactiveTrackColor = palette.softFill),
            modifier = Modifier.fillMaxWidth().padding(top = 0.dp),
        )
    }
}
