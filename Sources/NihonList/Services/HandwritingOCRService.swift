import CryptoKit
import Foundation
import UIKit
import Vision
import os

/// 本地手写识别服务：后台把 PencilKit 墨迹分块渲染成页面图片，使用 Vision 识别日 / 中 / 英文字，
/// 然后把识别文本、逐行位置和墨迹哈希写回笔记。识别结果只作为可重建的派生数据，不修改原始 `inkData`。
@MainActor
final class HandwritingOCRService {
    static let shared = HandwritingOCRService()

    /// 识别流程版本；修改分块、语言或模型后递增即可让旧笔记重新识别。
    nonisolated static let recognitionVersion = 1

    /// 识别渲染宽度（点）。2x 输出约 2048px 宽，接近 A4 200dpi，兼顾小字识别与内存占用。
    nonisolated static let renderWidth: CGFloat = 1024
    /// 单次送入 Vision 的最大页面高度（点），配合 2x 输出约 2900px 高。
    nonisolated private static let chunkHeight: CGFloat = 1448
    /// 相邻分块重叠高度（点），避免行文字被分块边界切断。
    nonisolated private static let chunkOverlap: CGFloat = 160

    private var pendingKeys: [String] = []
    private var rerunKeys = Set<String>()
    private var activeKey: String?
    private var pendingScanInFlight = false

    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "NihonList",
        category: "HandwritingOCR"
    )

    private init() {}

    /// 被识别墨迹的 SHA256，用于判断识别结果是否仍对应当前手写内容。
    nonisolated static func inkHash(for data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// 保存笔记后调用：仅当墨迹非空且缺失 / 过期识别结果时排队。
    func scheduleRecognition(for key: String, store: AppStore) {
        guard let note = store.state.notes?[key],
              let ink = note.inkData,
              !ink.isEmpty else {
            pendingKeys.removeAll { $0 == key }
            rerunKeys.remove(key)
            return
        }
        let hash = Self.inkHash(for: ink)
        guard Self.needsRecognition(note: note, inkHash: hash) else {
            pendingKeys.removeAll { $0 == key }
            return
        }
        if activeKey == key {
            rerunKeys.insert(key)
            return
        }
        if !pendingKeys.contains(key) {
            pendingKeys.append(key)
        }
        drain(store: store)
    }

    /// 启动或回到前台时补扫历史上尚未识别 / 识别版本过期的纯手写与含手写笔记。
    /// 全量墨迹哈希在后台线程计算，主线程只负责快照与入队。
    func scheduleAllPending(store: AppStore) {
        guard !pendingScanInFlight else { return }
        let jobs = store.allNotes().compactMap { entry -> PendingOCRScanJob? in
            guard let ink = entry.note.inkData, !ink.isEmpty else { return nil }
            return PendingOCRScanJob(
                key: entry.key,
                ink: ink,
                storedHash: entry.note.handwritingOCRInkHash,
                storedVersion: entry.note.handwritingOCRVersion,
                hasOCRText: entry.note.handwritingOCRText != nil
            )
        }
        guard !jobs.isEmpty else {
            drain(store: store)
            return
        }
        pendingScanInFlight = true
        Task.detached(priority: .utility) { [weak self, weak store] in
            let pending = jobs.compactMap { job -> String? in
                let hash = Self.inkHash(for: job.ink)
                return Self.needsRecognition(job: job, inkHash: hash) ? job.key : nil
            }
            await MainActor.run { [weak self, weak store] in
                guard let self else { return }
                self.pendingScanInFlight = false
                guard let store else { return }
                for key in pending {
                    if self.activeKey == key {
                        self.rerunKeys.insert(key)
                    } else if !self.pendingKeys.contains(key) {
                        self.pendingKeys.append(key)
                    }
                }
                self.drain(store: store)
            }
        }
    }

    private func drain(store: AppStore) {
        guard activeKey == nil, !pendingKeys.isEmpty else { return }
        let key = pendingKeys.removeFirst()
        guard let note = store.state.notes?[key],
              let ink = note.inkData,
              !ink.isEmpty else {
            drain(store: store)
            return
        }
        let hash = Self.inkHash(for: ink)
        guard Self.needsRecognition(note: note, inkHash: hash) else {
            drain(store: store)
            return
        }

        activeKey = key
        let pageCount = max(note.handwritingPageCount ?? 1, 1)
        Task.detached(priority: .utility) { [weak self, weak store] in
            let result = Self.recognize(inkData: ink, pageCount: pageCount)
            await MainActor.run { [weak self, weak store] in
                guard let self else { return }
                if let store, let result {
                    store.applyHandwritingOCRResult(result, for: key)
                } else if result == nil {
                    self.logger.warning("手写识别未生成结果：\(key, privacy: .private)")
                }
                let shouldRerun = self.rerunKeys.remove(key) != nil
                if shouldRerun, let store,
                   let latest = store.state.notes?[key],
                   let latestInk = latest.inkData,
                   !latestInk.isEmpty,
                   Self.needsRecognition(note: latest, inkHash: Self.inkHash(for: latestInk)),
                   !self.pendingKeys.contains(key) {
                    self.pendingKeys.append(key)
                }
                self.activeKey = nil
                if let store {
                    self.drain(store: store)
                }
            }
        }
    }

    nonisolated private static func needsRecognition(note: UserNote, inkHash: String) -> Bool {
        note.handwritingOCRText == nil
            || note.handwritingOCRInkHash != inkHash
            || note.handwritingOCRVersion != recognitionVersion
    }

    nonisolated private static func needsRecognition(job: PendingOCRScanJob, inkHash: String) -> Bool {
        !job.hasOCRText
            || job.storedHash != inkHash
            || job.storedVersion != recognitionVersion
    }

    // MARK: - Rendering + Vision

    nonisolated private static func recognize(inkData: Data, pageCount: Int) -> HandwritingOCRResult? {
        guard let layout = HandwritingImageRenderer.layout(data: inkData, width: renderWidth) else {
            return nil
        }
        let totalHeight = layout.totalDisplayHeight
        guard totalHeight.isFinite, totalHeight > 1 else { return nil }

        let safePageCount = max(pageCount, 1)
        let approxPageHeight = totalHeight / CGFloat(safePageCount)
        var candidates: [OCRLineCandidate] = []
        var yStart: CGFloat = 0

        while yStart < totalHeight - 0.5 {
            let remaining = totalHeight - yStart
            let height = min(chunkHeight + chunkOverlap, remaining)
            let image: UIImage? = autoreleasepool {
                HandwritingImageRenderer.renderChunk(
                    layout: layout,
                    yStart: yStart,
                    height: height,
                    displayWidth: renderWidth,
                    paperStyle: .blank,
                    paperDensity: .standard,
                    scale: 2
                )
            }
            guard let image else { break }

            let observations = recognizeLines(in: image)
            for observation in observations {
                guard let candidate = observation.topCandidates(1).first else { continue }
                let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }

                let box = observation.boundingBox
                let globalRect = CGRect(
                    x: box.minX * renderWidth,
                    y: yStart + (1 - box.maxY) * height,
                    width: box.width * renderWidth,
                    height: box.height * height
                )
                let normalizedRect = CGRect(
                    x: globalRect.minX / renderWidth,
                    y: globalRect.minY / max(totalHeight, 1),
                    width: globalRect.width / renderWidth,
                    height: globalRect.height / max(totalHeight, 1)
                )
                let page = min(
                    max(Int(globalRect.midY / max(approxPageHeight, 1)) + 1, 1),
                    safePageCount
                )
                let line = NoteHandwritingLine(
                    text: text,
                    page: page,
                    x: normalizedRect.minX,
                    y: normalizedRect.minY,
                    width: normalizedRect.width,
                    height: normalizedRect.height,
                    confidence: candidate.confidence
                )
                let normalizedText = normalizedForOverlap(text)
                if let index = candidates.firstIndex(where: { existing in
                    let overlap = intersectionOverUnion(existing.globalRect, globalRect)
                    if overlap > 0.5 { return true }
                    guard !normalizedText.isEmpty, existing.normalizedText == normalizedText else {
                        return false
                    }
                    let dx = abs(existing.globalRect.midX - globalRect.midX)
                    let dy = abs(existing.globalRect.midY - globalRect.midY)
                    return dx < renderWidth * 0.015 && dy < chunkOverlap * 0.75
                }) {
                    if candidate.confidence > candidates[index].line.confidence {
                        candidates[index] = OCRLineCandidate(
                            line: line,
                            globalRect: globalRect,
                            normalizedText: normalizedText
                        )
                    }
                } else {
                    candidates.append(OCRLineCandidate(
                        line: line,
                        globalRect: globalRect,
                        normalizedText: normalizedText
                    ))
                }
            }
            yStart += chunkHeight
        }

        candidates.sort { a, b in
            if abs(a.globalRect.midY - b.globalRect.midY) > 6 {
                return a.globalRect.midY < b.globalRect.midY
            }
            return a.globalRect.midX < b.globalRect.midX
        }
        let lines = candidates.map(\.line)
        let text = lines.map(\.text).joined(separator: "\n")
        return HandwritingOCRResult(
            text: text,
            lines: lines,
            inkHash: inkHash(for: inkData),
            version: recognitionVersion,
            recognizedAt: Date()
        )
    }

    nonisolated private static func recognizeLines(in image: UIImage) -> [VNRecognizedTextObservation] {
        guard let cgImage = image.cgImage else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["ja-JP", "zh-Hans", "zh-Hant", "en-US"]
        request.minimumTextHeight = 0.008

        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }
        return request.results ?? []
    }

    nonisolated private static func normalizedForOverlap(_ text: String) -> String {
        text.filter { !$0.isWhitespace }
    }

    nonisolated private static func intersectionOverUnion(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let intersection = a.intersection(b)
        guard !intersection.isNull, !intersection.isEmpty else { return 0 }
        let intersectionArea = intersection.width * intersection.height
        let unionArea = a.width * a.height + b.width * b.height - intersectionArea
        return unionArea > 0 ? intersectionArea / unionArea : 0
    }
}

private struct OCRLineCandidate {
    let line: NoteHandwritingLine
    let globalRect: CGRect
    let normalizedText: String
}

/// 后台扫描快照，仅携带判断是否需要识别所需的字段。
private struct PendingOCRScanJob: Sendable {
    let key: String
    let ink: Data
    let storedHash: String?
    let storedVersion: Int?
    let hasOCRText: Bool
}

/// 按搜索关键词筛选手写识别行：优先返回同时包含全部关键词的行；多词跨行时退回包含任一关键词的行。
enum HandwritingOCRSearch {
    nonisolated static func matchingLines(
        in lines: [NoteHandwritingLine],
        query: String
    ) -> [NoteHandwritingLine] {
        let tokens = SearchIndex.tokens(from: query)
        guard !tokens.isEmpty, !lines.isEmpty else { return [] }
        let normalized = lines.map { ($0, SearchTextNormalizer.normalize($0.text)) }
        let strong = normalized
            .filter { _, text in tokens.allSatisfy { text.contains($0) } }
            .map { $0.0 }
        if !strong.isEmpty { return strong }
        return normalized
            .filter { _, text in tokens.contains { text.contains($0) } }
            .map { $0.0 }
    }
}
