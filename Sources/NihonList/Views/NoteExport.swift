import SwiftUI
import UIKit

/// 分享面板：把导出好的 Markdown / PDF 临时文件交给系统分享。
struct NoteShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct NoteExportFile: Identifiable {
    let id = UUID()
    let url: URL
}

/// 导出文档文字视图：统一复用预览里的 Markdown 样式；手写部分按页单独绘制，避免整篇位图化。
private struct NoteExportDocumentView: View {
    let title: String
    let subtitle: String?
    let bodyText: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(title)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(.black)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let subtitle, !subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(.gray)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                MarkdownContentView(source: bodyText, baseSize: 14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.colorScheme, .light)
        .background(Color.white)
    }
}

/// Markdown / PDF 导出服务。PDF 文字按页切片，手写按页面高度分块渲染，避免多页手写生成超大整图。
@MainActor
enum NoteExportService {
    static func markdownString(title: String, subtitle: String?, body: String) -> String {
        var sections: [String] = []
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanTitle.isEmpty {
            sections.append("# \(cleanTitle)")
        }
        let cleanSubtitle = subtitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !cleanSubtitle.isEmpty {
            sections.append(cleanSubtitle)
        }
        if !body.isEmpty {
            sections.append(body)
        }
        return sections.joined(separator: "\n\n")
    }

    static func makeTemporaryFile(
        fileName: String,
        fileExtension: String,
        data: Data
    ) -> URL? {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("NihonListExports", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let safeName = safeFileName(fileName)
            let url = directory.appendingPathComponent("\(safeName)-\(UUID().uuidString.prefix(6)).\(fileExtension)")
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    static func pdfData(
        title: String,
        subtitle: String?,
        body: String,
        inkData: Data,
        paperStyle: NotePaperStyle,
        paperDensity: NotePaperDensity = .standard
    ) -> Data? {
        let pageSize = CGSize(width: 595.28, height: 841.89)
        let margin: CGFloat = 36
        let contentWidth = pageSize.width - margin * 2
        let contentHeight = pageSize.height - margin * 2
        let minimumHandwritingTail: CGFloat = 48

        let hasText = !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !(subtitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            || !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        var textImage: UIImage?
        if hasText {
            let document = NoteExportDocumentView(title: title, subtitle: subtitle, bodyText: body)
                .frame(width: contentWidth, alignment: .leading)
            let renderer = ImageRenderer(content: document)
            renderer.scale = 2
            textImage = renderer.uiImage
        }
        let handwritingLayout = HandwritingImageRenderer.layout(data: inkData, width: contentWidth)
        guard textImage != nil || handwritingLayout != nil else { return nil }

        let pdfRenderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize))
        return pdfRenderer.pdfData { context in
            var pageOpen = false
            var cursorY = margin
            var availableHeight = contentHeight

            func beginPage() {
                context.beginPage()
                let cgContext = context.cgContext
                cgContext.setFillColor(UIColor.white.cgColor)
                cgContext.fill(CGRect(origin: .zero, size: pageSize))
                pageOpen = true
                cursorY = margin
                availableHeight = contentHeight
            }

            if let textImage {
                let totalHeight = max(textImage.size.height, 1)
                var offset: CGFloat = 0
                repeat {
                    beginPage()
                    let sliceHeight = min(contentHeight, max(totalHeight - offset, 1))
                    let drawRect = CGRect(
                        x: margin,
                        y: margin - offset,
                        width: contentWidth,
                        height: totalHeight
                    )
                    let cgContext = context.cgContext
                    cgContext.saveGState()
                    cgContext.clip(to: CGRect(
                        x: margin,
                        y: margin,
                        width: contentWidth,
                        height: sliceHeight
                    ))
                    textImage.draw(in: drawRect)
                    cgContext.restoreGState()

                    cursorY = margin + sliceHeight
                    let remaining = contentHeight - sliceHeight
                    availableHeight = remaining >= minimumHandwritingTail ? remaining : 0
                    offset += contentHeight
                } while offset < totalHeight - 0.5
            }

            if let handwritingLayout {
                let totalHandwritingHeight = handwritingLayout.totalDisplayHeight
                var yAdvance: CGFloat = 0
                while yAdvance < totalHandwritingHeight - 0.5 {
                    if !pageOpen || availableHeight < 1 {
                        beginPage()
                    }
                    let chunkHeight = min(availableHeight, totalHandwritingHeight - yAdvance)
                    guard chunkHeight > 0.5 else { break }
                    autoreleasepool {
                        guard let chunk = HandwritingImageRenderer.renderChunk(
                            layout: handwritingLayout,
                            yStart: yAdvance,
                            height: chunkHeight,
                            displayWidth: contentWidth,
                            paperStyle: paperStyle,
                            paperDensity: paperDensity,
                            scale: 2
                        ) else { return }
                        chunk.draw(in: CGRect(
                            x: margin,
                            y: cursorY,
                            width: contentWidth,
                            height: chunkHeight
                        ))
                    }
                    yAdvance += chunkHeight
                    cursorY += chunkHeight
                    availableHeight -= chunkHeight
                    if availableHeight < 1 { availableHeight = 0 }
                }
            }

            if !pageOpen {
                beginPage()
            }
        }
    }

    private static func safeFileName(_ raw: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:?%*|\"<>\n\r\t")
        let pieces = raw.components(separatedBy: invalid)
        let joined = pieces.joined(separator: "_").trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmed = String(joined.prefix(48))
        return trimmed.isEmpty ? "笔记" : trimmed
    }
}