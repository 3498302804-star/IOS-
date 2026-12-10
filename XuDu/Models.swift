import Foundation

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

    init(chapter: Int = 0, paragraph: Int = 0) {
        self.chapter = chapter
        self.paragraph = paragraph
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
