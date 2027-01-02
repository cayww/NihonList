import CryptoKit
import Foundation
import PencilKit
import UIKit
import Vision
import os

/// 本地手写识别服务：
/// - iOS 27+：直接使用 PencilKit `PKStrokeRecognizer` 对笔画识别，并用 `indexableContent` 补充候选索引。
/// - iOS 17–26：把墨迹分块渲染成页面图片，分别向日文、中文、英文发出独立的 Vision 请求，
///   再按假名 / 汉字 / 拉丁字母特征与置信度融合主文本，并保留多语言候选供搜索。
/// 识别结果只是可重建的派生数据，不修改原始 `inkData`。
@MainActor
final class HandwritingOCRService {
    static let shared = HandwritingOCRService()

    /// 识别流程版本；修改分块、语言、融合策略或识别引擎后递增，待识别任务会按版本判断。
    /// iOS 27 的笔画识别与 Vision 结果不能混用，因此返回不同版本号。
    nonisolated static var recognitionVersion: Int {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            return 3000 + PKStrokeRecognizer.recognitionVersion
        }
        #endif
        return 3
    }

    /// 识别渲染宽度（点）。2x 输出约 2048px 宽，接近 A4 200dpi，兼顾小字识别与内存占用。
    nonisolated static let renderWidth: CGFloat = 1024
    /// 单次送入 Vision 的最大页面高度（点），配合 2x 输出约 2900px 高。
    nonisolated private static let chunkHeight: CGFloat = 1448
    /// 相邻分块重叠高度（点），避免行文字被分块边界切断。
    nonisolated private static let chunkOverlap: CGFloat = 160

    private var pendingKeys: [String] = []
    private var rerunKeys = Set<String>()
    /// 用户明确要求丢弃旧结果整篇重识别的任务；即使已有任务正在进行，也不允许旧结果再写回。
    private var forcedRerunKeys = Set<String>()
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

    /// 把用户手动校正过的文本加入本地自定义词库，后续 Vision 请求会通过 `customWords` 参考。
    nonisolated static func recordCorrectedWords(_ texts: [String]) {
        for text in texts {
            for line in text.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                HandwritingUserLexicon.add(trimmed)
                let parts = trimmed.components(separatedBy: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
                for part in parts {
                    let token = part.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard token.count >= 1, token.count <= 24 else { continue }
                    HandwritingUserLexicon.add(token)
                }
            }
        }
    }

    /// 保存笔记后调用：仅当墨迹非空且缺失 / 过期识别结果时排队。
    /// `force` 用于“重新识别整篇”：允许跳过当前结果仍在识别中的旧任务，强制采用新结果。
    func scheduleRecognition(for key: String, store: AppStore, force: Bool = false) {
        guard let note = store.state.notes?[key],
              let ink = note.inkData,
              !ink.isEmpty else {
            pendingKeys.removeAll { $0 == key }
            rerunKeys.remove(key)
            forcedRerunKeys.remove(key)
            return
        }
        if force, activeKey == key {
            // 正在运行的旧任务完成后不能把旧识别结果写回；标记后跳过写回并重新排队。
            forcedRerunKeys.insert(key)
        }
        let hash = Self.inkHash(for: ink)
        guard force || Self.needsRecognition(note: note, inkHash: hash) else {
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
                hasOCRText: entry.note.handwritingOCRText != nil,
                userCorrected: entry.note.handwritingOCRUserCorrected == true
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
        let contextWords = Self.contextWords(for: note, userWords: HandwritingUserLexicon.words())
        let baselineMatchesVersion = (note.handwritingOCRBaselineVersion ?? 0) >= Self.recognitionVersion
        let baselineLines = baselineMatchesVersion ? note.handwritingOCRBaselineLines : nil
        let baselineStrokeIDs = baselineMatchesVersion ? note.handwritingOCRBaselineStrokeIDs : nil
        Task.detached(priority: .utility) { [weak self, weak store] in
            let result = await Self.recognize(
                inkData: ink,
                pageCount: pageCount,
                customWords: contextWords,
                baselineLines: baselineLines,
                baselineStrokeIDs: baselineStrokeIDs
            )
            await MainActor.run { [weak self, weak store] in
                guard let self else { return }
                let shouldRerun = self.rerunKeys.remove(key) != nil
                let forcedRerun = self.forcedRerunKeys.remove(key) != nil
                if !forcedRerun, let store, let result {
                    store.applyHandwritingOCRResult(result, for: key)
                } else if result == nil, !forcedRerun {
                    self.logger.warning("手写识别未生成结果：\(key, privacy: .private)")
                }
                if shouldRerun || forcedRerun,
                   let store,
                   let latest = store.state.notes?[key],
                   let latestInk = latest.inkData,
                   !latestInk.isEmpty,
                   (forcedRerun || Self.needsRecognition(note: latest, inkHash: Self.inkHash(for: latestInk))),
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

    /// 只在本机识别能力比已存结果更新时重识别。不同系统版本的识别引擎版本号不同
    /// （如旧系统为 3、新系统为 3000+），不能用 `!=` 判断，否则旧系统设备会把新系统
    /// 同步来的识别文本重新识别成空结果再同步回去，导致 OCR 标题在两台设备间被反复清空。
    nonisolated private static func needsRecognition(note: UserNote, inkHash: String) -> Bool {
        if note.handwritingOCRText != nil,
           note.handwritingOCRInkHash == inkHash,
           note.handwritingOCRUserCorrected == true {
            return false
        }
        return note.handwritingOCRText == nil
            || note.handwritingOCRInkHash != inkHash
            || (note.handwritingOCRVersion ?? 0) < recognitionVersion
    }

    nonisolated private static func needsRecognition(job: PendingOCRScanJob, inkHash: String) -> Bool {
        if job.hasOCRText, job.storedHash == inkHash, job.userCorrected {
            return false
        }
        return !job.hasOCRText
            || job.storedHash != inkHash
            || (job.storedVersion ?? 0) < recognitionVersion
    }

    /// 从笔记标题、标签、正文短词以及用户纠错词库生成 `customWords` 候选。
    nonisolated static func contextWords(for note: UserNote, userWords: [String]) -> [String] {
        var words: [String] = []
        func append(_ raw: String) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.count <= 24, !words.contains(trimmed) else { return }
            words.append(trimmed)
        }
        func appendTokens(_ raw: String, limit: Int) {
            var added = 0
            for line in raw.components(separatedBy: .newlines) {
                let trimmedLine = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmedLine.isEmpty else { continue }
                if trimmedLine.count <= 24 {
                    append(trimmedLine)
                    added += 1
                }
                let separators = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)
                for part in line.components(separatedBy: separators) {
                    let token = part.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard token.count >= 1, token.count <= 16 else { continue }
                    append(token)
                    added += 1
                    if added >= limit { return }
                }
                if added >= limit { return }
            }
        }

        appendTokens(note.content, limit: 80)
        if let title = note.title {
            appendTokens(title, limit: 20)
        }
        for tag in note.effectiveTags {
            append(tag)
        }
        for word in userWords {
            append(word)
        }
        return Array(words.prefix(200))
    }

    // MARK: - Recognition entry

    nonisolated private static func recognize(
        inkData: Data,
        pageCount: Int,
        customWords: [String],
        baselineLines: [NoteHandwritingLine]? = nil,
        baselineStrokeIDs: [String]? = nil
    ) async -> HandwritingOCRResult? {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            if let result = await recognizeWithStrokeRecognizer(
                inkData: inkData,
                pageCount: pageCount,
                customWords: customWords,
                baselineLines: baselineLines,
                baselineStrokeIDs: baselineStrokeIDs
            ) {
                return result
            }
        }
        #endif
        return recognizeWithVision(
            inkData: inkData,
            pageCount: pageCount,
            customWords: customWords,
            baselineLines: baselineLines
        )
    }

    #if compiler(>=6.4)
    // MARK: - iOS 27+ PencilKit stroke recognition

    @available(iOS 27.0, *)
    nonisolated private static func recognizeWithStrokeRecognizer(
        inkData: Data,
        pageCount: Int,
        customWords: [String],
        baselineLines: [NoteHandwritingLine]?,
        baselineStrokeIDs: [String]?
    ) async -> HandwritingOCRResult? {
        guard let layout = HandwritingImageRenderer.layout(data: inkData, width: renderWidth),
              let drawing = try? PKDrawing(data: inkData),
              !drawing.strokes.isEmpty else {
            return nil
        }

        let preferred = ["ja", "zh-Hans", "zh-Hant", "en"].map { Locale.Language(identifier: $0) }
        let supported = PKStrokeRecognizer.supportedLanguages
        let filtered = preferred.filter { supported.contains($0) }
        let recognizer = PKStrokeRecognizer(preferredLanguages: filtered.isEmpty ? nil : filtered)
        await recognizer.updateDrawing(drawing)

        if let baselineLines,
           !baselineLines.isEmpty,
           let incremental = await recognizeChangedStrokes(
               recognizer: recognizer,
               layout: layout,
               pageCount: pageCount,
               inkData: inkData,
               baselineLines: baselineLines,
               baselineStrokeIDs: baselineStrokeIDs
           ) {
            return incremental
        }

        let rawText = await recognizer.recognizedText() ?? ""
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        let indexable = (await recognizer.indexableContent ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let rawLines = await strokeRecognizerLines(
            recognizer: recognizer,
            layout: layout,
            text: text,
            pageCount: pageCount
        )
        let lines = stabilizeLines(
            newLines: rawLines,
            baselineLines: baselineLines,
            layout: layout,
            pageCount: pageCount
        )
        let stableText = lines.map(\.text).joined(separator: "\n")
        guard !stableText.isEmpty else { return nil }
        // 有稳定基线时，未改动行保留旧文本，全文与索引也必须由稳定后的行重建，
        // 不能继续使用整篇原始识别文本，否则搜索仍会命中抖动结果。
        let hadBaseline = !(baselineLines?.isEmpty ?? true)
        let extraIndexParts = hadBaseline ? [] : indexable.components(separatedBy: .newlines)
        return HandwritingOCRResult(
            text: stableText,
            lines: lines,
            indexText: indexText(from: lines, extraParts: extraIndexParts),
            strokeIDs: drawing.strokes.map(\.id.uuidString).sorted(),
            inkHash: inkHash(for: inkData),
            version: recognitionVersion,
            recognizedAt: Date()
        )
    }

    @available(iOS 27.0, *)
    nonisolated private static func strokeRecognizerLines(
        recognizer: PKStrokeRecognizer,
        layout: HandwritingImageRenderer.Layout,
        text: String,
        pageCount: Int
    ) async -> [NoteHandwritingLine] {
        let safePageCount = max(pageCount, 1)
        let rawLines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var lines: [NoteHandwritingLine] = []
        let signatureIndex = StrokeSignatureIndex(drawing: layout.drawing)

        for lineText in rawLines {
            var results = await recognizer.search(
                lineText,
                fullWordsOnly: false,
                caseMatchingOnly: false
            )
            if results.isEmpty {
                let compact = lineText.replacingOccurrences(of: " ", with: "")
                if compact != lineText {
                    results = await recognizer.search(
                        compact,
                        fullWordsOnly: false,
                        caseMatchingOnly: false
                    )
                }
            }
            guard let first = results.first else { continue }
            let bounds = results.dropFirst().reduce(first.bounds) { $0.union($1.bounds) }
            let matchedStrokeIDs = results.reduce(into: Set<UUID>()) { partial, result in
                partial.formUnion(result.strokes)
            }
            let sortedStrokeIDs = matchedStrokeIDs.map(\.uuidString).sorted()
            let normalizedRect = normalizedRect(forDrawingRect: bounds, layout: layout)
            guard normalizedRect.minX.isFinite, normalizedRect.minY.isFinite,
                  normalizedRect.width.isFinite, normalizedRect.height.isFinite else { continue }
            let page = linePage(forDrawingRect: bounds, layout: layout, pageCount: safePageCount)
            lines.append(NoteHandwritingLine(
                text: lineText,
                page: page,
                x: Double(normalizedRect.minX),
                y: Double(normalizedRect.minY),
                width: Double(max(normalizedRect.width, 0.001)),
                height: Double(max(normalizedRect.height, 0.001)),
                confidence: 1,
                alternatives: nil,
                drawingRect: HandwritingDrawingRect(rect: bounds),
                strokeSignature: strokeSignature(in: bounds, index: signatureIndex),
                strokeIDs: sortedStrokeIDs.isEmpty ? nil : sortedStrokeIDs
            ))
        }

        guard lines.isEmpty else { return lines }
        // 极少数情况下整段文本能识别但按行检索不到笔画位置；保留一个整页行，至少让搜索能命中并定位到页面。
        let pageRect = CGRect(
            x: layout.pageOrigin.x,
            y: layout.pageOrigin.y,
            width: layout.pageWidth,
            height: layout.pageHeight
        )
        return [NoteHandwritingLine(
            text: text,
            page: 1,
            x: 0,
            y: 0,
            width: 1,
            height: 1,
            confidence: 1,
            alternatives: nil,
            drawingRect: HandwritingDrawingRect(rect: pageRect),
            strokeSignature: strokeSignature(in: pageRect, index: signatureIndex),
            strokeIDs: layout.drawing.strokes.map(\.id.uuidString).sorted()
        )]
    }

    /// iOS 27 增量识别：基线中笔画 ID 完整且几何未变的行直接复用旧结果，
    /// 只把新增 / 修改 / 重新进入的笔画交给 `recognizedText(strokeIDs:)`。
    @available(iOS 27.0, *)
    nonisolated private static func recognizeChangedStrokes(
        recognizer: PKStrokeRecognizer,
        layout: HandwritingImageRenderer.Layout,
        pageCount: Int,
        inkData: Data,
        baselineLines: [NoteHandwritingLine],
        baselineStrokeIDs: [String]?
    ) async -> HandwritingOCRResult? {
        guard baselineLines.allSatisfy({ !($0.strokeIDs ?? []).isEmpty }),
              let baselineStrokeIDs,
              !baselineStrokeIDs.isEmpty else { return nil }
        let baselineAllStrokeIDs = Set(baselineStrokeIDs.compactMap { UUID(uuidString: $0) })
        guard baselineAllStrokeIDs.count == baselineStrokeIDs.count else { return nil }
        let currentStrokeIDs = Set(layout.drawing.strokes.map(\.id))
        let signatureIndex = StrokeSignatureIndex(drawing: layout.drawing)
        var stableLines: [NoteHandwritingLine] = []
        var coveredStrokeIDs: Set<UUID> = []
        var changedStrokeIDs: Set<UUID> = []

        for base in baselineLines {
            guard let rawIDs = base.strokeIDs else { continue }
            let ids = Set(rawIDs.compactMap { UUID(uuidString: $0) })
            let canReuse = ids.count == rawIDs.count
                && !ids.isEmpty
                && ids.isSubset(of: currentStrokeIDs)
                && base.drawingRect.map { rect in
                    guard let signature = base.strokeSignature, !signature.isEmpty else { return false }
                    return strokeSignature(in: rect.cgRect, index: signatureIndex) == signature
                } == true
            if canReuse, let rect = base.drawingRect?.cgRect {
                var updated = base
                applyLayout(
                    to: &updated,
                    drawingRect: rect,
                    layout: layout,
                    pageCount: pageCount
                )
                stableLines.append(updated)
                coveredStrokeIDs.formUnion(ids)
            } else {
                // 被修改过的行：其仍然存在的旧笔画要与新增笔画一起重新识别。
                changedStrokeIDs.formUnion(ids.intersection(currentStrokeIDs))
            }
        }

        // 没有可直接复用的行时退回整篇识别，至少能利用候选索引和行定位。
        guard !stableLines.isEmpty else { return nil }

        let uncoveredStrokeIDs = Set(
            currentStrokeIDs.filter { id in
                guard !coveredStrokeIDs.contains(id) else { return false }
                // 基线中未归入任何行的旧笔画保持不变时忽略，避免编辑别处时被当成新文字。
                return !baselineAllStrokeIDs.contains(id) || changedStrokeIDs.contains(id)
            }
        )
        var remainingStrokeIDs = uncoveredStrokeIDs
        var newLines: [NoteHandwritingLine] = []

        if !remainingStrokeIDs.isEmpty {
            let rawText = (await recognizer.recognizedText(strokeIDs: remainingStrokeIDs) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let lineTexts = rawText
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            for lineText in lineTexts {
                guard !remainingStrokeIDs.isEmpty else { break }
                var results = await recognizer.search(
                    lineText,
                    fullWordsOnly: false,
                    caseMatchingOnly: false
                )
                if results.isEmpty {
                    let compact = lineText.replacingOccurrences(of: " ", with: "")
                    if compact != lineText {
                        results = await recognizer.search(
                            compact,
                            fullWordsOnly: false,
                            caseMatchingOnly: false
                        )
                    }
                }
                // 只接受仍属于本次新识别笔画的命中，避免把未改动行或已分配行算进来。
                results = results.filter { !$0.strokes.isDisjoint(with: remainingStrokeIDs) }
                guard let anchor = results.first else {
                    // 局部识别找不到行框时直接整篇识别，保证文字与位置完整。
                    return nil
                }
                // 相同文字出现多行时，只消费与首个命中处于同一水平行、尚未分配的结果。
                let tolerance = max(min(anchor.bounds.height, 40) * 0.6, 12)
                let lineResults = results.filter {
                    abs($0.bounds.midY - anchor.bounds.midY) <= tolerance
                }
                let bounds = lineResults.dropFirst().reduce(anchor.bounds) { $0.union($1.bounds) }
                let matched = lineResults.reduce(into: Set<UUID>()) { partial, result in
                    partial.formUnion(result.strokes)
                }.intersection(remainingStrokeIDs)
                guard !matched.isEmpty else { return nil }
                remainingStrokeIDs.subtract(matched)
                let lineStrokeIDs = matched.map(\.uuidString).sorted()
                let normalized = normalizedRect(forDrawingRect: bounds, layout: layout)
                guard normalized.minX.isFinite, normalized.minY.isFinite,
                      normalized.width.isFinite, normalized.height.isFinite else {
                    return nil
                }
                newLines.append(NoteHandwritingLine(
                    text: lineText,
                    page: linePage(forDrawingRect: bounds, layout: layout, pageCount: max(pageCount, 1)),
                    x: Double(normalized.minX),
                    y: Double(normalized.minY),
                    width: Double(max(normalized.width, 0.001)),
                    height: Double(max(normalized.height, 0.001)),
                    confidence: 1,
                    alternatives: nil,
                    drawingRect: HandwritingDrawingRect(rect: bounds),
                    strokeSignature: strokeSignature(in: bounds, index: signatureIndex),
                    strokeIDs: lineStrokeIDs.isEmpty ? nil : lineStrokeIDs
                ))
            }
            // 仍有未归属的新笔画而文本行已消费完时，退回整篇识别避免丢字或重叠框。
            if !remainingStrokeIDs.isEmpty { return nil }
        }

        let lines = sortedDrawingLines(stableLines + newLines)
        let text = lines.map(\.text).joined(separator: "\n")
        guard !text.isEmpty else { return nil }
        let indexText = indexText(from: lines)
        return HandwritingOCRResult(
            text: text,
            lines: lines,
            indexText: indexText,
            strokeIDs: currentStrokeIDs.map(\.uuidString).sorted(),
            inkHash: inkHash(for: inkData),
            version: recognitionVersion,
            recognizedAt: Date()
        )
    }
    #endif

    nonisolated private static func applyLayout(
        to line: inout NoteHandwritingLine,
        drawingRect: CGRect,
        layout: HandwritingImageRenderer.Layout,
        pageCount: Int
    ) {
        let normalized = normalizedRect(forDrawingRect: drawingRect, layout: layout)
        line.x = Double(normalized.minX)
        line.y = Double(normalized.minY)
        line.width = Double(max(normalized.width, 0.001))
        line.height = Double(max(normalized.height, 0.001))
        line.page = linePage(forDrawingRect: drawingRect, layout: layout, pageCount: max(pageCount, 1))
    }

    nonisolated private static func sortedDrawingLines(
        _ lines: [NoteHandwritingLine]
    ) -> [NoteHandwritingLine] {
        lines.sorted { a, b in
            if let ar = a.drawingRect?.cgRect, let br = b.drawingRect?.cgRect {
                if abs(ar.midY - br.midY) > 6 { return ar.midY < br.midY }
                return ar.midX < br.midX
            }
            if abs(a.y - b.y) > 0.005 { return a.y < b.y }
            return a.x < b.x
        }
    }

    nonisolated private static func indexText(
        from lines: [NoteHandwritingLine],
        extraParts: [String] = []
    ) -> String? {
        var uniqueIndexParts: [String] = []
        var seen: Set<String> = []
        func appendParts(_ parts: [String]) {
            for part in parts {
                let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let key = normalizedForOverlap(trimmed)
                guard seen.insert(key).inserted else { continue }
                uniqueIndexParts.append(trimmed)
            }
        }
        for line in lines {
            appendParts([line.text] + (line.alternatives ?? []))
        }
        appendParts(extraParts)
        return uniqueIndexParts.isEmpty ? nil : uniqueIndexParts.joined(separator: "\n")
    }

    // MARK: - iOS 17–26 Vision multi-language recognition

    private enum OCRLanguage: String, CaseIterable, Sendable {
        case japanese
        case chinese
        case english
    }

    private struct OCRPass {
        let language: OCRLanguage
        let languages: [String]
        let usesLanguageCorrection: Bool
        let customWords: [String]
    }

    private struct OCRPassCandidate: Sendable {
        let language: OCRLanguage
        let text: String
        let confidence: Float
        /// 同一语言请求返回的其它 topCandidates（已去掉主候选）。
        let alternatives: [String]
    }

    private struct OCRPassObservation: Sendable {
        let language: OCRLanguage
        let candidates: [OCRPassCandidate]
        let boundingBox: CGRect
    }

    private struct OCRLineGroup {
        var globalRect: CGRect
        var candidates: [OCRPassCandidate]
    }

    nonisolated private static func recognizeWithVision(
        inkData: Data,
        pageCount: Int,
        customWords: [String],
        baselineLines: [NoteHandwritingLine]?
    ) -> HandwritingOCRResult? {
        guard let layout = HandwritingImageRenderer.layout(data: inkData, width: renderWidth) else {
            return nil
        }
        let totalHeight = layout.totalDisplayHeight
        guard totalHeight.isFinite, totalHeight > 1 else { return nil }

        let safePageCount = max(pageCount, 1)
        var groups: [OCRLineGroup] = []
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

            let observations = recognizeLines(in: image, customWords: customWords)
            for observation in observations {
                guard !observation.candidates.isEmpty else { continue }
                let box = observation.boundingBox
                let globalRect = CGRect(
                    x: box.minX * renderWidth,
                    y: yStart + (1 - box.maxY) * height,
                    width: box.width * renderWidth,
                    height: box.height * height
                )
                let topText = observation.candidates[0].text
                let normalizedText = normalizedForOverlap(topText)
                if let index = groups.firstIndex(where: { existing in
                    let overlap = intersectionOverUnion(existing.globalRect, globalRect)
                    if overlap > 0.5 { return true }
                    guard !normalizedText.isEmpty else { return false }
                    let sameLanguageText = existing.candidates.contains {
                        $0.language == observation.language
                            && normalizedForOverlap($0.text) == normalizedText
                    }
                    guard sameLanguageText else { return false }
                    let dx = abs(existing.globalRect.midX - globalRect.midX)
                    let dy = abs(existing.globalRect.midY - globalRect.midY)
                    return dx < renderWidth * 0.015 && dy < chunkOverlap * 0.75
                }) {
                    merge(observation.candidates, into: &groups[index])
                } else {
                    groups.append(OCRLineGroup(globalRect: globalRect, candidates: observation.candidates))
                }
            }
            yStart += chunkHeight
        }

        groups.sort { a, b in
            if abs(a.globalRect.midY - b.globalRect.midY) > 6 {
                return a.globalRect.midY < b.globalRect.midY
            }
            return a.globalRect.midX < b.globalRect.midX
        }

        var rawLines: [NoteHandwritingLine] = []
        let signatureIndex = StrokeSignatureIndex(drawing: layout.drawing)
        for group in groups {
            let prepared = prepareLine(from: group, contextWords: customWords)
            guard let line = prepared.line else { continue }
            let drawingRect = drawingRect(forDisplayRect: group.globalRect, layout: layout)
            let normalizedRect = normalizedRect(forDrawingRect: drawingRect, layout: layout)
            let page = linePage(forDrawingRect: drawingRect, layout: layout, pageCount: safePageCount)
            rawLines.append(NoteHandwritingLine(
                text: line.text,
                page: page,
                x: Double(normalizedRect.minX),
                y: Double(normalizedRect.minY),
                width: Double(normalizedRect.width),
                height: Double(normalizedRect.height),
                confidence: line.confidence,
                alternatives: prepared.alternatives.isEmpty ? nil : prepared.alternatives,
                drawingRect: HandwritingDrawingRect(rect: drawingRect),
                strokeSignature: strokeSignature(in: drawingRect, index: signatureIndex)
            ))
        }

        let lines = stabilizeLines(
            newLines: rawLines,
            baselineLines: baselineLines,
            layout: layout,
            pageCount: safePageCount
        )
        let text = lines.map(\.text).joined(separator: "\n")
        var indexParts: [String] = []
        for line in lines {
            indexParts.append(line.text)
            indexParts.append(contentsOf: line.alternatives ?? [])
        }
        var uniqueIndexParts: [String] = []
        var seenIndex: Set<String> = []
        for part in indexParts {
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = normalizedForOverlap(trimmed)
            guard seenIndex.insert(key).inserted else { continue }
            uniqueIndexParts.append(trimmed)
        }
        let indexText = uniqueIndexParts.joined(separator: "\n")
        return HandwritingOCRResult(
            text: text,
            lines: lines,
            indexText: indexText.isEmpty ? nil : indexText,
            inkHash: inkHash(for: inkData),
            version: recognitionVersion,
            recognizedAt: Date()
        )
    }

    nonisolated private static func drawingRect(
        forDisplayRect rect: CGRect,
        layout: HandwritingImageRenderer.Layout
    ) -> CGRect {
        let scale = max(layout.displayScale, 0.01)
        return CGRect(
            x: layout.pageOrigin.x + rect.minX / scale,
            y: layout.pageOrigin.y + rect.minY / scale,
            width: rect.width / scale,
            height: rect.height / scale
        )
    }

    nonisolated private static func normalizedRect(
        forDrawingRect rect: CGRect,
        layout: HandwritingImageRenderer.Layout
    ) -> CGRect {
        guard layout.pageWidth > 0, layout.pageHeight > 0 else { return .zero }
        return CGRect(
            x: (rect.minX - layout.pageOrigin.x) / layout.pageWidth,
            y: (rect.minY - layout.pageOrigin.y) / layout.pageHeight,
            width: rect.width / layout.pageWidth,
            height: rect.height / layout.pageHeight
        )
    }

    nonisolated private static func linePage(
        forDrawingRect rect: CGRect,
        layout: HandwritingImageRenderer.Layout,
        pageCount: Int
    ) -> Int {
        let safePageCount = max(pageCount, 1)
        let normalizedMidY = (rect.midY - layout.pageOrigin.y) / max(layout.pageHeight, 1)
        return min(max(Int(normalizedMidY * CGFloat(safePageCount)) + 1, 1), safePageCount)
    }

    /// 整篇墨迹重新识别后，用编辑前的旧结果稳定未改动区域：
    /// 某行的笔画几何指纹没有变化时保留旧文本与候选，只用新结果替换真正被修改过的行。
    nonisolated private static func stabilizeLines(
        newLines: [NoteHandwritingLine],
        baselineLines: [NoteHandwritingLine]?,
        layout: HandwritingImageRenderer.Layout,
        pageCount: Int
    ) -> [NoteHandwritingLine] {
        guard let baselineLines, !baselineLines.isEmpty else { return newLines }
        let safePageCount = max(pageCount, 1)
        let signatureIndex = StrokeSignatureIndex(drawing: layout.drawing)
        var preserved: [NoteHandwritingLine] = []
        var preservedRects: [CGRect] = []

        for base in baselineLines {
            guard let drawingRect = base.drawingRect?.cgRect,
                  let signature = base.strokeSignature,
                  !signature.isEmpty else { continue }
            let currentSignature = strokeSignature(in: drawingRect, index: signatureIndex)
            guard currentSignature == signature else { continue }
            var updated = base
            let normalized = normalizedRect(forDrawingRect: drawingRect, layout: layout)
            updated.x = Double(normalized.minX)
            updated.y = Double(normalized.minY)
            updated.width = Double(max(normalized.width, 0.001))
            updated.height = Double(max(normalized.height, 0.001))
            updated.page = linePage(forDrawingRect: drawingRect, layout: layout, pageCount: safePageCount)
            preserved.append(updated)
            preservedRects.append(drawingRect)
        }

        guard !preserved.isEmpty else { return newLines }

        let keptNewLines = newLines.filter { line in
            guard let rect = line.drawingRect?.cgRect else { return true }
            let rectArea = max(rect.width * rect.height, 1)
            return !preservedRects.contains { preservedRect in
                let intersection = rect.intersection(preservedRect)
                guard !intersection.isNull, !intersection.isEmpty else { return false }
                let overlapArea = intersection.width * intersection.height
                let preservedArea = max(preservedRect.width * preservedRect.height, 1)
                let smallerArea = min(rectArea, preservedArea)
                let overlapRatio = smallerArea > 0 ? overlapArea / smallerArea : 0
                let areaRatio = max(rectArea, preservedArea) / max(min(rectArea, preservedArea), 1)
                // 新行与保留行基本重合时丢弃新行；如果新行跨了多行（面积大很多），保留新行以免丢失改动行的文字。
                return overlapRatio > 0.55 && areaRatio < 1.8
            }
        }

        var merged = keptNewLines + preserved
        merged.sort { a, b in
            if let ar = a.drawingRect?.cgRect, let br = b.drawingRect?.cgRect {
                if abs(ar.midY - br.midY) > 6 { return ar.midY < br.midY }
                return ar.midX < br.midX
            }
            if abs(a.y - b.y) > 0.005 { return a.y < b.y }
            return a.x < b.x
        }
        return merged
    }

    /// 一次识别过程中复用的笔画索引：预取 `renderBounds`，避免每个 OCR 行重复遍历整篇绘图。
    private struct StrokeSignatureIndex {
        struct Entry {
            let stroke: PKStroke
            let bounds: CGRect
        }

        let entries: [Entry]

        init(drawing: PKDrawing) {
            entries = drawing.strokes.compactMap { stroke in
                let bounds = stroke.renderBounds
                guard bounds.width.isFinite, bounds.height.isFinite,
                      !bounds.isEmpty, !bounds.isNull else { return nil }
                return Entry(stroke: stroke, bounds: bounds)
            }
        }
    }

    /// 对行框内每条笔画的点坐标、可见范围、蒙版与擦除区间采样后做 SHA256；
    /// 未改动区域重新计算得到完全相同的指纹，局部擦除或增删笔画会稳定改变指纹。
    nonisolated private static func strokeSignature(in rect: CGRect, index: StrokeSignatureIndex) -> String {
        guard rect.width > 0, rect.height > 0 else { return "" }
        let expanded = rect.insetBy(
            dx: -max(rect.width * 0.03, 2),
            dy: -max(rect.height * 0.06, 2)
        )
        // 使用相交而非中心点判断，避免跨行或贴近行边缘的笔画被漏掉。
        let strokes = index.entries.filter { entry in
            expanded.intersects(entry.bounds)
        }.sorted { lhs, rhs in
            let l = lhs.bounds
            let r = rhs.bounds
            let lMinX = quantized(l.minX)
            let rMinX = quantized(r.minX)
            if lMinX != rMinX { return lMinX < rMinX }
            let lMinY = quantized(l.minY)
            let rMinY = quantized(r.minY)
            if lMinY != rMinY { return lMinY < rMinY }
            let lMaxX = quantized(l.maxX)
            let rMaxX = quantized(r.maxX)
            if lMaxX != rMaxX { return lMaxX < rMaxX }
            let lMaxY = quantized(l.maxY)
            let rMaxY = quantized(r.maxY)
            if lMaxY != rMaxY { return lMaxY < rMaxY }
            let lCount = lhs.stroke.path.count
            let rCount = rhs.stroke.path.count
            if lCount != rCount { return lCount < rCount }
            let lMask = lhs.stroke.mask
            let rMask = rhs.stroke.mask
            if (lMask == nil) != (rMask == nil) { return lMask == nil }
            return quantized(lMask?.bounds.minX ?? 0) < quantized(rMask?.bounds.minX ?? 0)
        }

        var hasher = SHA256()
        hasher.update(data: Data("\(strokes.count)|".utf8))
        for entry in strokes {
            let stroke = entry.stroke
            let bounds = entry.bounds
            let transform = stroke.transform
            let path = stroke.path
            let mask = stroke.mask
            let maskHeader: String
            if let maskBounds = mask?.bounds, let mask, !mask.isEmpty {
                let ranges = stroke.maskedPathRanges.map {
                    "\(quantized($0.lowerBound))-\(quantized($0.upperBound))"
                }.joined(separator: ",")
                maskHeader = "\(quantized(maskBounds.minX)),\(quantized(maskBounds.minY)),\(quantized(maskBounds.maxX)),\(quantized(maskBounds.maxY))|\(ranges)"
            } else {
                maskHeader = "-"
            }
            let header = "\(quantized(bounds.minX)),\(quantized(bounds.minY)),\(quantized(bounds.maxX)),\(quantized(bounds.maxY))|\(quantized(transform.a)),\(quantized(transform.b)),\(quantized(transform.c)),\(quantized(transform.d)),\(quantized(transform.tx)),\(quantized(transform.ty))|\(path.count)|\(maskHeader)|"
            hasher.update(data: Data(header.utf8))
            guard !path.isEmpty else { continue }
            let count = path.count
            let step = max(count / 32, 1)
            var index = 0
            while index < count {
                let point = path[index].location
                let x = quantized(point.x * transform.a + point.y * transform.c + transform.tx)
                let y = quantized(point.x * transform.b + point.y * transform.d + transform.ty)
                hasher.update(data: Data("\(x),\(y);".utf8))
                index += step
            }
            let last = path[count - 1].location
            let lx = quantized(last.x * transform.a + last.y * transform.c + transform.tx)
            let ly = quantized(last.x * transform.b + last.y * transform.d + transform.ty)
            hasher.update(data: Data("\(lx),\(ly)|".utf8))
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    nonisolated private static func quantized(_ value: CGFloat) -> Int {
        guard value.isFinite else { return 0 }
        return Int((value * 100).rounded())
    }

    nonisolated private static func merge(_ incoming: [OCRPassCandidate], into group: inout OCRLineGroup) {
        for candidate in incoming {
            if let existingIndex = group.candidates.firstIndex(where: {
                $0.language == candidate.language && $0.text == candidate.text
            }) {
                if candidate.confidence > group.candidates[existingIndex].confidence {
                    group.candidates[existingIndex] = candidate
                }
            } else {
                group.candidates.append(candidate)
            }
        }
    }

    private struct PreparedLine {
        let text: String
        let confidence: Float
        let alternatives: [String]
    }

    /// 多语言候选用同一套规则融合：含假名优先日文，纯拉丁优先英文，纯汉字按置信度并略偏向日文；
    /// 其它语言 / 引擎候选保留为 alternatives 供搜索与手动纠错。
    nonisolated private static func prepareLine(
        from group: OCRLineGroup,
        contextWords: [String]
    ) -> (line: PreparedLine?, alternatives: [String]) {
        let contextKeys = contextWords
            .map { normalizedForOverlap($0) }
            .filter { $0.count >= 2 }
        let sorted = group.candidates.sorted {
            candidateScore($0, contextKeys: contextKeys) > candidateScore($1, contextKeys: contextKeys)
        }
        guard let primary = sorted.first else { return (nil, []) }
        var alternatives: [String] = []
        var seen: Set<String> = [normalizedForOverlap(primary.text)]
        for candidate in sorted {
            let pool = [candidate.text] + candidate.alternatives
            for raw in pool {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let key = normalizedForOverlap(trimmed)
                guard !key.isEmpty, seen.insert(key).inserted else { continue }
                alternatives.append(trimmed)
                if alternatives.count >= 8 { break }
            }
            if alternatives.count >= 8 { break }
        }
        return (PreparedLine(
            text: primary.text,
            confidence: primary.confidence,
            alternatives: alternatives
        ), alternatives)
    }

    nonisolated private static func candidateScore(
        _ candidate: OCRPassCandidate,
        contextKeys: [String]
    ) -> Float {
        let normalized = normalizedForOverlap(candidate.text)
        var score = candidate.confidence
        if contextKeys.contains(where: { normalized.contains($0) }) {
            score += 0.05
        }
        if containsKana(candidate.text) {
            score += 0.20
        } else if containsHan(candidate.text) {
            switch candidate.language {
            case .japanese: score += 0.008
            case .chinese: score += 0.004
            case .english: break
            }
        } else if isLatinText(candidate.text) {
            if candidate.language == .english { score += 0.02 }
        }
        return score
    }

    nonisolated private static func recognizeLines(
        in image: UIImage,
        customWords: [String]
    ) -> [OCRPassObservation] {
        guard let cgImage = image.cgImage else { return [] }

        let passes: [OCRPass] = [
            OCRPass(
                language: .japanese,
                languages: ["ja-JP"],
                usesLanguageCorrection: true,
                customWords: customWordsForPass(.japanese, from: customWords)
            ),
            OCRPass(
                language: .chinese,
                languages: ["zh-Hans", "zh-Hant"],
                usesLanguageCorrection: false,
                customWords: []
            ),
            OCRPass(
                language: .english,
                languages: ["en-US"],
                usesLanguageCorrection: true,
                customWords: customWordsForPass(.english, from: customWords)
            )
        ]

        let requests = passes.map { pass -> VNRecognizeTextRequest in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = pass.languages
            request.usesLanguageCorrection = pass.usesLanguageCorrection
            if pass.usesLanguageCorrection && !pass.customWords.isEmpty {
                request.customWords = pass.customWords
            }
            request.minimumTextHeight = 0.008
            request.automaticallyDetectsLanguage = false
            return request
        }

        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        do {
            try handler.perform(requests)
        } catch {
            return []
        }

        var observations: [OCRPassObservation] = []
        for (pass, request) in zip(passes, requests) {
            for observation in request.results ?? [] {
                let rawCandidates = observation.topCandidates(3)
                var candidates: [OCRPassCandidate] = []
                var seen: Set<String> = []
                for candidate in rawCandidates {
                    let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty, seen.insert(text).inserted else { continue }
                    candidates.append(OCRPassCandidate(
                        language: pass.language,
                        text: text,
                        confidence: candidate.confidence,
                        alternatives: []
                    ))
                }
                guard !candidates.isEmpty else { continue }
                let primary = candidates[0]
                let alternatives = candidates.dropFirst().map(\.text)
                observations.append(OCRPassObservation(
                    language: pass.language,
                    candidates: [OCRPassCandidate(
                        language: primary.language,
                        text: primary.text,
                        confidence: primary.confidence,
                        alternatives: alternatives
                    )],
                    boundingBox: observation.boundingBox
                ))
            }
        }
        return observations
    }

    nonisolated private static func customWordsForPass(_ language: OCRLanguage, from words: [String]) -> [String] {
        switch language {
        case .japanese:
            return Array(words.filter { containsKana($0) || containsHan($0) }.prefix(200))
        case .chinese:
            // Vision 目前不支持中文语言修正与 customWords，独立中文请求只启用候选融合。
            return []
        case .english:
            return Array(words.filter { isLatinText($0) }.prefix(200))
        }
    }

    nonisolated private static func containsKana(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x3040...0x309F).contains(scalar.value)
                || (0x30A0...0x30FF).contains(scalar.value)
                || (0x31F0...0x31FF).contains(scalar.value)
                || (0xFF66...0xFF9F).contains(scalar.value)
        }
    }

    nonisolated private static func containsHan(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
                || (0x3400...0x4DBF).contains(scalar.value)
                || (0xF900...0xFAFF).contains(scalar.value)
        }
    }

    nonisolated private static func isLatinText(_ text: String) -> Bool {
        let hasLatin = text.unicodeScalars.contains { scalar in
            (0x41...0x5A).contains(scalar.value) || (0x61...0x7A).contains(scalar.value)
        }
        return hasLatin && !containsHan(text) && !containsKana(text)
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

/// 用户手动纠正过的词，保存在本机 UserDefaults，用于后续 Vision 的 `customWords`。
/// 该词库只是一条纠错提示，不参与同步，也不会修改已有笔记的原文。
enum HandwritingUserLexicon {
    nonisolated private static let storageKey = "handwritingOCR.customWords"
    nonisolated private static let maxCount = 200

    nonisolated static func words() -> [String] {
        UserDefaults.standard.stringArray(forKey: storageKey) ?? []
    }

    nonisolated static func add(_ raw: String) {
        let word = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty, word.count <= 32 else { return }
        var list = words()
        guard !list.contains(word) else { return }
        list.append(word)
        if list.count > maxCount {
            list.removeFirst(list.count - maxCount)
        }
        UserDefaults.standard.set(list, forKey: storageKey)
    }
}

/// 后台扫描快照，仅携带判断是否需要识别所需的字段。
private struct PendingOCRScanJob: Sendable {
    let key: String
    let ink: Data
    let storedHash: String?
    let storedVersion: Int?
    let hasOCRText: Bool
    let userCorrected: Bool
}

/// 按搜索关键词筛选手写识别行：优先返回同时包含全部关键词的行；多词跨行时退回包含任一关键词的行。
/// 除精确匹配外还支持候选文本与轻量编辑距离模糊匹配，单字查询不做模糊以免噪声过大。
enum HandwritingOCRSearch {
    nonisolated static func matchingLines(
        in lines: [NoteHandwritingLine],
        query: String
    ) -> [NoteHandwritingLine] {
        let tokens = SearchIndex.tokens(from: query)
        guard !tokens.isEmpty, !lines.isEmpty else { return [] }
        let normalized = lines.map { line -> (NoteHandwritingLine, [String]) in
            var texts: [String] = []
            func append(_ raw: String) {
                let value = SearchTextNormalizer.normalize(raw)
                guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      !texts.contains(value) else { return }
                texts.append(value)
            }
            append(line.text)
            for alternative in line.alternatives ?? [] {
                append(alternative)
            }
            return (line, texts)
        }
        let strong = normalized
            .filter { _, texts in
                tokens.allSatisfy { token in
                    texts.contains { $0.contains(token) }
                }
            }
            .map { $0.0 }
        if !strong.isEmpty { return strong }
        return normalized
            .filter { _, texts in
                tokens.contains { token in
                    texts.contains { fuzzyContains(token, in: $0) }
                }
            }
            .map { $0.0 }
    }

    /// 列表 / 全局搜索使用：在合并后的手写文本中匹配全部 token，先精确、再模糊。
    nonisolated static func matchesText(_ text: String, tokens: [String]) -> Bool {
        guard !tokens.isEmpty else { return false }
        let normalized = SearchTextNormalizer.normalize(text)
        guard !normalized.isEmpty else { return false }
        if tokens.allSatisfy({ normalized.contains($0) }) { return true }
        return tokens.allSatisfy { fuzzyContains($0, in: normalized) }
    }

    nonisolated static func fuzzyContains(_ token: String, in text: String) -> Bool {
        guard !token.isEmpty, !text.isEmpty else { return false }
        if text.contains(token) { return true }
        let tokenChars = Array(token)
        guard tokenChars.count >= 2 else { return false }
        let threshold = fuzzyThreshold(for: tokenChars.count)
        guard threshold > 0 else { return false }
        // 按空白切成行 / 词附近的小片段，避免对整篇超长 OCR 文本逐个窗口计算编辑距离。
        let segments = text.split(whereSeparator: { $0.isWhitespace })
        for segment in segments {
            let chars = Array(segment)
            guard chars.count >= tokenChars.count - 1 else { continue }
            if editDistance(tokenChars, chars) <= threshold { return true }
            let minWindow = max(1, tokenChars.count - 1)
            let maxWindow = min(chars.count, tokenChars.count + 1)
            guard minWindow <= maxWindow else { continue }
            for windowLength in minWindow...maxWindow {
                guard windowLength <= chars.count else { continue }
                for start in 0...(chars.count - windowLength) {
                    let window = Array(chars[start..<(start + windowLength)])
                    if editDistance(tokenChars, window) <= threshold { return true }
                }
            }
        }
        return false
    }

    nonisolated private static func fuzzyThreshold(for count: Int) -> Int {
        switch count {
        case 0...2: return 0
        case 3...5: return 1
        default: return 2
        }
    }

    /// Levenshtein 编辑距离；只在较短的行 / 查询窗口上调用。
    nonisolated private static func editDistance(_ lhs: [Character], _ rhs: [Character]) -> Int {
        if lhs.isEmpty { return rhs.count }
        if rhs.isEmpty { return lhs.count }
        var previous = Array(0...rhs.count)
        var current = Array(repeating: 0, count: rhs.count + 1)
        for (i, left) in lhs.enumerated() {
            current[0] = i + 1
            for (j, right) in rhs.enumerated() {
                let cost = left == right ? 0 : 1
                current[j + 1] = min(
                    previous[j + 1] + 1,
                    current[j] + 1,
                    previous[j] + cost
                )
            }
            swap(&previous, &current)
        }
        return previous[rhs.count]
    }
}