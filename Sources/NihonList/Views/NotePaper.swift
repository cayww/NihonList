import UIKit

extension NotePaperDensity {
    /// 横线行距（页面坐标，pt）；标准档参考常见 7mm 笔记本行距并略放宽。
    var ruledSpacing: CGFloat {
        switch self {
        case .narrow: return 28
        case .standard: return 36
        case .wide: return 44
        }
    }

    /// 方格 / 点阵格子跨度（页面坐标，pt）。
    var gridSpacing: CGFloat {
        switch self {
        case .narrow: return 24
        case .standard: return 28
        case .wide: return 34
        }
    }
}

extension NotePaperStyle {
    /// 纸张线距（页面坐标中点）；空白纸张不绘制。
    func spacing(for density: NotePaperDensity) -> CGFloat {
        switch self {
        case .blank: return 0
        case .ruled: return density.ruledSpacing
        case .grid, .dotted: return density.gridSpacing
        }
    }
}

/// 手写纸张绘制：编辑画布、手写预览与 PDF 导出手写区域共用同一套线距、颜色与起点。
enum NotePaperRenderer {
    private static let ruledLine = UIColor(red: 0.55, green: 0.67, blue: 0.82, alpha: 0.45)
    private static let gridLine = UIColor(red: 0.55, green: 0.67, blue: 0.82, alpha: 0.35)
    private static let dotMark = UIColor(red: 0.52, green: 0.64, blue: 0.78, alpha: 0.65)

    /// 按页面原点绘制，供预览图与导出图复用。
    static func drawPage(
        style: NotePaperStyle,
        density: NotePaperDensity,
        in rect: CGRect,
        context: CGContext
    ) {
        draw(style: style, density: density, zoom: 1, offset: .zero, in: rect, context: context)
    }

    /// 绘制一张白底纸张；`offset` 为 UIScrollView 的屏幕坐标偏移，`zoom` 为当前缩放倍数。
    static func draw(
        style: NotePaperStyle,
        density: NotePaperDensity,
        zoom: CGFloat,
        offset: CGPoint,
        in rect: CGRect,
        context: CGContext
    ) {
        context.saveGState()
        defer { context.restoreGState() }
        context.setFillColor(UIColor.white.cgColor)
        context.fill(rect)
        guard style != .blank else { return }

        let safeZoom = max(zoom, 0.01)
        let step = style.spacing(for: density) * safeZoom
        guard step > 2, rect.width > 0, rect.height > 0 else { return }

        context.clip(to: rect)
        context.setShouldAntialias(true)
        let originX = rect.minX
        let originY = rect.minY
        let lineWidth = max(0.75, min(1.25, safeZoom * 0.9))
        context.setLineWidth(lineWidth)

        // 从第 1 条线开始，避免纸张最顶/最左边缘出现贴边线。
        let firstY = max(1, Int(ceil(offset.y / step)))
        let lastY = Int(floor((offset.y + rect.height) / step))
        let firstX = max(1, Int(ceil(offset.x / step)))
        let lastX = Int(floor((offset.x + rect.width) / step))

        switch style {
        case .blank:
            break
        case .ruled:
            guard firstY <= lastY else { return }
            context.setStrokeColor(ruledLine.cgColor)
            for index in firstY...lastY {
                let y = originY + CGFloat(index) * step - offset.y
                context.move(to: CGPoint(x: originX, y: y))
                context.addLine(to: CGPoint(x: originX + rect.width, y: y))
            }
            context.strokePath()
        case .grid:
            guard firstY <= lastY || firstX <= lastX else { return }
            context.setStrokeColor(gridLine.cgColor)
            if firstY <= lastY {
                for index in firstY...lastY {
                    let y = originY + CGFloat(index) * step - offset.y
                    context.move(to: CGPoint(x: originX, y: y))
                    context.addLine(to: CGPoint(x: originX + rect.width, y: y))
                }
            }
            if firstX <= lastX {
                for index in firstX...lastX {
                    let x = originX + CGFloat(index) * step - offset.x
                    context.move(to: CGPoint(x: x, y: originY))
                    context.addLine(to: CGPoint(x: x, y: originY + rect.height))
                }
            }
            context.strokePath()
        case .dotted:
            guard firstX <= lastX, firstY <= lastY else { return }
            context.setFillColor(dotMark.cgColor)
            let radius = max(1.05, min(1.8, safeZoom * 1.4))
            for yIndex in firstY...lastY {
                let y = originY + CGFloat(yIndex) * step - offset.y
                for xIndex in firstX...lastX {
                    let x = originX + CGFloat(xIndex) * step - offset.x
                    context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
                }
            }
        }
    }
}

/// 位于 PencilKit 画布后方的纸张背景；随画布滚动与缩放同步重绘。
final class NotePaperBackgroundView: UIView {
    private(set) var paperStyle: NotePaperStyle = .blank
    private(set) var paperDensity: NotePaperDensity = .standard
    private var zoom: CGFloat = 1
    private var offset: CGPoint = .zero
    private var lastBoundsSize: CGSize = .zero
    private var dotTile: (step: CGFloat, scale: CGFloat, image: CGImage)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .white
        isOpaque = true
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("No storyboard") }

    func setStyle(_ style: NotePaperStyle) {
        guard paperStyle != style else { return }
        paperStyle = style
        dotTile = nil
        setNeedsDisplay()
    }

    func setDensity(_ density: NotePaperDensity) {
        guard paperDensity != density else { return }
        paperDensity = density
        dotTile = nil
        setNeedsDisplay()
    }

    func sync(zoom: CGFloat, offset: CGPoint) {
        let zoomChanged = abs(zoom - self.zoom) > 0.0005
        let offsetChanged = abs(offset.x - self.offset.x) > 0.2 || abs(offset.y - self.offset.y) > 0.2
        let boundsChanged = bounds.size != lastBoundsSize
        guard zoomChanged || offsetChanged || boundsChanged else { return }
        self.zoom = max(zoom, 0.01)
        self.offset = offset
        lastBoundsSize = bounds.size
        setNeedsDisplay()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != lastBoundsSize {
            lastBoundsSize = bounds.size
            setNeedsDisplay()
        }
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        guard paperStyle == .dotted else {
            NotePaperRenderer.draw(
                style: paperStyle,
                density: paperDensity,
                zoom: zoom,
                offset: offset,
                in: bounds,
                context: context
            )
            return
        }
        drawDottedPaper(in: context)
    }

    /// 点阵用一张周期小图平铺，避免滚动时每帧重画上千个圆点。
    private func drawDottedPaper(in context: CGContext) {
        context.setFillColor(UIColor.white.cgColor)
        context.fill(bounds)
        let step = paperStyle.spacing(for: paperDensity) * zoom
        guard step > 2, bounds.width > 0, bounds.height > 0 else { return }
        let scale = max(contentScaleFactor, 1)
        if dotTile == nil || abs((dotTile?.step ?? 0) - step) > 0.01 || dotTile?.scale != scale {
            let format = UIGraphicsImageRendererFormat()
            format.scale = scale
            format.opaque = false
            let radius = max(1.05, min(1.8, zoom * 1.4))
            let image = UIGraphicsImageRenderer(size: CGSize(width: step, height: step), format: format).image { output in
                let cg = output.cgContext
                cg.setFillColor(UIColor(red: 0.52, green: 0.64, blue: 0.78, alpha: 0.65).cgColor)
                cg.fillEllipse(in: CGRect(x: step / 2 - radius, y: step / 2 - radius, width: radius * 2, height: radius * 2))
            }
            guard let cgImage = image.cgImage else { return }
            dotTile = (step, scale, cgImage)
        }
        guard let tile = dotTile?.image else { return }
        context.saveGState()
        context.clip(to: bounds)
        context.setShouldAntialias(true)
        let originX = normalizedRemainder(-offset.x, step) - step / 2
        let originY = normalizedRemainder(-offset.y, step) - step / 2
        context.draw(tile, in: CGRect(x: originX, y: originY, width: step, height: step), byTiling: true)
        context.restoreGState()
    }

    private func normalizedRemainder(_ value: CGFloat, _ divisor: CGFloat) -> CGFloat {
        let remainder = value.truncatingRemainder(dividingBy: divisor)
        return remainder < 0 ? remainder + divisor : remainder
    }
}
