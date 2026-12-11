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

    var pageTurnAxis: ReaderPageAxis {
        self == .vertical ? .vertical : .horizontal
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

struct ReaderColorComponents: Sendable {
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

struct ReaderPaginationPage: Identifiable, Sendable {
    let id: Int
    let position: ReadingPosition
    let text: String
}

struct PaginationResult: Sendable {
    let generation: Int
    let paragraphs: [String]
    let pages: [ReaderPaginationPage]
    let error: String?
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
        guard lastOpenedAt != nil, totalParagraphCount > 0, chapterCount > 0 else { return 0 }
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
