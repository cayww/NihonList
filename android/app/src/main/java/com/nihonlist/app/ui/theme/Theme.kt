package com.nihonlist.app.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.sp
import ui.feice.mochi.theme.ColorSchemeMode
import ui.feice.mochi.theme.MochiTheme
import ui.feice.mochi.theme.ThemeController

/**
 * 色彩（对应 iOS Theme/Theme.swift 的 Color 扩展）：
 *  brandAccent  (0.698, 0.227, 0.153) 亮 / (0.941, 0.478, 0.384) 暗
 *  accentFill   亮 #B23A27 / 暗 #C04634
 *  doneGreen    (0.184, 0.490, 0.310) 亮 / (0.373, 0.780, 0.522) 暗
 *  optionSelected / wrong = 系统蓝 / 系统红
 */
data class AppPalette(
    val isDark: Boolean,
    val accent: Color,
    val accentFill: Color,
    val doneGreen: Color,
    val softFill: Color,
    val background: Color,
    val card: Color,
    val elevatedCard: Color,
    val separator: Color,
    val secondaryText: Color,
    val tertiaryText: Color,
    val optionSelected: Color,
    val wrong: Color,
    val glassTint: Color,
)

val LightPalette = AppPalette(
    isDark = false,
    accent = Color(0xFFB23A27),
    accentFill = Color(0xFFB23A27),
    doneGreen = Color(0xFF2F7D4F),
    softFill = Color(0x1F767680),
    background = Color(0xFFF2F2F7),
    card = Color(0xFFFFFFFF),
    elevatedCard = Color(0xFFFFFFFF),
    separator = Color(0x4D3C3C43),
    secondaryText = Color(0x993C3C43),
    tertiaryText = Color(0x4D3C3C43),
    optionSelected = Color(0xFF0A84FF),
    wrong = Color(0xFFFF3B30),
    glassTint = Color(0xCCFFFFFF),
)

val DarkPalette = AppPalette(
    isDark = true,
    accent = Color(0xFFF07A62),
    accentFill = Color(0xFFC04634),
    doneGreen = Color(0xFF5FC785),
    softFill = Color(0x3D767680),
    background = Color(0xFF000000),
    card = Color(0xFF1C1C1E),
    elevatedCard = Color(0xFF2C2C2E),
    separator = Color(0x99545960),
    secondaryText = Color(0x99EBEBF5),
    tertiaryText = Color(0x4DEBEBF5),
    optionSelected = Color(0xFF0A84FF),
    wrong = Color(0xFFFF453A),
    glassTint = Color(0xB31C1C1E),
)

val LocalPalette = staticCompositionLocalOf { LightPalette }

/** 字阶：与 iOS 各视图中的 .font(.system(size:weight:)) 一一对应。 */
object AppType {
    val largeTitle = TextStyle(fontSize = 28.sp, fontWeight = FontWeight.Bold)
    val title = TextStyle(fontSize = 20.sp, fontWeight = FontWeight.SemiBold)
    val titleBold = TextStyle(fontSize = 20.sp, fontWeight = FontWeight.Bold)
    val headline = TextStyle(fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
    val body = TextStyle(fontSize = 17.sp)
    val bodyBold = TextStyle(fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
    val callout = TextStyle(fontSize = 16.sp)
    val calloutBold = TextStyle(fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
    val subheadline = TextStyle(fontSize = 15.sp)
    val subheadlineMedium = TextStyle(fontSize = 15.sp, fontWeight = FontWeight.Medium)
    val subheadlineBold = TextStyle(fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
    val footnote = TextStyle(fontSize = 13.sp)
    val footnoteMedium = TextStyle(fontSize = 13.sp, fontWeight = FontWeight.Medium)
    val caption = TextStyle(fontSize = 12.sp)
    val captionBold = TextStyle(fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
    val small = TextStyle(fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
    val centerBody = TextStyle(fontSize = 15.sp, textAlign = TextAlign.Center)
}

@Composable
fun NihonListTheme(content: @Composable () -> Unit) {
    val dark = isSystemInDarkTheme()
    val palette = if (dark) DarkPalette else LightPalette
    val controller = remember { ThemeController(colorSchemeMode = ColorSchemeMode.System, keyColor = Color(0xFFB23A27)) }
    MochiTheme(controller = controller) {
        MaterialTheme(
            colorScheme = if (dark) {
                darkColorScheme(primary = palette.accent, background = palette.background, surface = palette.card, surfaceContainer = palette.elevatedCard, onSurface = Color.White)
            } else {
                lightColorScheme(primary = palette.accent, background = palette.background, surface = palette.card, surfaceContainer = palette.elevatedCard, onSurface = Color(0xFF1C1C1E))
            },
            content = {
                CompositionLocalProvider(LocalPalette provides palette, content = content)
            },
        )
    }
}