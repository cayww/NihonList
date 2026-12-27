import SwiftUI
import PencilKit
import UIKit

/// 手写墨迹持有对象：画布回调直接写入 `data`，编辑器保存与切换模式时读取最新值。
/// `isEmpty` 只在「有/无墨迹」切换时发布，避免笔画过程中频繁触发界面刷新。
final class NoteInkStore: ObservableObject {
    private(set) var data: Data
    @Published private(set) var isEmpty: Bool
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
        update(Data())
    }
}

/// 只读手写预览：把手写墨迹渲染成图片，避免在预览模式下挂载可交互画布和工具面板。
/// 渲染范围保留页面的原始坐标与留白，不再按笔迹外接矩形裁成小图后放大铺满宽度。
struct HandwritingPreviewView: View {
    let data: Data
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
        .onChange(of: displayScale) { _, _ in render() }
        .onPreferenceChange(HandwritingPreviewWidthKey.self) { width in
            guard width > 1, abs(width - availableWidth) > 0.5 else { return }
            availableWidth = width
            render()
        }
    }

    private func render() {
        didAttemptRender = true
        guard !data.isEmpty,
              let drawing = try? PKDrawing(data: data),
              !drawing.strokes.isEmpty else {
            image = nil
            return
        }
        let bounds = drawing.bounds
        guard bounds.minX.isFinite, bounds.minY.isFinite,
              bounds.maxX.isFinite, bounds.maxY.isFinite else {
            image = nil
            return
        }
        let edgePadding: CGFloat = 12
        // 笔迹坐标以画布左上角为原点；原点仍保留 0，让只写一个小字时周围留白不被裁掉。
        let pageOriginX = min(0, bounds.minX - edgePadding)
        let pageOriginY = min(0, bounds.minY - edgePadding)
        let measuredWidth = availableWidth > 1
            ? availableWidth
            : max(bounds.maxX + edgePadding * 2, 320)
        let pageWidth = max(measuredWidth, bounds.maxX + edgePadding) - pageOriginX
        let pageHeight = max(pageWidth * (4.0 / 3.0), bounds.maxY + edgePadding - pageOriginY)
        let pageRect = CGRect(
            x: pageOriginX,
            y: pageOriginY,
            width: max(pageWidth, 1),
            height: max(pageHeight, 1)
        )
        image = drawing.image(from: pageRect, scale: max(displayScale, 1))
    }
}

private struct HandwritingPreviewWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// PencilKit 手写画布：系统工具面板选择笔、橡皮与颜色，墨迹编码为 `PKDrawing.dataRepresentation()`。
struct HandwritingCanvasView: UIViewRepresentable {
    let ink: NoteInkStore

    func makeCoordinator() -> Coordinator {
        Coordinator(ink: ink)
    }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.delegate = context.coordinator
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.drawingPolicy = .anyInput
        canvas.tool = PKInkingTool(.pen, color: .black, width: 3)
        if !ink.data.isEmpty, let drawing = try? PKDrawing(data: ink.data) {
            canvas.drawing = drawing
        }
        context.coordinator.lastSyncedData = ink.data
        context.coordinator.ink.canvas = canvas
        context.coordinator.attachToolPicker(to: canvas)
        return canvas
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        context.coordinator.ink.canvas = uiView
    }

    static func dismantleUIView(_ uiView: PKCanvasView, coordinator: Coordinator) {
        coordinator.flush(from: uiView, deferPublish: true)
        coordinator.toolPicker.setVisible(false, forFirstResponder: uiView)
        coordinator.toolPicker.removeObserver(uiView)
        if coordinator.ink.canvas === uiView {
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
