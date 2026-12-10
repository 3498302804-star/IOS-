import Foundation

struct LibraryDisk: Sendable {
    let root: URL

    init(root: URL) {
        self.root = root
    }

    static func applicationSupport() -> LibraryDisk {
        let directory = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )[0]
        return LibraryDisk(root: directory.appendingPathComponent("XuDu", isDirectory: true))
    }

    func loadIndex() throws -> [Book] {
        let url = root.appendingPathComponent("index.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }

        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode([Book].self, from: data)
    }

    func saveIndex(_ books: [Book]) throws {
        try ensureRoot()
        let data = try JSONEncoder().encode(books)
        try data.write(to: root.appendingPathComponent("index.json"), options: .atomic)
    }

    func store(_ importedBooks: [ImportedBook], alongside existingBooks: [Book]) throws -> [Book] {
        var storedBooks: [Book] = []
        do {
            for importedBook in importedBooks {
                storedBooks.append(try store(importedBook))
            }

            let updatedBooks = Array(storedBooks.reversed()) + existingBooks
            try saveIndex(Array(updatedBooks))
            return updatedBooks
        } catch {
            for book in storedBooks {
                try? delete(bookID: book.id)
            }
            throw error
        }
    }

    func store(_ importedBook: ImportedBook) throws -> Book {
        guard !importedBook.chapters.isEmpty else {
            throw BookImporterError.emptyBook
        }

        try ensureRoot()
        let id = UUID()
        let bookFolder = root.appendingPathComponent("books", isDirectory: true)
            .appendingPathComponent(id.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: bookFolder, withIntermediateDirectories: true)

        do {
            let encoder = JSONEncoder()
            for (index, chapter) in importedBook.chapters.enumerated() {
                let data = try encoder.encode(chapter.paragraphs)
                let chapterURL = bookFolder.appendingPathComponent(
                    String(format: "chapter-%05d.json", index)
                )
                try data.write(to: chapterURL, options: .atomic)
            }

            let paragraphCount = importedBook.chapters.reduce(0) { result, chapter in
                result + chapter.paragraphs.count
            }

            return Book(
                id: id,
                title: importedBook.title,
                author: importedBook.author,
                format: importedBook.format,
                chapterTitles: importedBook.chapters.map(\.title),
                chapterParagraphCounts: importedBook.chapters.map { $0.paragraphs.count },
                totalParagraphCount: paragraphCount,
                createdAt: Date(),
                lastOpenedAt: nil,
                position: ReadingPosition()
            )
        } catch {
            try? FileManager.default.removeItem(at: bookFolder)
            throw error
        }
    }

    func readChapter(bookID: UUID, index: Int) throws -> [String] {
        let chapterURL = root
            .appendingPathComponent("books", isDirectory: true)
            .appendingPathComponent(bookID.uuidString, isDirectory: true)
            .appendingPathComponent(String(format: "chapter-%05d.json", index))

        let data = try Data(contentsOf: chapterURL)
        return try JSONDecoder().decode([String].self, from: data)
    }

    func loadBookmarks(for bookID: UUID) throws -> [ReadingBookmark] {
        let url = bookmarksURL(for: bookID)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode([ReadingBookmark].self, from: data)
    }

    func saveBookmarks(_ bookmarks: [ReadingBookmark], for bookID: UUID) throws {
        try ensureRoot()
        let bookFolder = root.appendingPathComponent("books", isDirectory: true)
            .appendingPathComponent(bookID.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: bookFolder, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(bookmarks)
        try data.write(to: bookmarksURL(for: bookID), options: .atomic)
    }

    func delete(bookID: UUID) throws {
        let bookFolder = root
            .appendingPathComponent("books", isDirectory: true)
            .appendingPathComponent(bookID.uuidString, isDirectory: true)
        guard FileManager.default.fileExists(atPath: bookFolder.path) else { return }
        try FileManager.default.removeItem(at: bookFolder)
    }

    func remove(_ book: Book, from books: [Book]) throws -> [Book] {
        let updatedBooks = books.filter { $0.id != book.id }
        try saveIndex(updatedBooks)
        do {
            try delete(bookID: book.id)
        } catch {
            try? saveIndex(books)
            throw error
        }
        return updatedBooks
    }

    private func bookmarksURL(for bookID: UUID) -> URL {
        root.appendingPathComponent("books", isDirectory: true)
            .appendingPathComponent(bookID.uuidString, isDirectory: true)
            .appendingPathComponent("bookmarks.json")
    }

    private func ensureRoot() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("books", isDirectory: true),
            withIntermediateDirectories: true
        )
    }

}
