import Foundation
import SwiftUI
import UIKit

enum ReaderFontStyle: String, CaseIterable, Identifiable, Sendable {
    case system
    case serif
    case rounded
    case monospaced

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system:
            return "系统字体"
        case .serif:
            return "衬线字体"
        case .rounded:
            return "圆体"
        case .monospaced:
            return "等宽字体"
        }
    }

    func uiFont(size: CGFloat) -> UIFont {
        switch self {
        case .system:
            .systemFont(ofSize: size)
        case .serif:
            UIFont(name: "Georgia", size: size) ?? .systemFont(ofSize: size)
        case .rounded:
            UIFont(name: "AvenirNext-Regular", size: size) ?? .systemFont(ofSize: size)
        case .monospaced:
            .monospacedSystemFont(ofSize: size, weight: .regular)
        }
    }

}

enum ReaderTheme: String, CaseIterable, Identifiable {
    case paper
    case sepia
    case sage
    case blue
    case rose
    case dark
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .paper:
            return "白纸"
        case .sepia:
            return "暖黄"
        case .sage:
            return "浅绿"
        case .blue:
            return "浅蓝"
        case .rose:
            return "浅粉"
        case .dark:
            return "夜间"
        case .custom:
            return "自定义"
        }
    }

    var backgroundHex: String {
        switch self {
        case .paper, .custom: "#FBFAF7"
        case .sepia: "#F3ECD9"
        case .sage: "#E9EFE5"
        case .blue: "#E7EEF4"
        case .rose: "#F3E8E5"
        case .dark: "#191919"
        }
    }
}

enum ReaderTurnStyle: String, CaseIterable, Identifiable {
    case pageCurl
    case cover
    case slide
    case vertical
    case none

    var isContinuousReading: Bool { self == .vertical }

    func animation(isForward: Bool, reduceMotion: Bool) -> ReaderTurnAnimation {
        let direction: ReaderPageTurnDirection = isForward ? .forward : .backward
        guard !reduceMotion else {
            return ReaderTurnAnimation(kind: .none, direction: direction, duration: 0)
        }
        switch self {
        case .pageCurl:
            return ReaderTurnAnimation(kind: .pageCurl, direction: direction, duration: 0.46)
        case .cover:
            return ReaderTurnAnimation(kind: .cover, direction: direction, duration: 0.34)
        case .slide:
            return ReaderTurnAnimation(kind: .slide, direction: direction, duration: 0.28)
        case .vertical, .none:
            return ReaderTurnAnimation(kind: .none, direction: direction, duration: 0)
        }
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pageCurl:
            return "仿真"
        case .cover:
            return "覆盖"
        case .slide:
            return "平移"
        case .vertical:
            return "上下"
        case .none:
            return "无动画"
        }
    }
}

enum ReaderPageAxis: Equatable, Sendable {
    case horizontal
    case vertical

}

enum ReaderPageTurnDirection: Equatable, Sendable {
    case forward
    case backward
}

enum ReaderTurnAnimationKind: Equatable, Sendable {
    case pageCurl
    case cover
    case slide
    case none
}

struct ReaderTurnAnimation: Equatable, Sendable {
    let kind: ReaderTurnAnimationKind
    let direction: ReaderPageTurnDirection
    let duration: TimeInterval
}

struct ReaderColorComponents: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double
    let alpha: Double

    init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    init(color: Color) {
        let components = UIColor(color).resolvedColor(with: .current)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        if components.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
            self.init(red: Double(red), green: Double(green), blue: Double(blue), alpha: Double(alpha))
        } else {
            self.init(red: 0.16, green: 0.15, blue: 0.13)
        }
    }
}

struct ReaderPaginationConfiguration: Sendable {
    let chapter: Int
    let width: Double
    let height: Double
    let fontStyle: ReaderFontStyle
    let fontSize: Double
    let textColor: ReaderColorComponents
    let lineSpacing: Double
    let paragraphSpacing: Double
}

struct ReaderPaginationInput: Sendable {
    let paragraphs: [String]
    let configuration: ReaderPaginationConfiguration
}

struct ReaderPaginationPage: Identifiable, Equatable, Sendable {
    let id: Int
    let position: ReadingPosition
    let utf16Range: Range<Int>
    let text: String
}

struct PaginationResult: Sendable {
    let generation: Int
    let paragraphs: [String]
    let pages: [ReaderPaginationPage]
    let error: String?
}

struct ReaderChapterLoadResult: Sendable {
    let paragraphs: [String]?
    let error: String?
}

struct BookSearchResult: Identifiable, Equatable, Sendable {
    let id: String
    let position: ReadingPosition
    let chapterTitle: String
    let excerpt: String
    let matchLength: Int

    func snippet(contextLength: Int = 36) -> BookSearchSnippet {
        let source = excerpt as NSString
        let boundedStart = min(max(position.offset, 0), source.length)
        let boundedLength = min(max(matchLength, 0), source.length - boundedStart)
        guard boundedLength > 0 else {
            return BookSearchSnippet(text: excerpt, matchRange: 0..<0)
        }

        let match = source.rangeOfComposedCharacterSequences(
            for: NSRange(location: boundedStart, length: boundedLength)
        )
        let context = max(contextLength, 0)
        let proposedStart = max(match.location - context, 0)
        let proposedEnd = min(NSMaxRange(match) + context, source.length)
        let snippetRange = source.rangeOfComposedCharacterSequences(
            for: NSRange(location: proposedStart, length: proposedEnd - proposedStart)
        )
        let prefix = snippetRange.location > 0 ? "…" : ""
        let suffix = NSMaxRange(snippetRange) < source.length ? "…" : ""
        let text = prefix + source.substring(with: snippetRange) + suffix
        let matchStart = prefix.utf16.count + match.location - snippetRange.location
        return BookSearchSnippet(
            text: text,
            matchRange: matchStart..<(matchStart + match.length)
        )
    }
}

struct BookSearchSnippet: Equatable, Sendable {
    let text: String
    let matchRange: Range<Int>
}

struct BookSearchBatch: Sendable {
    let results: [BookSearchResult]
    let error: String?
}

struct BookSearchInput: Sendable {
    let query: String
    let bookID: UUID
    let chapterTitles: [String]

    func matches(query currentQuery: String) -> Bool {
        query == currentQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct ReaderSearchHighlight: Equatable, Sendable {
    let position: ReadingPosition
    let length: Int

    func range(in paragraphs: [String], visibleRange: Range<Int>) -> NSRange? {
        guard length > 0 else { return nil }
        let start = ReaderTextPositionMap.utf16Offset(for: position, paragraphs: paragraphs)
        let documentLength = (ReaderTextPositionMap.documentText(paragraphs: paragraphs) as NSString).length
        let boundedStart = min(max(start, 0), documentLength)
        let matchRange = boundedStart..<min(boundedStart + length, documentLength)
        let lowerBound = max(matchRange.lowerBound, visibleRange.lowerBound)
        let upperBound = min(matchRange.upperBound, visibleRange.upperBound)
        guard upperBound > lowerBound else { return nil }
        return NSRange(location: lowerBound - visibleRange.lowerBound, length: upperBound - lowerBound)
    }
}

struct ReaderSearchReturnState: Equatable {
    private(set) var returnPosition: ReadingPosition?

    mutating func beginSearch(from position: ReadingPosition) {
        if returnPosition == nil {
            returnPosition = position
        }
    }

    mutating func takeReturnPosition() -> ReadingPosition? {
        defer { returnPosition = nil }
        return returnPosition
    }
}

enum ReaderTextPositionMap {
    static func documentText(paragraphs: [String]) -> String {
        paragraphs.joined(separator: "\n")
    }

    static func utf16Offset(for position: ReadingPosition, paragraphs: [String]) -> Int {
        let boundedParagraph = min(max(position.paragraph, 0), max(paragraphs.count - 1, 0))
        let preceding = paragraphs.prefix(boundedParagraph)
            .reduce(0) { $0 + ($1 as NSString).length + 1 }
        let currentLength = paragraphs[safe: boundedParagraph].map { ($0 as NSString).length } ?? 0
        return preceding + min(max(position.offset, 0), currentLength)
    }

    static func position(forUTF16Offset offset: Int, paragraphs: [String], chapter: Int) -> ReadingPosition {
        guard !paragraphs.isEmpty else { return ReadingPosition(chapter: chapter) }
        var remaining = max(offset, 0)
        for (index, paragraph) in paragraphs.enumerated() {
            let length = (paragraph as NSString).length
            if remaining <= length {
                return ReadingPosition(chapter: chapter, paragraph: index, offset: remaining)
            }
            if index < paragraphs.count - 1, remaining == length + 1 {
                return ReadingPosition(chapter: chapter, paragraph: index + 1, offset: 0)
            }
            if index == paragraphs.count - 1 {
                return ReadingPosition(chapter: chapter, paragraph: index, offset: length)
            }
            remaining -= length + 1
        }
        return ReadingPosition(chapter: chapter, paragraph: paragraphs.count - 1)
    }
}

struct ReaderChapterOffsetIndex {
    private let starts: [Int]
    private let documentEnd: Int

    init(paragraphs: [String]) {
        var starts: [Int] = []
        starts.reserveCapacity(paragraphs.count)
        var nextStart = 0
        for paragraph in paragraphs {
            starts.append(nextStart)
            nextStart += paragraph.utf16.count + 1
        }
        self.starts = starts
        documentEnd = max(0, nextStart - 1)
    }

    func position(forUTF16Offset offset: Int, chapter: Int) -> ReadingPosition {
        guard !starts.isEmpty else { return ReadingPosition(chapter: chapter) }
        let boundedOffset = min(max(offset, 0), documentEnd)
        var lower = 0
        var upper = starts.count
        while lower + 1 < upper {
            let middle = lower + (upper - lower) / 2
            if starts[middle] <= boundedOffset { lower = middle }
            else { upper = middle }
        }
        return ReadingPosition(chapter: chapter, paragraph: lower, offset: boundedOffset - starts[lower])
    }
}

enum ScreenBrightnessPolicy {
    static func target(brightness: Double, eyeProtection: Bool) -> Double {
        let boundedBrightness = min(max(brightness, 0), 1)
        return eyeProtection ? min(boundedBrightness, 0.68) : boundedBrightness
    }

    static func interpolate(from: Double, to: Double, progress: Double) -> Double {
        let boundedProgress = min(max(progress, 0), 1)
        let easedProgress = boundedProgress * boundedProgress * (3 - 2 * boundedProgress)
        return from + (to - from) * easedProgress
    }
}

struct ScreenBrightnessSession {
    private(set) var originalBrightness: Double?

    mutating func activate(currentBrightness: Double, target: Double) -> Double {
        if originalBrightness == nil {
            originalBrightness = min(max(currentBrightness, 0), 1)
        }
        return min(max(target, 0), 1)
    }

    mutating func updateTarget(_ target: Double) -> Double {
        min(max(target, 0), 1)
    }

    mutating func deactivate() -> Double? {
        defer { originalBrightness = nil }
        return originalBrightness
    }
}

struct ReaderTextRenderKey: Equatable {
    let chapter: Int
    let renderGeneration: Int
    let fontStyle: String
    let fontSize: Double
    let textColorHex: String
    let lineSpacing: Double
    let paragraphSpacing: Double
    let pageInset: Double
    let highlight: ReaderSearchHighlight?
}

/// 短暂停留后保存；连续阅读时从第一次未保存的移动起算，避免反复延后。
struct ReaderSaveWindow {
    private var latestDeadline: ContinuousClock.Instant?
    private var deadline: ContinuousClock.Instant?

    mutating func record(at now: ContinuousClock.Instant = ContinuousClock().now) {
        let limit = latestDeadline ?? now.advanced(by: .seconds(10))
        latestDeadline = limit
        deadline = min(limit, now.advanced(by: .milliseconds(500)))
    }

    func delay(at now: ContinuousClock.Instant = ContinuousClock().now, isAutoScrolling: Bool = false) -> Duration {
        // 慢速滚动可能一秒多才换行；同一行没有新位置不代表读者暂停了。
        guard let due = isAutoScrolling ? latestDeadline : deadline else { return .zero }
        return max(.zero, now.duration(to: due))
    }
}

struct ReaderScrollPositionCoalescer {
    private(set) var lastEmittedPosition: ReadingPosition
    private var pendingPosition: ReadingPosition?

    init(initialPosition: ReadingPosition) {
        lastEmittedPosition = initialPosition
    }

    mutating func enqueue(_ position: ReadingPosition) {
        guard position != pendingPosition else { return }
        if position == lastEmittedPosition {
            pendingPosition = nil
        } else {
            pendingPosition = position
        }
    }

    mutating func takePending() -> ReadingPosition? {
        guard let pendingPosition else { return nil }
        self.pendingPosition = nil
        lastEmittedPosition = pendingPosition
        return pendingPosition
    }

    mutating func reset(to position: ReadingPosition) {
        lastEmittedPosition = position
        pendingPosition = nil
    }
}

/// 保留没有显示到整像素的位移。每次开始或恢复自动阅读时从实际视口重新起步。
struct ReaderScrollMotion {
    private var previousTarget: TimeInterval?
    private var preciseOffset: Double?

    mutating func advance(
        visibleOffset: Double, viewportHeight: Double, contentHeight: Double,
        timestamp: TimeInterval, targetTimestamp: TimeInterval, interval: Double
    ) -> ReaderAutoScroll? {
        let elapsed = targetTimestamp - (previousTarget ?? timestamp)
        let frameDuration = targetTimestamp - timestamp
        guard elapsed.isFinite, elapsed > 0, frameDuration.isFinite, frameDuration > 0,
              visibleOffset.isFinite else { return nil }
        // 50 ms 内按实际时差走；再长则逐渐减到一帧，避免在临界点突然变速。
        let recoveryFrame = min(frameDuration, 1.0 / 30)
        let travelTime = min(elapsed, max(recoveryFrame, 0.1 - elapsed))
        // 超过半点的偏差不是屏幕像素舍入，通常是搜索定位或重新排版。
        let previous = preciseOffset ?? visibleOffset
        let position = abs(previous - visibleOffset) <= 0.5 ? previous : visibleOffset
        guard let step = ReaderAutoScroll.advance(
            offset: position, viewportHeight: viewportHeight, contentHeight: contentHeight,
            elapsed: travelTime, interval: interval
        ) else { return nil }
        previousTarget = targetTimestamp
        if case .scroll(let y) = step { preciseOffset = y }
        return step
    }
}

enum ReaderAutoScroll: Equatable {
    case scroll(to: Double)
    case chapterEnd

    static func advance(
        offset: Double,
        viewportHeight: Double,
        contentHeight: Double,
        elapsed: Double,
        interval: Double
    ) -> ReaderAutoScroll? {
        guard offset.isFinite, viewportHeight.isFinite, contentHeight.isFinite,
              elapsed.isFinite, interval.isFinite,
              viewportHeight > 0, contentHeight > 0, elapsed > 0, interval > 0 else { return nil }
        let maximumOffset = max(contentHeight - viewportHeight, 0)
        guard maximumOffset > 1 else { return .chapterEnd }
        let currentOffset = min(max(offset, 0), maximumOffset)
        guard currentOffset < maximumOffset else { return .chapterEnd }
        let distance = elapsed * viewportHeight * 0.85 / interval
        guard distance.isFinite, distance > 0 else { return nil }
        return .scroll(to: min(currentOffset + distance, maximumOffset))
    }
}

enum ReaderPageDisplay {
    static func pages(
        committed: [ReaderPaginationPage],
        pending: [ReaderPaginationPage]?,
        replacementIsReady: Bool
    ) -> [ReaderPaginationPage] {
        guard replacementIsReady, let pending, !pending.isEmpty else { return committed }
        return pending
    }
}

enum ReaderDirectoryProgress {
    static func label(paragraph: Int, paragraphCount: Int) -> String? {
        guard paragraphCount > 0 else { return nil }
        return "第 \(min(max(paragraph + 1, 1), paragraphCount)) / \(paragraphCount) 段"
    }
}

enum BookSearch {
    static func run(
        query: String,
        chapterTitles: [String],
        sleep: (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        loadChapter: (Int) throws -> [String]
    ) async throws -> [BookSearchResult] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }

        try await sleep(.milliseconds(250))
        var results: [BookSearchResult] = []
        for chapterIndex in chapterTitles.indices {
            try Task.checkCancellation()
            let paragraphs = try loadChapter(chapterIndex)
            try Task.checkCancellation()
            try appendMatches(
                needle: needle,
                paragraphs: paragraphs,
                chapterIndex: chapterIndex,
                chapterTitle: chapterTitles[chapterIndex],
                results: &results,
                checkCancellation: { try Task.checkCancellation() }
            )
        }
        try Task.checkCancellation()
        return results
    }

    static func search(query: String, chapters: [[String]], chapterTitles: [String]) -> [BookSearchResult] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }

        var results: [BookSearchResult] = []
        for (chapterIndex, paragraphs) in chapters.enumerated() {
            appendMatches(
                needle: needle,
                paragraphs: paragraphs,
                chapterIndex: chapterIndex,
                chapterTitle: chapterTitles[safe: chapterIndex] ?? "第 \(chapterIndex + 1) 章",
                results: &results,
                checkCancellation: {}
            )
        }
        return results
    }

    private static func appendMatches(
        needle: String,
        paragraphs: [String],
        chapterIndex: Int,
        chapterTitle: String,
        results: inout [BookSearchResult],
        checkCancellation: () throws -> Void
    ) rethrows {
        for (paragraphIndex, paragraph) in paragraphs.enumerated() {
            try checkCancellation()
            let source = paragraph as NSString
            var searchOffset = 0
            while searchOffset < source.length {
                try checkCancellation()
                let remaining = NSRange(location: searchOffset, length: source.length - searchOffset)
                let match = source.range(of: needle, options: [.caseInsensitive], range: remaining)
                guard match.location != NSNotFound, match.length > 0 else { break }
                results.append(BookSearchResult(
                    id: "\(chapterIndex):\(paragraphIndex):\(match.location)",
                    position: ReadingPosition(chapter: chapterIndex, paragraph: paragraphIndex, offset: match.location),
                    chapterTitle: chapterTitle,
                    excerpt: paragraph,
                    matchLength: match.length
                ))
                searchOffset = match.location + 1
            }
        }
    }
}

enum ReaderPageSwipe {
    static let minimumDistance: CGFloat = 72

    static func direction(
        translation: CGSize,
        for axis: ReaderPageAxis
    ) -> ReaderPageTurnDirection? {
        let primaryDistance: CGFloat
        let secondaryDistance: CGFloat
        switch axis {
        case .vertical:
            primaryDistance = -translation.height
            secondaryDistance = abs(translation.width)
        case .horizontal:
            primaryDistance = -translation.width
            secondaryDistance = abs(translation.height)
        }
        guard abs(primaryDistance) >= minimumDistance,
              abs(primaryDistance) > secondaryDistance * 1.2 else { return nil }
        return primaryDistance > 0 ? .forward : .backward
    }
}

enum ReadingProgressDisplay: String, CaseIterable, Identifiable {
    case page
    case percentage

    var id: String { rawValue }

    var title: String {
        switch self {
        case .page:
            return "显示页码"
        case .percentage:
            return "显示百分比"
        }
    }

    func value(page: Int, pageCount: Int, progress: Double) -> String {
        switch self {
        case .page:
            return "本章第 \(page) / \(pageCount) 页"
        case .percentage:
            return "已读 \(Int(min(max(progress, 0), 1) * 100))%"
        }
    }
}

struct ReaderColorChoice: Identifiable {
    let id: String
    let title: String
    let hex: String
}

enum ReaderColors {
    static let foregroundChoices = [
        ReaderColorChoice(id: "white", title: "白色", hex: "#FFFFFF"),
        ReaderColorChoice(id: "paper", title: "墨色", hex: "#292722"),
        ReaderColorChoice(id: "green", title: "深绿", hex: "#486350"),
        ReaderColorChoice(id: "blue", title: "深蓝", hex: "#496378"),
        ReaderColorChoice(id: "black", title: "纯黑", hex: "#111111"),
        ReaderColorChoice(id: "softBlack", title: "深灰", hex: "#333333"),
        ReaderColorChoice(id: "gray", title: "灰色", hex: "#515153")
    ]

    static let nightForegroundChoices = [
        ReaderColorChoice(id: "ivory", title: "米白", hex: "#E7E4DB"),
        ReaderColorChoice(id: "warm", title: "浅黄", hex: "#DCC6A3"),
        ReaderColorChoice(id: "cool", title: "浅蓝", hex: "#B9CDD7"),
        ReaderColorChoice(id: "gray", title: "浅灰", hex: "#B0AFAC")
    ]

    static let backgroundChoices = [
        ReaderColorChoice(id: "white", title: "白纸", hex: "#FBFAF7"),
        ReaderColorChoice(id: "cream", title: "暖黄", hex: "#F3ECD9"),
        ReaderColorChoice(id: "sage", title: "浅绿", hex: "#E9EFE5"),
        ReaderColorChoice(id: "blue", title: "浅蓝", hex: "#E7EEF4"),
        ReaderColorChoice(id: "rose", title: "浅粉", hex: "#F3E8E5"),
        ReaderColorChoice(id: "night", title: "夜间", hex: "#191919")
    ]

    static func color(hex: String) -> Color {
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard digits.count == 6, let value = UInt64(digits, radix: 16) else { return .clear }
        return Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    static func hex(color: Color) -> String {
        let value = UIColor(color).resolvedColor(with: .current)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0

        guard value.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return "#292722"
        }

        return String(
            format: "#%02X%02X%02X",
            Int((min(max(red, 0), 1) * 255).rounded()),
            Int((min(max(green, 0), 1) * 255).rounded()),
            Int((min(max(blue, 0), 1) * 255).rounded())
        )
    }
}

enum BookFormat: String, Codable, Hashable, Sendable {
    case txt
    case epub

    var displayName: String {
        switch self {
        case .txt:
            return "TXT"
        case .epub:
            return "EPUB"
        }
    }
}

struct ReadingPosition: Codable, Equatable, Sendable {
    var chapter: Int
    var paragraph: Int
    var offset: Int

    init(chapter: Int = 0, paragraph: Int = 0, offset: Int = 0) {
        self.chapter = chapter
        self.paragraph = paragraph
        self.offset = offset
    }

    private enum CodingKeys: String, CodingKey {
        case chapter
        case paragraph
        case offset
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        chapter = try container.decode(Int.self, forKey: .chapter)
        paragraph = try container.decode(Int.self, forKey: .paragraph)
        offset = try container.decodeIfPresent(Int.self, forKey: .offset) ?? 0
    }
}

/// 请求切章时目标章节会先变化，页脚和存档只跟随已显示的正文。
struct ReaderDisplayedPosition {
    private(set) var position: ReadingPosition

    init(position: ReadingPosition) { self.position = position }

    mutating func record(_ candidate: ReadingPosition, displayedChapter: Int?) {
        guard candidate.chapter == displayedChapter else { return }
        position = candidate
    }
}

struct ReadingBookmark: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let position: ReadingPosition
    let excerpt: String
    let createdAt: Date

    init(
        id: UUID = UUID(),
        position: ReadingPosition,
        excerpt: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.position = position
        self.excerpt = excerpt
        self.createdAt = createdAt
    }
}

struct BookChapter: Codable, Equatable, Sendable {
    let title: String
    let paragraphs: [String]
}

struct ImportedBook: Sendable {
    let title: String
    let author: String?
    let format: BookFormat
    let chapters: [BookChapter]
}

struct Book: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let title: String
    let author: String?
    let format: BookFormat
    let chapterTitles: [String]
    let chapterParagraphCounts: [Int]
    let totalParagraphCount: Int
    let createdAt: Date
    var lastOpenedAt: Date?
    var position: ReadingPosition

    var chapterCount: Int {
        chapterTitles.count
    }

    var progress: Double {
        lastOpenedAt == nil ? 0 : progress(at: position)
    }

    func progress(at position: ReadingPosition) -> Double {
        guard totalParagraphCount > 0, chapterCount > 0 else { return 0 }
        let chapter = min(max(position.chapter, 0), chapterCount - 1)
        let paragraphsInChapter = chapterParagraphCounts[safe: chapter] ?? 0
        let completedBeforeChapter = chapterParagraphCounts
            .prefix(chapter)
            .reduce(0, +)
        let paragraph = min(max(position.paragraph, 0), max(paragraphsInChapter - 1, 0))
        let completedParagraphs = completedBeforeChapter + paragraph + 1
        return min(1, max(0, Double(completedParagraphs) / Double(totalParagraphCount)))
    }

    var progressText: String {
        if progress <= 0 {
            return "未开始"
        }
        return "已读 \(Int(progress * 100))%"
    }
}

private extension Collection {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
