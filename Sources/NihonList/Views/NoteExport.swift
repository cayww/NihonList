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

/// 导出文档渲染视图：统一复用预览里的 Markdown 样式，并附带同步渲染的手写图片。
private struct NoteExportDocumentView: View {
    let title: String
    let subtitle: String?
    let bodyText: String
    let handwritingImage: UIImage?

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
            if let handwritingImage {
                Image(uiImage: handwritingImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.colorScheme, .light)
        .background(Color.white)
    }
}

/// Markdown / PDF 导出服务。PDF 先渲染成整张长图，再按 A4 页面切片分页，保证手写与文字一起输出。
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

        let handwritingImage = HandwritingImageRenderer.render(
            data: inkData,
            width: contentWidth,
            scale: 2,
            paperStyle: paperStyle,
            paperDensity: paperDensity
        )
        let document = NoteExportDocumentView(
            title: title,
            subtitle: subtitle,
            bodyText: body,
            handwritingImage: handwritingImage
        )
        .frame(width: contentWidth, alignment: .leading)

        let renderer = ImageRenderer(content: document)
        renderer.scale = 2
        guard let image = renderer.uiImage else { return nil }

        let totalHeight = max(image.size.height, 1)
        let pdfRenderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize))
        return pdfRenderer.pdfData { context in
            var offset: CGFloat = 0
            repeat {
                context.beginPage()
                let cgContext = context.cgContext
                cgContext.setFillColor(UIColor.white.cgColor)
                cgContext.fill(CGRect(origin: .zero, size: pageSize))

                let sliceHeight = min(contentHeight, max(totalHeight - offset, 1))
                let drawRect = CGRect(
                    x: margin,
                    y: margin - offset,
                    width: contentWidth,
                    height: totalHeight
                )
                cgContext.saveGState()
                cgContext.clip(to: CGRect(
                    x: margin,
                    y: margin,
                    width: contentWidth,
                    height: sliceHeight
                ))
                image.draw(in: drawRect)
                cgContext.restoreGState()
                offset += contentHeight
            } while offset < totalHeight - 0.5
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