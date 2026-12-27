import SwiftUI
import PencilKit
import UIKit

/// 手写墨迹持有对象：画布回调直接写入 `data`，编辑器保存与切换模式时读取最新值。
/// `isEmpty` 只在「有/无墨迹」切换时发布，避免笔画过程中频繁触发界面刷新。
final class NoteInkStore: ObservableObject {
    private(set) var data: Data
    @Published private(set) var isEmpty: Bool
    @Published private(set) var currentPage: Int = 1
    @Published private(set) var totalPages: Int = 1
    /// 当前挂载的画布；用于保存前同步最新墨迹与清空手写。
    weak var canvas: PKCanvasView?

    init(data: Data = Data()) {
        self.data = data
        self.isEmpty = data.isEmpty
    }

    func update(_ newData: Data, deferPublish: Bool = false) {
        data = newData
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
    func syncFromCanvas() {
        guard let canvas else { return }
        let latest = canvas.drawing.dataRepresentation()
        if latest != data { update(latest) }
    }

    /// 清空全部手写笔迹（同步清空正在显示的手写画布）。
    func clear() {
        canvas?.drawing = PKDrawing()
        (canvas as? PagingCanvasView)?.resetScrollableHeight()
        updatePageInfo(current: 1, total: 1)
        update(Data())
    }

    /// 在当前手写画布下方追加一页，并滚动到新区域。
    func addPage() {
        guard let pagingCanvas = canvas as? PagingCanvasView else { return }
        pagingCanvas.appendPage()
        updatePageInfo(current: pagingCanvas.currentPageNumber, total: pagingCanvas.pageCount)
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

/// 只读手写预览：把手写墨迹渲染成图片，避免在预览模式下挂载可交互画布和工具面板。
/// 渲染范围保留页面的原始坐标与留白，不再按笔迹外接矩形裁成小图后放大铺满宽度。
struct HandwritingPreviewView: View {
    let data: Data
    let paperStyle: NotePaperStyle
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?
    @State private var didAttemptRender = false
    @State private var availableWidth: CGFloat = 0

    var body: some View {
        Group {
            if let image {
                // 显式按图片比例撑开高度，避免可缩放 Image 在纵向 ScrollView 里得不到高度约束。
                Color.clear
                    .aspectRatio(
                        image.size.width / max(image.size.height, 1),
                        contentMode: .fit
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                    }
            } else if !data.isEmpty {
                if didAttemptRender {
                    Text("手写内容暂时无法预览")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 64, alignment: .center)
                } else {
                    Color.clear.frame(minHeight: 64)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: HandwritingPreviewWidthKey.self, value: proxy.size.width)
            }
        )
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("手写笔记")
        .onAppear { render() }
        .onChange(of: data) { _, _ in render() }
        .onChange(of: paperStyle) { _, _ in render() }
        .onChange(of: displayScale) { _, _ in render() }
        .onPreferenceChange(HandwritingPreviewWidthKey.self) { width in
            guard width > 1, abs(width - availableWidth) > 0.5 else { return }
            availableWidth = width
            render()
        }
    }

    private func render() {
        didAttemptRender = true
        image = HandwritingImageRenderer.render(
            data: data,
            width: availableWidth,
            scale: displayScale,
            paperStyle: paperStyle
        )
    }
}

/// 同步把手写墨迹渲染成保留页面坐标与留白的图片，供预览与导出共用。
enum HandwritingImageRenderer {
    static func render(
        data: Data,
        width: CGFloat,
        scale: CGFloat,
        paperStyle: NotePaperStyle = .blank
    ) -> UIImage? {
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
        let pageRect = CGRect(
            x: pageOriginX,
            y: pageOriginY,
            width: max(pageWidth, 1),
            height: max(pageHeight, 1)
        )
        let renderScale = max(scale, 1)
        let inkImage = drawing.image(from: pageRect, scale: renderScale)
        guard paperStyle != .blank else { return inkImage }

        let pageSize = CGSize(width: max(pageWidth, 1), height: max(pageHeight, 1))
        let format = UIGraphicsImageRendererFormat()
        format.scale = renderScale
        format.opaque = true
        return UIGraphicsImageRenderer(size: pageSize, format: format).image { output in
            let context = output.cgContext
            NotePaperRenderer.drawPage(
                style: paperStyle,
                in: CGRect(origin: .zero, size: pageSize),
                context: context
            )
            inkImage.draw(in: CGRect(origin: .zero, size: pageSize))
        }
    }
}

private struct HandwritingPreviewWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// 可纵向扩展、支持双指缩放的 PencilKit 画布：按屏幕可见高度分页，追加页面后继续向下滚动书写。
final class PagingCanvasView: PKCanvasView {
    private var minimumContentHeight: CGFloat = 0
    private var isEnforcingContentSize = false
    private var lastReportedPageInfo: (current: Int, total: Int)?
    var onPageInfoChange: ((Int, Int) -> Void)?
    weak var paperBackground: NotePaperBackgroundView?

    override func layoutSubviews() {
        super.layoutSubviews()
        enforceContentSize()
        notifyPageInfoIfNeeded()
        syncPaperBackground()
    }

    /// 把当前滚动偏移与缩放传给背景纸张，让横线/网格与墨迹一起移动。
    func syncPaperBackground() {
        paperBackground?.sync(zoom: zoomScale, offset: contentOffset)
    }

    /// 重新载入已有墨迹时，保证画布高度包含墨迹最低点，避免滚动区域装不下旧笔迹。
    func ensureContentIncludes(bottom: CGFloat) {
        guard bottom.isFinite, bottom > 0 else { return }
        minimumContentHeight = max(minimumContentHeight, bottom)
        enforceContentSize()
        notifyPageInfoIfNeeded()
    }

    var pageCount: Int {
        guard bounds.height > 0 else { return 1 }
        let unit = bounds.height
        let totalHeight = max(minimumContentHeight, unit)
        return max(1, Int(ceil(totalHeight / unit)))
    }

    var currentPageNumber: Int {
        guard bounds.height > 0 else { return 1 }
        let unit = bounds.height
        let scale = max(zoomScale, 0.01)
        let centerContentY = (contentOffset.y + bounds.height / 2) / scale
        let raw = Int(floor(centerContentY / unit)) + 1
        return min(max(raw, 1), pageCount)
    }

    /// 向下追加一页，并滚动到新页面。追加前先还原缩放，避免在缩放状态下改写 contentSize。
    func appendPage(animated: Bool = true) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        if abs(zoomScale - 1) > 0.01 {
            setZoomScale(1, animated: false)
        }
        let targetPage = pageCount + 1
        minimumContentHeight = CGFloat(targetPage) * bounds.height
        enforceContentSize(force: true)
        layoutIfNeeded()
        scrollToPage(targetPage, animated: animated)
    }

    func scrollToPage(_ page: Int, animated: Bool = true) {
        guard bounds.height > 0 else { return }
        let targetPage = min(max(page, 1), pageCount)
        let scale = max(zoomScale, 0.01)
        let targetContentY = CGFloat(targetPage - 1) * bounds.height
        let scaledMinimum = minimumContentHeight * scale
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
        setZoomScale(1, animated: animated)
        reportPageInfo()
        syncPaperBackground()
        DispatchQueue.main.asyncAfter(deadline: .now() + (animated ? 0.35 : 0)) { [weak self] in
            self?.reportPageInfo()
            self?.syncPaperBackground()
        }
    }

    func resetScrollableHeight() {
        if abs(zoomScale - 1) > 0.01 {
            setZoomScale(1, animated: false)
        }
        minimumContentHeight = 0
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
        // UIScrollView 在缩放时会自行调整 contentSize，此时不要用未缩放页面高度覆盖它。
        if !force, abs(zoomScale - 1) > 0.01 { return }
        isEnforcingContentSize = true
        defer { isEnforcingContentSize = false }
        let target = CGSize(width: bounds.width, height: max(bounds.height, minimumContentHeight))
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

/// 容器：纸张背景固定铺在可见视口，PencilKit 画布透明叠在上方，滚动/缩放时同步重绘纸张。
final class NoteHandwritingContainerView: UIView {
    let paperView = NotePaperBackgroundView()
    let canvas = PagingCanvasView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        addSubview(paperView)
        addSubview(canvas)
        canvas.paperBackground = paperView
    }

    required init?(coder: NSCoder) { fatalError("No storyboard") }

    var paperStyle: NotePaperStyle {
        get { paperView.paperStyle }
        set {
            paperView.setStyle(newValue)
            canvas.syncPaperBackground()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let target = CGRect(origin: .zero, size: bounds.size)
        if paperView.frame != target { paperView.frame = target }
        if canvas.frame != target { canvas.frame = target }
        canvas.syncPaperBackground()
    }
}

/// PencilKit 手写画布：系统工具面板选择笔、橡皮与颜色，墨迹编码为 `PKDrawing.dataRepresentation()`。
struct HandwritingCanvasView: UIViewRepresentable {
    let ink: NoteInkStore
    let paperStyle: NotePaperStyle

    func makeCoordinator() -> Coordinator {
        Coordinator(ink: ink)
    }

    func makeUIView(context: Context) -> NoteHandwritingContainerView {
        let container = NoteHandwritingContainerView()
        let canvas = container.canvas
        canvas.delegate = context.coordinator
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.drawingPolicy = .anyInput
        canvas.tool = PKInkingTool(.pen, color: .black, width: 3)
        canvas.isScrollEnabled = true
        canvas.alwaysBounceVertical = true
        canvas.showsVerticalScrollIndicator = true
        canvas.minimumZoomScale = 0.75
        canvas.maximumZoomScale = 3.0
        canvas.bouncesZoom = true
        canvas.onPageInfoChange = { [weak ink = ink] current, total in
            ink?.updatePageInfo(current: current, total: total)
        }
        container.paperStyle = paperStyle
        if !ink.data.isEmpty, let drawing = try? PKDrawing(data: ink.data) {
            canvas.drawing = drawing
            let bottom = drawing.bounds.maxY
            if bottom.isFinite, bottom > 0 {
                canvas.ensureContentIncludes(bottom: bottom + 24)
            }
        }
        context.coordinator.lastSyncedData = ink.data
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
    }

    static func dismantleUIView(_ uiView: NoteHandwritingContainerView, coordinator: Coordinator) {
        let canvas = uiView.canvas
        coordinator.flush(from: canvas, deferPublish: true)
        coordinator.toolPicker.setVisible(false, forFirstResponder: canvas)
        coordinator.toolPicker.removeObserver(canvas)
        canvas.onPageInfoChange = nil
        canvas.paperBackground = nil
        if coordinator.ink.canvas === canvas {
            coordinator.ink.canvas = nil
        }
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        let ink: NoteInkStore
        let toolPicker = PKToolPicker()
        var lastSyncedData = Data()
        private var pendingFlush: DispatchWorkItem?

        init(ink: NoteInkStore) {
            self.ink = ink
            super.init()
        }

        func attachToolPicker(to canvas: PKCanvasView) {
            toolPicker.addObserver(canvas)
            DispatchQueue.main.async { [toolPicker, weak canvas] in
                guard let canvas else { return }
                toolPicker.setVisible(true, forFirstResponder: canvas)
                canvas.becomeFirstResponder()
            }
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
            let data = canvasView.drawing.dataRepresentation()
            guard data != lastSyncedData else { return }
            lastSyncedData = data
            ink.update(data, deferPublish: deferPublish)
        }
    }
}
