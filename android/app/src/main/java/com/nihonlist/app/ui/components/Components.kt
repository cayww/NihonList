package com.nihonlist.app.ui.components

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.nihonlist.app.ui.theme.AppType
import com.nihonlist.app.ui.theme.LocalPalette
import kotlinx.coroutines.delay
import ui.feice.mochi.effect.glass.MochiBackdrop
import ui.feice.mochi.effect.glass.MochiGlassCapsule
import ui.feice.mochi.effect.glass.MochiGlassSurface

// ---------------------------------------------------------------------------
// 液态玻璃常驻控件（AndroidLiquidGlassView 折射玻璃；API 31–32 半透明降级）
// ---------------------------------------------------------------------------

/**
 * 玻璃圆形按钮（顶栏工具按钮等）：38dp 圆形液态玻璃。
 */
@Composable
fun GlassIconButton(
    backdrop: MochiBackdrop?,
    icon: ImageVector,
    contentDescription: String?,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    tint: Color? = null,
    size: Dp = 38.dp,
) {
    val iconTint = tint ?: MaterialTheme.colorScheme.onSurface
    Box(modifier.size(size).shadow(6.dp, CircleShape, clip = false).clip(CircleShape).glassClickable(onClick = onClick), contentAlignment = Alignment.Center) {
        GlassBackdrop(Modifier.matchParentSize(), cornerRadius = size / 2, refractionOffset = 12.dp)
        Icon(icon, contentDescription, tint = iconTint, modifier = Modifier.size(size * 0.5f))
    }
}

/** 玻璃胶囊容器（日切换器、底部导航栏、顶栏胶囊等常驻元素）。 */
@Composable
fun GlassCapsule(
    backdrop: MochiBackdrop?,
    modifier: Modifier = Modifier,
    content: @Composable RowScope.() -> Unit,
) {
    Box(modifier.shadow(10.dp, RoundedCornerShape(50), clip = false)) {
        GlassBackdrop(Modifier.matchParentSize(), cornerRadius = null, refractionOffset = 10.dp)
        Row(Modifier.matchParentSize(), verticalAlignment = Alignment.CenterVertically, content = content)
    }
}

/** 玻璃卡片表面（模态卡片 / 悬浮面板；不用于列表滚动项）。 */
@Composable
fun GlassCard(
    backdrop: MochiBackdrop?,
    modifier: Modifier = Modifier,
    cornerRadius: Dp = 20.dp,
    content: @Composable () -> Unit,
) {
    Box(modifier) {
        GlassBackdrop(Modifier.matchParentSize(), cornerRadius = cornerRadius)
        content()
    }
}

// ---------------------------------------------------------------------------
// 基础组件
// ---------------------------------------------------------------------------

@Composable
fun SectionCard(
    modifier: Modifier = Modifier,
    cornerRadius: Dp = 16.dp,
    containerColor: Color? = null,
    paddingHorizontal: Dp = 16.dp,
    paddingVertical: Dp = 14.dp,
    content: @Composable ColumnScope.() -> Unit,
) {
    val palette = LocalPalette.current
    Column(
        modifier = modifier.fillMaxWidth().clip(RoundedCornerShape(cornerRadius)).background(containerColor ?: palette.card)
            .padding(horizontal = paddingHorizontal, vertical = paddingVertical),
        content = content,
    )
}

@Composable
fun GrowingProgressBar(
    progress: Float,
    modifier: Modifier = Modifier,
    color: Color? = null,
    track: Color? = null,
    height: Dp = 6.dp,
) {
    val palette = LocalPalette.current
    val shape = RoundedCornerShape(height / 2)
    Box(modifier.height(height).clip(shape).background(track ?: palette.softFill)) {
        Box(Modifier.fillMaxHeight().fillMaxWidth(progress.coerceIn(0f, 1f)).clip(shape).background(color ?: palette.accent))
    }
}

/** 打卡完成印章「済」：accent 渐变描边方印。 */
@Composable
fun CompletionStamp(modifier: Modifier = Modifier, size: Dp = 24.dp) {
    val palette = LocalPalette.current
    Box(
        modifier.size(size).border(1.5.dp, palette.accent, RoundedCornerShape(6.dp)),
        contentAlignment = Alignment.Center,
    ) {
        Text("済", color = palette.accent, fontSize = (size.value * 0.5f).sp, fontWeight = FontWeight.Bold)
    }
}

/** 不会程度色条：4dp 宽 × 30dp 高，程度越高颜色越深（0 级极浅）。 */
@Composable
fun HardnessBar(level: Int, modifier: Modifier = Modifier, height: Dp = 30.dp) {
    val palette = LocalPalette.current
    val alpha = if (level <= 0) 0.08f else (0.16f + level * 0.11f).coerceAtMost(0.95f)
    Box(modifier.width(4.dp).height(height).clip(RoundedCornerShape(2.dp)).background(palette.accent.copy(alpha = alpha)))
}

@Composable
fun SettingsIconTile(icon: ImageVector, color: Color, size: Dp = 30.dp) {
    Box(Modifier.size(size).clip(RoundedCornerShape(7.dp)).background(color), contentAlignment = Alignment.Center) {
        Icon(icon, contentDescription = null, tint = Color.White, modifier = Modifier.size(size * 0.62f))
    }
}

/** 设置页图标行（对应 iOS SettingsView 的 IconRow）。 */
@Composable
fun IconRow(
    icon: ImageVector,
    color: Color,
    title: String,
    detail: String? = null,
    onClick: (() -> Unit)? = null,
    showDivider: Boolean = false,
) {
    val palette = LocalPalette.current
    Column {
        Row(
            modifier = Modifier.fillMaxWidth().then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier).padding(vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            SettingsIconTile(icon, color)
            Spacer(Modifier.width(12.dp))
            Text(title, style = AppType.body, modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (!detail.isNullOrEmpty()) {
                Text(detail, style = AppType.subheadline, color = palette.secondaryText, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.widthIn(max = 150.dp))
            }
            Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = null, tint = palette.tertiaryText, modifier = Modifier.padding(start = 4.dp).size(18.dp))
        }
        if (showDivider) DividerLine()
    }
}

@Composable
fun DividerLine(modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth().height(0.5.dp).background(LocalPalette.current.separator.copy(alpha = 0.35f)))
}

/** 表单卡片内分割线（支持起始缩进）。 */
@Composable
fun HorizontalDividerLine(modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth().height(0.5.dp).background(LocalPalette.current.separator.copy(alpha = 0.3f)))
}

@Composable
fun ToggleRow(title: String, checked: Boolean, onCheckedChange: (Boolean) -> Unit, detail: String? = null) {
    val palette = LocalPalette.current
    Row(Modifier.fillMaxWidth().padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(title, style = AppType.body)
            if (!detail.isNullOrEmpty()) Text(detail, style = AppType.footnote, color = palette.secondaryText)
        }
        Switch(
            checked = checked,
            onCheckedChange = onCheckedChange,
            colors = SwitchDefaults.colors(
                checkedThumbColor = Color.White,
                checkedTrackColor = palette.accentFill,
                checkedBorderColor = Color.Transparent,
                uncheckedThumbColor = Color.White,
                uncheckedTrackColor = if (palette.isDark) Color(0xFF39393D) else Color(0xFFE9E9EA),
                uncheckedBorderColor = Color.Transparent,
            ),
        )
    }
}

@Composable
fun SubPageBar(
    title: String,
    onBack: (() -> Unit)?,
    modifier: Modifier = Modifier,
    actions: @Composable RowScope.() -> Unit = {},
) {
    val palette = LocalPalette.current
    val fg = if (palette.isDark) Color.White else Color.Black
    Box(modifier.fillMaxWidth().height(52.dp).padding(horizontal = 12.dp)) {
        if (onBack != null) {
            Box(Modifier.align(Alignment.CenterStart).size(38.dp).clip(CircleShape).clickable(onClick = onBack), contentAlignment = Alignment.Center) {
                GlassBackdrop(Modifier.matchParentSize(), cornerRadius = 19.dp, refractionOffset = 12.dp)
                Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "返回", tint = fg, modifier = Modifier.size(20.dp))
            }
        }
        Text(
            title, style = AppType.headline, color = fg,
            modifier = Modifier.align(Alignment.Center).padding(horizontal = 56.dp),
            maxLines = 1, overflow = TextOverflow.Ellipsis,
        )
        Row(Modifier.align(Alignment.CenterEnd), verticalAlignment = Alignment.CenterVertically, content = actions)
    }
}

data class ChoiceOption(val value: String, val title: String, val detail: String? = null, val selected: Boolean = false)

/** 单选对话框（对应 iOS 的 Menu / confirmationDialog 选择列表）。 */
@Composable
fun ChoiceDialog(
    title: String,
    options: List<ChoiceOption>,
    onDismiss: () -> Unit,
    onSelect: (String) -> Unit,
    footer: String? = null,
) {
    val palette = LocalPalette.current
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = palette.card,
        title = { Text(title, style = AppType.headline) },
        text = {
            Column {
                options.forEach { option ->
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(8.dp)).clickable { onSelect(option.value) }.padding(vertical = 10.dp, horizontal = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(Modifier.weight(1f)) {
                            Text(
                                option.title,
                                style = if (option.selected) AppType.body.copy(fontWeight = FontWeight.SemiBold) else AppType.body,
                                color = if (option.selected) palette.accent else MaterialTheme.colorScheme.onSurface,
                            )
                            if (!option.detail.isNullOrEmpty()) {
                                Text(option.detail, style = AppType.footnote, color = palette.secondaryText)
                            }
                        }
                        if (option.selected) Icon(Icons.Filled.Check, contentDescription = null, tint = palette.accent, modifier = Modifier.size(18.dp))
                    }
                }
                if (!footer.isNullOrEmpty()) {
                    Spacer(Modifier.height(6.dp))
                    Text(footer, style = AppType.footnote, color = palette.secondaryText)
                }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text("取消", color = palette.accent) } },
    )
}

/** 底部 Toast 宿主（对应 iOS AppStore.toast 浮层）。 */
@Composable
fun ToastHost(toast: String?, onDismiss: () -> Unit) {
    val currentOnDismiss by rememberUpdatedState(onDismiss)
    LaunchedEffect(toast) {
        if (toast != null) {
            delay(1800)
            currentOnDismiss()
        }
    }
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.BottomCenter) {
        AnimatedVisibility(visible = toast != null, enter = fadeIn(), exit = fadeOut()) {
            val palette = LocalPalette.current
            Text(
                text = toast.orEmpty(),
                color = Color.White,
                style = AppType.callout,
                modifier = Modifier.padding(bottom = 110.dp, start = 32.dp, end = 32.dp)
                    .clip(RoundedCornerShape(28.dp))
                    .background(if (palette.isDark) Color(0xFF3A3A3C).copy(alpha = 0.96f) else Color(0xFF1C1C1E).copy(alpha = 0.94f))
                    .padding(horizontal = 18.dp, vertical = 10.dp),
            )
        }
    }
}

/** 空状态提示。 */
@Composable
fun EmptyHint(text: String, modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth().padding(vertical = 40.dp, horizontal = 24.dp), contentAlignment = Alignment.Center) {
        Text(text, style = AppType.subheadline, color = LocalPalette.current.secondaryText)
    }
}

/** 通用小标签（如 JLPT N3、词书来源）。 */
@Composable
fun BadgeTag(text: String, color: Color? = null, modifier: Modifier = Modifier) {
    val palette = LocalPalette.current
    val c = color ?: palette.accent
    Text(
        text,
        style = AppType.small,
        color = c,
        modifier = modifier.clip(RoundedCornerShape(4.dp)).background(c.copy(alpha = 0.12f)).padding(horizontal = 5.dp, vertical = 1.5.dp),
    )
}

/** 圆形关闭按钮（模态卡片常用）。 */
@Composable
fun CloseCircleButton(onClick: () -> Unit, modifier: Modifier = Modifier) {
    val palette = LocalPalette.current
    Box(modifier.size(32.dp).clip(CircleShape).background(palette.softFill).clickable(onClick = onClick), contentAlignment = Alignment.Center) {
        Icon(Icons.Filled.Close, contentDescription = "关闭", tint = palette.secondaryText, modifier = Modifier.size(16.dp))
    }
}

/** 列表项分隔线缩进版。 */
@Composable
fun InsetDivider(startPadding: Dp = 16.dp) {
    Row(Modifier.fillMaxWidth().height(0.5.dp)) {
        Spacer(Modifier.width(startPadding))
        Box(Modifier.weight(1f).fillMaxHeight().background(LocalPalette.current.separator.copy(alpha = 0.3f)))
    }
}

/** 页面背景（groupedBackground）。 */
@Composable
fun ScreenBackground(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Box(modifier.fillMaxSize().background(LocalPalette.current.background)) { content() }
}

/** 横向排列的选项胶囊（选题范围等）。 */
@Composable
fun SelectChip(text: String, selected: Boolean, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val palette = LocalPalette.current
    Box(
        modifier.heightIn(min = 32.dp).clip(RoundedCornerShape(16.dp))
            .background(if (selected) palette.accent.copy(alpha = 0.14f) else palette.softFill)
            .clickable(onClick = onClick).padding(horizontal = 12.dp, vertical = 6.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(text, style = if (selected) AppType.subheadlineBold else AppType.subheadline, color = if (selected) palette.accent else MaterialTheme.colorScheme.onSurface)
    }
}

@Composable
fun VSpace(height: Dp) { Spacer(Modifier.height(height)) }

@Composable
fun HSpace(width: Dp) { Spacer(Modifier.width(width)) }

@Composable
fun CenterRow(modifier: Modifier = Modifier, content: @Composable RowScope.() -> Unit) {
    Row(modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically, content = content)
}