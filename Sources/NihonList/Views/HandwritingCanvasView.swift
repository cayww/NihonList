import SwiftUI
import PencilKit
import UIKit
import Combine

/// 手写墨迹持有对象：画布回调直接写入 `data`，编辑器保存与切换模式时读取最新值。
/// `isEmpty` 只在「有/无墨迹」切换时发布，避免笔画过程中频繁触发界面刷新。
final class NoteInkStore: ObservableObject {
    private(set) var data: Data
    /// 最近一次保存到 AppStore 的墨迹基线：用于判断画布是否仍有尚未保存的修改。
    private var baselineData: Data
    private(set) var inkHash: String?
    /// 与笔记一起持久化的逻辑页高；nil 时由画布按固定逻辑页宽推断。
    private(set) var logicalPageHeight: Double?
    @Published private(set) var isEmpty: Bool
    @Published private(set) var hasLocalInkChanges = false
    @Published private(set) var currentPage: Int = 1
    @Published private(set) var totalPages: Int = 1
    /// 不经过 @Published 的轻量变更信号，供编辑页防抖自动保存使用，避免每次落笔都重绘整个编辑页。
    let didChange = PassthroughSubject<Void, Never>()
    /// 当前挂载的画布；用于保存前同步最新墨迹与清空手写。
    weak var canvas: PKCanvasView?
    /// 远端替换后画布实际持有的规范编码：画布代理回调到此编码时应视为远端回显，而不是本地编辑。
    private(set) var remoteCanvasBaseline: Data?

    init(data: Data = Data(), pageCount: Int = 1, pageHeight: Double? = nil) {
        let normalized = Self.normalizedInkData(data)
        self.data = normalized
        self.baselineData = normalized
        self.inkHash = normalized.isEmpty ? nil : HandwritingOCRService.inkHash(for: normalized)
        self.logicalPageHeight = pageHeight.flatMap { $0.isFinite && $0 > 1 ? $0 : nil }
        self.isEmpty = normalized.isEmpty
        self.totalPages = max(pageCount, 1)
    }

    /// 保存与导出使用的墨迹数据。画布拆除时 `data` 会同步更新，而 `isEmpty` 可能延后一拍发布，
    /// 因此持久化路径不能依赖 `isEmpty`。
    var persistedInkData: Data? {
        data.isEmpty ? nil : data
    }

    /// 保存时一并持久化的页数；没有墨迹时返回 nil。
    var persistedPageCount: Int? {
        persistedInkData == nil ? nil : max(totalPages, 1)
    }

    /// 保存时一并持久化的逻辑页高；优先读取画布当前页高，保证空白新建笔记也能记录来源设备的页高。
    var persistedPageHeight: Double? {
        guard persistedInkData != nil else { return nil }
        if let pagingCanvas = canvas as? PagingCanvasView {
            let current = pagingCanvas.currentPageUnitHeight
            if current.isFinite, current > 1 { return Double(current) }
        }
        return logicalPageHeight
    }

    /// 比较两份墨迹数据是否表示同一组笔画。不同系统版本的 PencilKit 对同一绘图重新编码时
    /// 可能只差若干元数据字节，直接按 Data 比较会把「打开查看远端墨迹」误判成本地编辑并回写，
    /// 导致两台设备的墨迹版本互相覆盖。
    static func sameDrawing(_ lhs: Data, _ rhs: Data) -> Bool {
        if lhs == rhs { return true }
        let left = lhs.isEmpty ? PKDrawing() : (try? PKDrawing(data: lhs))
        let right = rhs.isEmpty ? PKDrawing() : (try? PKDrawing(data: rhs))
        guard let left, let right else { return false }
        if left.strokes.isEmpty && right.strokes.isEmpty { return true }
        return left == right
    }

    /// 浅色纸张上不可见的墨水（纯白 / 全透明）。跨 iOS 版本解析 PencilKit 数据时，
    /// 旧系统可能把新系统写下的黑色笔迹解成白色；系统深色模式也可能把工具面板笔色自动调成白色，
    /// 而本应用纸张固定为浅色，都会导致手写内容一片空白。
    static func isInvisibleInk(_ color: UIColor) -> Bool {
        let rgb = color.cgColor.converted(to: CGColorSpaceCreateDeviceRGB(), intent: .defaultIntent, options: nil)
        guard let comps = rgb?.components, comps.count >= 3 else { return false }
        let r = comps[0], g = comps[1], b = comps[2]
        let a = comps.count >= 4 ? comps[3] : 1
        return a < 0.05 || (r > 0.92 && g > 0.92 && b > 0.92)
    }

    /// 把数据解码成可显示的绘图；仅对跨系统解成白色的不可见墨迹重建为黑色，
    /// 其余笔画、颜色、宽度与路径完全保留，避免把正常的彩色笔迹改色。
    static func visibleDrawing(from data: Data) -> PKDrawing? {
        guard !data.isEmpty, let drawing = try? PKDrawing(data: data) else { return nil }
        guard drawing.strokes.contains(where: { isInvisibleInk($0.ink.color) }) else {
            return drawing
        }
        let repaired = drawing.strokes.map { stroke -> PKStroke in
            guard isInvisibleInk(stroke.ink.color) else { return stroke }
            let ink = PKInk(stroke.ink.inkType, color: .black)
            return PKStroke(ink: ink, path: stroke.path, transform: stroke.transform, mask: stroke.mask)
        }
        return PKDrawing(strokes: repaired)
    }

    /// PencilKit 的空画布编码后仍带有容器字节，不能只靠 `Data.isEmpty` 判断。
    /// 解码后没有任何笔画时统一归一化为空 Data，避免空手写被当成有效内容保存；
    /// 若解码出在浅色纸上不可见的白色墨迹，则重建为黑色并规范化编码，供显示与同步使用。
    static func normalizedInkData(_ data: Data) -> Data {
        guard !data.isEmpty else { return Data() }
        do {
            let drawing = try PKDrawing(data: data)
            guard !drawing.strokes.isEmpty else { return Data() }
            if drawing.strokes.contains(where: { isInvisibleInk($0.ink.color) }),
               let visible = visibleDrawing(from: data) {
                return visible.dataRepresentation()
            }
            return data
        } catch {
            return Data()
        }
    }

    func update(_ newData: Data, deferPublish: Bool = false) {
        let dataChanged = newData != data && !Self.sameDrawing(data, newData)
        if dataChanged {
            data = newData
            remoteCanvasBaseline = nil
            inkHash = newData.isEmpty ? nil : HandwritingOCRService.inkHash(for: newData)
            didChange.send()
        }
        let changedFromBaseline = !Self.sameDrawing(baselineData, newData)
        // 只在“是否相对基线有修改”发生变化时发布一次，避免书写过程中频繁刷新编辑器。
        if hasLocalInkChanges != changedFromBaseline {
            if deferPublish {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.hasLocalInkChanges != changedFromBaseline else { return }
                    self.hasLocalInkChanges = changedFromBaseline
                }
            } else {
                hasLocalInkChanges = changedFromBaseline
            }
        }
        let empty = newData.isEmpty
        guard empty != isEmpty else { return }
        if deferPublish {
            // 拆除画布发生在 SwiftUI 视图更新过程中，把发布变更延后一拍避免与视图更新冲突。
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isEmpty != empty else { return }
                self.isEmpty = empty
            }
        } else {
            isEmpty = empty
        }
    }

    /// 保存前从画布读取一次最新墨迹，避免刚抬笔就点返回时丢最后一笔。
    @discardableResult
    func syncFromCanvas() -> Bool {
        guard let canvas else { return false }
        let latest = canvas.drawing.strokes.isEmpty ? Data() : canvas.drawing.dataRepresentation()
        // 画布只是持有远端替换后的规范编码时，不算本地修改。
        if let baseline = remoteCanvasBaseline, latest == baseline { return false }
        guard latest != data else { return false }
        guard !Self.sameDrawing(data, latest) else { return false }
        update(latest)
        return true
    }

    /// 本地内容已经写入 AppStore 后更新基线，后续只在真正再次编辑时判为有未保存修改。
    func markSaved() {
        if let pagingCanvas = canvas as? PagingCanvasView,
           !data.isEmpty,
           pagingCanvas.currentPageUnitHeight.isFinite,
           pagingCanvas.currentPageUnitHeight > 1 {
            logicalPageHeight = Double(pagingCanvas.currentPageUnitHeight)
        }
        baselineData = data
        if hasLocalInkChanges {
            hasLocalInkChanges = false
        }
    }

    /// 编辑页收到没有本地修改时的远端更新：整体替换墨迹与页数，并同步正在显示画布。
    func replaceFromRemote(data newData: Data, pageCount: Int, pageHeight: Double?) {
        let normalized = Self.normalizedInkData(newData)
        let changed = normalized != data
        if changed {
            objectWillChange.send()
            data = normalized
            inkHash = normalized.isEmpty ? nil : HandwritingOCRService.inkHash(for: normalized)
        }
        baselineData = normalized
        logicalPageHeight = pageHeight.flatMap { $0.isFinite && $0 > 1 ? $0 : nil }
        let safePages = normalized.isEmpty ? 1 : max(pageCount, 1)
        if totalPages != safePages { totalPages = safePages }
        if currentPage != 1 { currentPage = 1 }
        if hasLocalInkChanges { hasLocalInkChanges = false }
        let empty = normalized.isEmpty
        if isEmpty != empty { isEmpty = empty }

        let drawing: PKDrawing
        if normalized.isEmpty {
            drawing = PKDrawing()
        } else {
            drawing = NoteInkStore.visibleDrawing(from: normalized) ?? PKDrawing()
        }
        if let pagingCanvas = canvas as? PagingCanvasView {
            pagingCanvas.replaceDrawing(drawing, pageCount: safePages, pageHeight: logicalPageHeight)
        } else if let canvas {
            canvas.drawing = drawing
        }
        // PencilKit 重新编码同一绘图时字节不一定与传入数据完全一致；记录画布实际编码，
        // 供 Coordinator 识别「远端替换触发的代理回调」，避免被误判成本地编辑而锁死后续远端刷新。
        if let canvas {
            remoteCanvasBaseline = canvas.drawing.strokes.isEmpty ? Data() : canvas.drawing.dataRepresentation()
        } else {
            remoteCanvasBaseline = normalized
        }
    }

    /// 清空全部手写笔迹（同步清空正在显示的手写画布）。
    func clear() {
        canvas?.drawing = PKDrawing()
        (canvas as? PagingCanvasView)?.resetScrollableHeight()
        logicalPageHeight = nil
        updatePageInfo(current: 1, total: 1)
        update(Data())
    }

    /// 在当前手写画布下方追加一页，并滚动到新区域。
    func addPage() {
        guard let pagingCanvas = canvas as? PagingCanvasView else { return }
        pagingCanvas.appendPage()
        updatePageInfo(current: pagingCanvas.currentPageNumber, total: pagingCanvas.pageCount)
        // 空白新增页没有墨迹数据变化，单独通知编辑页置脏并触发自动保存。
        didChange.send()
    }

    func goToPage(_ page: Int) {
        (canvas as? PagingCanvasView)?.scrollToPage(page)
    }

    func resetZoom() {
        (canvas as? PagingCanvasView)?.resetZoom()
    }

    func updatePageInfo(current: Int, total: Int) {
        let safeTotal = max(total, 1)
        let safeCurrent = min(max(current, 1), safeTotal)
        if totalPages != safeTotal { totalPages = safeTotal }
        if currentPage != safeCurrent { currentPage = safeCurrent }
    }
}

/// 把 PencilKit 墨迹按可见高度分块渲染成页面图片，供 PDF 导出逐页绘制，避免整篇手写一次性位图化。
enum HandwritingImageRenderer {
    struct Layout {
        let drawing: PKDrawing
        let pageOrigin: CGPoint
        let pageWidth: CGFloat
        let pageHeight: CGFloat
        /// 画布坐标换算到导出显示宽度的比例；不超过 1，用于把画布坐标等比缩放到导出页宽。
        let displayScale: CGFloat
        let totalDisplayHeight: CGFloat

        /// 把 OCR 保存的整篇文档归一化行坐标映射回 PencilKit 画布坐标。
        func drawingRect(for line: NoteHandwritingLine) -> CGRect {
            let x = pageOrigin.x + CGFloat(line.x) * pageWidth
            let y = pageOrigin.y + CGFloat(line.y) * pageHeight
            let width = max(CGFloat(line.width) * pageWidth, 4)
            let height = max(CGFloat(line.height) * pageHeight, 4)
            return CGRect(x: x, y: y, width: width, height: height)
        }
    }

    static func layout(data: Data, width: CGFloat) -> Layout? {
        guard !data.isEmpty,
              let drawing = try? PKDrawing(data: data),
              !drawing.strokes.isEmpty else {
            return nil
        }
        let bounds = drawing.bounds
        guard bounds.minX.isFinite, bounds.minY.isFinite,
              bounds.maxX.isFinite, bounds.maxY.isFinite else {
            return nil
        }
        let edgePadding: CGFloat = 12
        // 笔迹坐标以画布左上角为原点；原点仍保留 0，让只写一个小字时周围留白不被裁掉。
        let pageOriginX = min(0, bounds.minX - edgePadding)
        let pageOriginY = min(0, bounds.minY - edgePadding)
        let measuredWidth = width > 1
            ? width
            : max(bounds.maxX + edgePadding * 2, 320)
        let pageWidth = max(measuredWidth, bounds.maxX + edgePadding) - pageOriginX
        let pageHeight = max(pageWidth * (4.0 / 3.0), bounds.maxY + edgePadding - pageOriginY)
        guard pageWidth > 0, pageHeight > 0 else { return nil }
        let displayScale = max(measuredWidth, 1) / pageWidth
        return Layout(
            drawing: drawing,
            pageOrigin: CGPoint(x: pageOriginX, y: pageOriginY),
            pageWidth: pageWidth,
            pageHeight: pageHeight,
            displayScale: displayScale,
            totalDisplayHeight: pageHeight * displayScale
        )
    }

    /// 渲染导出坐标系中 `[yStart, yStart + height)` 这一段的纸张与墨迹。
    static func renderChunk(
        layout: Layout,
        yStart: CGFloat,
        height: CGFloat,
        displayWidth: CGFloat,
        paperStyle: NotePaperStyle,
        paperDensity: NotePaperDensity,
        scale: CGFloat = 2
    ) -> UIImage? {
        let safeStart = max(0, yStart)
        let remaining = layout.totalDisplayHeight - safeStart
        let chunkHeight = min(max(height, 0), remaining)
        guard chunkHeight > 0.5, displayWidth > 0 else { return nil }

        let displayScale = max(layout.displayScale, 0.01)
        let drawingRect = CGRect(
            x: layout.pageOrigin.x,
            y: layout.pageOrigin.y + safeStart / displayScale,
            width: layout.pageWidth,
            height: chunkHeight / displayScale
        )
        let renderScale = max(scale, 1)
        let inkImage = layout.drawing.image(from: drawingRect, scale: max(renderScale * displayScale, 1))

        let outputSize = CGSize(width: displayWidth, height: chunkHeight)
        let format = UIGraphicsImageRendererFormat()
        format.scale = renderScale
        format.opaque = true
        return UIGraphicsImageRenderer(size: outputSize, format: format).image { output in
            let context = output.cgContext
            NotePaperRenderer.draw(
                style: paperStyle,
                density: paperDensity,
                zoom: displayScale,
                offset: CGPoint(x: 0, y: safeStart),
                in: CGRect(origin: .zero, size: outputSize),
                context: context
            )
            inkImage.draw(in: CGRect(origin: .zero, size: outputSize))
        }
    }
}

/// 可纵向扩展、支持双指缩放的 PencilKit 画布：按屏幕可见高度分页，追加页面后继续向下滚动书写。
final class PagingCanvasView: PKCanvasView {
    private var minimumContentHeight: CGFloat = 0
    private var minimumPageCount: Int = 1
    private var isEnforcingContentSize = false
    private var lastReportedPageInfo: (current: Int, total: Int)?
    /// 已在其它宽度设备上写下的墨迹，需要按内容宽度缩小显示，否则手机横向只能看到左边一小截。
    private var referenceContentWidth: CGFloat = 0
    private var fitZoomScale: CGFloat = 1
    private var appliedFitBoundsWidth: CGFloat = 0
    /// 与笔记一起持久化的逻辑页高；跨设备使用同一个绘图坐标页高，避免分页随屏幕比例漂移。
    private var fixedPageHeight: CGFloat = 0
    var onPageInfoChange: ((Int, Int) -> Void)?
    weak var paperBackground: NotePaperBackgroundView?
    weak var highlightView: HandwritingHighlightView?
    private var highlightRect: CGRect?

    /// 恢复已保存的手写页数；空白页没有笔迹坐标，必须单独持久化页数才能保留。
    func ensureMinimumPageCount(_ count: Int) {
        let safeCount = max(count, 1)
        guard safeCount > minimumPageCount else { return }
        minimumPageCount = safeCount
        enforceContentSize()
        notifyPageInfoIfNeeded()
    }

    /// 传入当前墨迹在绘图坐标中的内容宽度；在布局完成后自动缩小到当前屏幕宽度。
    func setReferenceContentWidth(_ width: CGFloat) {
        guard width.isFinite, width > 1 else { return }
        referenceContentWidth = max(referenceContentWidth, width)
        applyInitialFitIfNeeded()
    }

    /// 恢复笔记持久化的逻辑页高；nil 时按固定逻辑页宽推断。
    func setLogicalPageHeight(_ height: Double?) {
        let value = CGFloat(height ?? 0)
        fixedPageHeight = value.isFinite && value > 1 ? value : 0
        enforceContentSize(force: true)
        notifyPageInfoIfNeeded()
    }

    /// 必须由外层容器在布局完成后调用；在 PKCanvasView 自己的 layoutSubviews 内缩放会让右半页不渲染。
    func applyInitialFitIfNeeded(force: Bool = false) {
        guard bounds.width > 1, bounds.height > 1, referenceContentWidth > 1 else { return }
        guard force || abs(appliedFitBoundsWidth - bounds.width) > 0.5 else { return }
        appliedFitBoundsWidth = bounds.width
        let scale = min(1, max(bounds.width / referenceContentWidth, 0.05))
        fitZoomScale = scale
        // 缩到适配宽度即停：再缩小会让画布小于视口，露出的纸张区域无法落笔。
        minimumZoomScale = scale
        maximumZoomScale = max(3, scale)
        if abs(zoomScale - scale) > 0.01 || force {
            setZoomScale(scale, animated: false)
        }
        enforceContentSize(force: true)
        notifyPageInfoIfNeeded()
        syncPaperBackground()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        enforceContentSize()
        notifyPageInfoIfNeeded()
        syncPaperBackground()
    }

    /// 当前画布一页在绘图坐标中的高度。
    /// 优先使用笔记持久化的页高；旧笔记没有页高时按固定最小逻辑页宽（768pt）的 4:3 比例推断，
    /// 不再依赖当前设备的屏幕高宽比，保证跨设备页码与跳页一致。
    private var pageUnitHeight: CGFloat {
        if fixedPageHeight > 1 { return fixedPageHeight }
        let contentWidth = referenceContentWidth > 1 ? referenceContentWidth : bounds.width
        let logicalWidth = max(contentWidth, 768)
        return max(logicalWidth * (4.0 / 3.0), 1)
    }

    var currentPageUnitHeight: CGFloat {
        pageUnitHeight
    }

    /// 用远端同步来的墨迹整体替换当前画布，并重新计算适配缩放与分页。
    func replaceDrawing(_ drawing: PKDrawing, pageCount: Int, pageHeight: Double?) {
        referenceContentWidth = 0
        fitZoomScale = 1
        appliedFitBoundsWidth = 0
        minimumContentHeight = 0
        minimumPageCount = max(pageCount, 1)
        let value = CGFloat(pageHeight ?? 0)
        fixedPageHeight = value.isFinite && value > 1 ? value : 0
        minimumZoomScale = 1
        maximumZoomScale = 3
        self.drawing = drawing
        if abs(zoomScale - 1) > 0.01 {
            setZoomScale(1, animated: false)
        }
        let drawingBounds = drawing.bounds
        if !drawing.strokes.isEmpty,
           drawingBounds.minX.isFinite, drawingBounds.minY.isFinite,
           drawingBounds.maxX.isFinite, drawingBounds.maxY.isFinite {
            let bottom = drawingBounds.maxY + 24
            if bottom > 0 { minimumContentHeight = bottom }
            let right = drawingBounds.maxX
            if right > 0 { referenceContentWidth = right + 24 }
        }
        applyInitialFitIfNeeded(force: true)
        enforceContentSize(force: true)
        setContentOffset(.zero, animated: false)
        reportPageInfo()
        syncPaperBackground()
    }

    /// 把当前滚动偏移与缩放传给背景纸张和高亮层，让它们与墨迹一起移动。
    func syncPaperBackground() {
        paperBackground?.sync(zoom: zoomScale, offset: contentOffset)
        syncHighlightOverlay()
    }

    /// 设置手写搜索命中的画布坐标区域；传 nil 隐藏高亮。
    func setHighlightRect(_ rect: CGRect?) {
        let changed = highlightRect != rect
        highlightRect = rect
        syncHighlightOverlay()
        if changed, rect != nil {
            highlightView?.pulseHighlight()
        }
    }

    private func syncHighlightOverlay() {
        guard let highlightView else { return }
        guard let rect = highlightRect else {
            highlightView.isHidden = true
            return
        }
        let scale = max(zoomScale, 0.01)
        let visibleRect = CGRect(
            x: rect.minX * scale - contentOffset.x,
            y: rect.minY * scale - contentOffset.y,
            width: rect.width * scale,
            height: rect.height * scale
        )
        guard visibleRect.maxX >= -24,
              visibleRect.minX <= bounds.width + 24,
              visibleRect.maxY >= -24,
              visibleRect.minY <= bounds.height + 24 else {
            highlightView.isHidden = true
            return
        }
        highlightView.isHidden = false
        highlightView.frame = visibleRect
    }

    /// 滚动到某个画布坐标区域，并保证目标不会贴近屏幕底边。
    func scrollToDrawingRect(_ rect: CGRect, animated: Bool = true) {
        guard bounds.height > 1, bounds.width > 1, rect.width > 0, rect.height > 0 else { return }
        // 保持按宽度适配的基准缩放，避免从搜索跳转时又放大回 1 倍把右侧内容裁掉。
        if abs(zoomScale - fitZoomScale) > 0.01 {
            setZoomScale(fitZoomScale, animated: false)
        }
        let safeBottom = rect.maxY + 32
        if safeBottom.isFinite, safeBottom > 0 {
            ensureContentIncludes(bottom: safeBottom)
        }
        let targetPage = max(1, Int(ceil(max(rect.maxY, 1) / pageUnitHeight)))
        ensureMinimumPageCount(targetPage)
        let scale = max(zoomScale, 0.01)
        let desiredOffsetY = rect.midY * scale - bounds.height * 0.38
        let scaledMinimum = max(minimumContentHeight, CGFloat(minimumPageCount) * pageUnitHeight) * scale
        let maxOffsetY = max(0, max(contentSize.height, scaledMinimum) - bounds.height)
        let targetOffsetY = min(max(desiredOffsetY, 0), maxOffsetY)
        setContentOffset(CGPoint(x: contentOffset.x, y: targetOffsetY), animated: animated)
        syncPaperBackground()
        reportPageInfo()
        DispatchQueue.main.asyncAfter(deadline: .now() + (animated ? 0.35 : 0)) { [weak self] in
            self?.reportPageInfo()
            self?.syncPaperBackground()
        }
    }

    /// 重新载入已有墨迹时，保证画布高度包含墨迹最低点，避免滚动区域装不下旧笔迹。
    func ensureContentIncludes(bottom: CGFloat) {
        guard bottom.isFinite, bottom > 0 else { return }
        minimumContentHeight = max(minimumContentHeight, bottom)
        enforceContentSize()
        notifyPageInfoIfNeeded()
    }

    var pageCount: Int {
        guard bounds.height > 0 else { return max(minimumPageCount, 1) }
        let unit = pageUnitHeight
        let totalHeight = max(
            max(minimumContentHeight, unit),
            CGFloat(minimumPageCount) * unit
        )
        return max(1, Int(ceil(totalHeight / unit)))
    }

    var currentPageNumber: Int {
        guard bounds.height > 0 else { return 1 }
        let unit = pageUnitHeight
        let scale = max(zoomScale, 0.01)
        let centerContentY = (contentOffset.y + bounds.height / 2) / scale
        let raw = Int(floor(centerContentY / unit)) + 1
        return min(max(raw, 1), pageCount)
    }

    /// 向下追加一页，并滚动到新页面。追加前回到适配缩放，避免在放大状态下改写 contentSize 或把右侧裁掉。
    func appendPage(animated: Bool = true) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        if abs(zoomScale - fitZoomScale) > 0.01 {
            setZoomScale(fitZoomScale, animated: false)
        }
        let targetPage = pageCount + 1
        minimumPageCount = max(minimumPageCount, targetPage)
        enforceContentSize(force: true)
        layoutIfNeeded()
        scrollToPage(targetPage, animated: animated)
    }

    func scrollToPage(_ page: Int, animated: Bool = true) {
        guard bounds.height > 0 else { return }
        let targetPage = min(max(page, 1), pageCount)
        let scale = max(zoomScale, 0.01)
        let targetContentY = CGFloat(targetPage - 1) * pageUnitHeight
        let scaledMinimum = max(minimumContentHeight, CGFloat(minimumPageCount) * pageUnitHeight) * scale
        let maxOffsetY = max(0, max(contentSize.height, scaledMinimum) - bounds.height)
        let targetOffsetY = min(max(targetContentY * scale, 0), maxOffsetY)
        setContentOffset(CGPoint(x: contentOffset.x, y: targetOffsetY), animated: animated)
        syncPaperBackground()
        DispatchQueue.main.asyncAfter(deadline: .now() + (animated ? 0.35 : 0)) { [weak self] in
            self?.reportPageInfo()
            self?.syncPaperBackground()
        }
    }

    func resetZoom(animated: Bool = true) {
        setZoomScale(fitZoomScale, animated: animated)
        reportPageInfo()
        syncPaperBackground()
        DispatchQueue.main.asyncAfter(deadline: .now() + (animated ? 0.35 : 0)) { [weak self] in
            self?.reportPageInfo()
            self?.syncPaperBackground()
        }
    }

    func resetScrollableHeight() {
        referenceContentWidth = 0
        fitZoomScale = 1
        appliedFitBoundsWidth = 0
        fixedPageHeight = 0
        minimumZoomScale = 1
        maximumZoomScale = 3
        if abs(zoomScale - 1) > 0.01 {
            setZoomScale(1, animated: false)
        }
        minimumContentHeight = 0
        minimumPageCount = 1
        enforceContentSize(force: true)
        setContentOffset(.zero, animated: false)
        reportPageInfo()
        syncPaperBackground()
    }

    func reportPageInfo() {
        lastReportedPageInfo = nil
        notifyPageInfoIfNeeded()
    }

    /// 滚动、缩放过程中刷新当前页码；layoutSubviews 之外的轻量入口。
    func refreshPageInfo() {
        notifyPageInfoIfNeeded()
    }

    private func enforceContentSize(force: Bool = false) {
        guard !isEnforcingContentSize, bounds.width > 0, bounds.height > 0 else { return }
        let baseZoom = max(fitZoomScale, 0.01)
        let currentZoom = max(zoomScale, 0.01)
        // 用户手动放大 / 缩小时交给 UIScrollView 自行按比例维护内容尺寸。
        if !force, abs(currentZoom - baseZoom) > 0.01 { return }
        isEnforcingContentSize = true
        defer { isEnforcingContentSize = false }
        let baseWidth = max(referenceContentWidth > 1 ? referenceContentWidth : bounds.width, bounds.width / baseZoom)
        let pageUnit = pageUnitHeight
        let baseHeight = max(
            max(pageUnit, minimumContentHeight),
            CGFloat(minimumPageCount) * pageUnit
        )
        let target = CGSize(
            width: baseWidth * currentZoom,
            height: baseHeight * currentZoom
        )
        if abs(contentSize.width - target.width) > 0.5 || abs(contentSize.height - target.height) > 0.5 {
            contentSize = target
        }
    }

    private func notifyPageInfoIfNeeded() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let info = (current: currentPageNumber, total: pageCount)
        if let last = lastReportedPageInfo, last.current == info.current, last.total == info.total {
            return
        }
        lastReportedPageInfo = info
        let callback = onPageInfoChange
        DispatchQueue.main.async {
            callback?(info.current, info.total)
        }
    }
}

/// 手写搜索命中高亮：位于画布上方、不接收触摸，位置随滚动与缩放同步。
final class HandwritingHighlightView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isHidden = true
        backgroundColor = UIColor.systemOrange.withAlphaComponent(0.22)
        layer.borderColor = UIColor.systemOrange.withAlphaComponent(0.95).cgColor
        layer.borderWidth = 1.5
        layer.cornerRadius = 6
        layer.shadowColor = UIColor.systemOrange.cgColor
        layer.shadowOpacity = 0.28
        layer.shadowRadius = 6
        layer.shadowOffset = .zero
    }

    required init?(coder: NSCoder) { fatalError("No storyboard") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = min(6, max(bounds.height, bounds.width) * 0.25)
    }

    func pulseHighlight() {
        guard !isHidden else { return }
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = 0.35
        animation.toValue = 1.0
        animation.duration = 0.32
        layer.add(animation, forKey: "highlightPulse")
    }
}

/// 容器：纸张背景固定铺在可见视口，PencilKit 画布透明叠在上方，滚动/缩放时同步重绘纸张。
final class NoteHandwritingContainerView: UIView {
    let paperView = NotePaperBackgroundView()
    let canvas = PagingCanvasView()
    let highlightView = HandwritingHighlightView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        // 纸张固定为浅色，画布强制浅色外观：系统深色模式会让 PencilKit 把墨迹与笔色
        // 解析成白色，画在白纸上完全不可见，也会把重新编码的数据污染成白色。
        overrideUserInterfaceStyle = .light
        backgroundColor = .clear
        addSubview(paperView)
        addSubview(canvas)
        addSubview(highlightView)
        canvas.paperBackground = paperView
        canvas.highlightView = highlightView
    }

    required init?(coder: NSCoder) { fatalError("No storyboard") }

    var paperStyle: NotePaperStyle {
        get { paperView.paperStyle }
        set {
            paperView.setStyle(newValue)
            canvas.syncPaperBackground()
        }
    }

    var paperDensity: NotePaperDensity {
        get { paperView.paperDensity }
        set {
            paperView.setDensity(newValue)
            canvas.syncPaperBackground()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let target = CGRect(origin: .zero, size: bounds.size)
        if paperView.frame != target { paperView.frame = target }
        if canvas.frame != target { canvas.frame = target }
        canvas.applyInitialFitIfNeeded()
        canvas.syncPaperBackground()
    }
}

/// PencilKit 手写画布：系统工具面板选择笔、橡皮与颜色，墨迹编码为 `PKDrawing.dataRepresentation()`。
struct HandwritingCanvasView: UIViewRepresentable {
    let ink: NoteInkStore
    let paperStyle: NotePaperStyle
    var paperDensity: NotePaperDensity = .standard
    var initialPageCount: Int = 1
    var initialPageHeight: Double? = nil
    var highlightRect: CGRect? = nil

    /// iPad 上禁用手指落笔：手指只负责滚动、缩放与选择，Apple Pencil 负责书写，
    /// 从根源避免双指手势起笔时在画布上留下误画；iPhone 没有 Pencil，仍保留手指书写。
    private static var usesPencilOnlyDrawing: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(ink: ink)
    }

    func makeUIView(context: Context) -> NoteHandwritingContainerView {
        let container = NoteHandwritingContainerView()
        let canvas = container.canvas
        canvas.delegate = context.coordinator
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.drawingPolicy = Self.usesPencilOnlyDrawing ? .pencilOnly : .anyInput
        canvas.tool = PKInkingTool(.pen, color: .black, width: 3)
        canvas.isScrollEnabled = true
        canvas.alwaysBounceVertical = true
        canvas.showsVerticalScrollIndicator = true
        canvas.minimumZoomScale = 1
        canvas.maximumZoomScale = 3.0
        // 关闭缩放回弹，避免捏合时出现超出最小 / 最大缩放范围的过度缩放效果。
        canvas.bouncesZoom = false
        canvas.onPageInfoChange = { [weak ink = ink] current, total in
            ink?.updatePageInfo(current: current, total: total)
        }
        container.paperStyle = paperStyle
        container.paperDensity = paperDensity
        canvas.setLogicalPageHeight(initialPageHeight)
        canvas.ensureMinimumPageCount(initialPageCount)
        if !ink.data.isEmpty,
           let drawing = NoteInkStore.visibleDrawing(from: ink.data),
           !drawing.strokes.isEmpty {
            canvas.drawing = drawing
            let bottom = drawing.bounds.maxY
            if bottom.isFinite, bottom > 0 {
                canvas.ensureContentIncludes(bottom: bottom + 24)
            }
            let right = drawing.bounds.maxX
            if right.isFinite, right > 0 {
                canvas.setReferenceContentWidth(right + 24)
            }
        }
        // 以画布重新编码后的规范数据作为初始基线，避免打开已有手写笔记时的代理回调被误判为本地修改。
        context.coordinator.lastSyncedData = canvas.drawing.strokes.isEmpty ? Data() : canvas.drawing.dataRepresentation()
        context.coordinator.ink.canvas = canvas
        context.coordinator.attachToolPicker(to: canvas)
        DispatchQueue.main.async { [weak canvas] in
            canvas?.reportPageInfo()
            canvas?.syncPaperBackground()
        }
        return container
    }

    func updateUIView(_ uiView: NoteHandwritingContainerView, context: Context) {
        context.coordinator.ink.canvas = uiView.canvas
        uiView.paperStyle = paperStyle
        uiView.paperDensity = paperDensity
        context.coordinator.updateHighlight(rect: highlightRect, canvas: uiView.canvas)
    }

    static func dismantleUIView(_ uiView: NoteHandwritingContainerView, coordinator: Coordinator) {
        let canvas = uiView.canvas
        coordinator.flush(from: canvas, deferPublish: true)
        coordinator.toolPicker.setVisible(false, forFirstResponder: canvas)
        coordinator.toolPicker.removeObserver(canvas)
        canvas.onPageInfoChange = nil
        canvas.paperBackground = nil
        canvas.highlightView = nil
        if coordinator.ink.canvas === canvas {
            coordinator.ink.canvas = nil
        }
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        let ink: NoteInkStore
        let toolPicker = PKToolPicker()
        var lastSyncedData = Data()
        private var pendingFlush: DispatchWorkItem?
        private var lastScrolledHighlightRect: CGRect?
        private var latestHighlightRect: CGRect?
        private var pendingHighlightScroll: DispatchWorkItem?

        init(ink: NoteInkStore) {
            self.ink = ink
            super.init()
        }

        /// 高亮目标变化时滚动到该区域；画布尚未完成首轮布局时延后重试。
        func updateHighlight(rect: CGRect?, canvas: PagingCanvasView) {
            pendingHighlightScroll?.cancel()
            pendingHighlightScroll = nil
            latestHighlightRect = rect
            canvas.setHighlightRect(rect)
            guard let rect else {
                lastScrolledHighlightRect = nil
                return
            }
            guard rect != lastScrolledHighlightRect else { return }
            guard canvas.bounds.height > 1, canvas.bounds.width > 1 else {
                let work = DispatchWorkItem { [weak self, weak canvas] in
                    guard let self, let canvas,
                          self.latestHighlightRect == rect,
                          canvas.bounds.height > 1, canvas.bounds.width > 1,
                          self.lastScrolledHighlightRect != rect else { return }
                    self.lastScrolledHighlightRect = rect
                    canvas.scrollToDrawingRect(rect, animated: false)
                }
                pendingHighlightScroll = work
                DispatchQueue.main.async(execute: work)
                return
            }
            lastScrolledHighlightRect = rect
            canvas.scrollToDrawingRect(rect, animated: true)
        }

        func attachToolPicker(to canvas: PKCanvasView) {
            // 输入策略由设备固定：iPad 仅 Pencil 可写、iPhone 仅手指可写，
            // 隐藏工具面板里的“用手指绘制”开关，避免用户切换后与画布策略不一致。
            toolPicker.showsDrawingPolicyControls = false
            toolPicker.addObserver(canvas)
            DispatchQueue.main.async { [weak self, weak canvas] in
                guard let self, let canvas else { return }
                self.ensureVisibleToolColor()
                toolPicker.setVisible(true, forFirstResponder: canvas)
                canvas.becomeFirstResponder()
            }
        }

        /// 系统深色模式会把 PencilKit 笔色自动调成白色；本应用纸张始终为浅色，
        /// 若当前笔色在浅色纸上不可见则改回黑色，避免落笔看不见。
        private func ensureVisibleToolColor() {
            guard let tool = toolPicker.selectedTool as? PKInkingTool,
                  NoteInkStore.isInvisibleInk(tool.color) else { return }
            toolPicker.selectedTool = PKInkingTool(tool.inkType, color: .black, width: tool.width)
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            pendingFlush?.cancel()
            let work = DispatchWorkItem { [weak self, weak canvasView] in
                guard let self, let canvasView else { return }
                self.flush(from: canvasView)
            }
            pendingFlush = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        }

        func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
            ensureVisibleToolColor()
            // 若系统深色模式把刚写下的笔画变成白色不可见，立即在画布上改回黑色。
            if let visible = NoteInkStore.visibleDrawing(from: canvasView.drawing.dataRepresentation()),
               visible != canvasView.drawing {
                canvasView.drawing = visible
            }
            flush(from: canvasView)
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard let canvas = scrollView as? PagingCanvasView else { return }
            canvas.refreshPageInfo()
            canvas.syncPaperBackground()
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            guard let canvas = scrollView as? PagingCanvasView else { return }
            canvas.refreshPageInfo()
            canvas.syncPaperBackground()
        }

        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            guard let canvas = scrollView as? PagingCanvasView else { return }
            canvas.refreshPageInfo()
            canvas.syncPaperBackground()
        }

        func flush(from canvasView: PKCanvasView, deferPublish: Bool = false) {
            pendingFlush?.cancel()
            pendingFlush = nil
            let data: Data
            if canvasView.drawing.strokes.isEmpty {
                data = Data()
            } else {
                let raw = canvasView.drawing.dataRepresentation()
                // visibleDrawing 解码失败时退回原始编码，绝不能回退成空 Data 清空用户笔迹。
                data = NoteInkStore.visibleDrawing(from: raw)?.dataRepresentation() ?? raw
            }
            // 远端替换画布触发的代理回调，或只是重新编码了同一组笔画：同步基线后直接忽略，
            // 不把远端墨迹或编码差异当成本地新编辑。
            if let baseline = ink.remoteCanvasBaseline, data == baseline {
                lastSyncedData = data
                return
            }
            guard data != lastSyncedData else { return }
            if NoteInkStore.sameDrawing(ink.data, data) {
                lastSyncedData = data
                return
            }
            lastSyncedData = data
            ink.update(data, deferPublish: deferPublish)
        }
    }
}
