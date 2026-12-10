import Foundation
import Combine

private struct BookImportResult: Sendable {
    let books: [Book]
    let errorMessage: String?
    let statusMessage: String?
}

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var books: [Book] = []
    @Published private(set) var isImporting = false
    @Published var errorMessage: String?
    @Published var statusMessage: String?

    let disk: LibraryDisk

    init(disk: LibraryDisk = .applicationSupport()) {
        self.disk = disk
        do {
            books = try disk.loadIndex()
            try disk.saveIndex(books)
        } catch {
            errorMessage = "书架读取失败：\(error.localizedDescription)"
        }
    }

    func importBooks(from urls: [URL], removeSourceFilesAfterImport: Bool = false) async {
        guard !urls.isEmpty, !isImporting else { return }

        isImporting = true
        errorMessage = nil
        statusMessage = nil

        let targetDisk = disk
        let existingBooks = books
        let result = await Task.detached(priority: .userInitiated) {
            Self.performImport(
                from: urls,
                removeSourceFilesAfterImport: removeSourceFilesAfterImport,
                disk: targetDisk,
                alongside: existingBooks
            )
        }.value

        books = result.books
        errorMessage = result.errorMessage
        statusMessage = result.statusMessage
        isImporting = false
    }

    private nonisolated static func performImport(
        from urls: [URL],
        removeSourceFilesAfterImport: Bool,
        disk: LibraryDisk,
        alongside existingBooks: [Book]
    ) -> BookImportResult {
        var failures: [String] = []
        var importedBooks: [ImportedBook] = []

        for url in urls {
            let hasSecurityScope = url.startAccessingSecurityScopedResource()
            defer {
                if hasSecurityScope {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            do {
                importedBooks.append(try BookImporter.read(url))
            } catch {
                failures.append("\(url.lastPathComponent)：\(error.localizedDescription)")
            }
        }

        guard !importedBooks.isEmpty else {
            removeTemporaryCopies(
                urls,
                whenRequested: removeSourceFilesAfterImport,
                recordingFailuresIn: &failures
            )
            return BookImportResult(
                books: existingBooks,
                errorMessage: failures.isEmpty ? nil : failures.joined(separator: "\n"),
                statusMessage: nil
            )
        }

        var updatedBooks = existingBooks
        var didStoreBooks = false
        do {
            updatedBooks = try disk.store(importedBooks, alongside: existingBooks)
            didStoreBooks = true
        } catch {
            failures.append("书架保存失败：\(error.localizedDescription)")
        }

        removeTemporaryCopies(
            urls,
            whenRequested: removeSourceFilesAfterImport && didStoreBooks,
            recordingFailuresIn: &failures
        )

        return BookImportResult(
            books: updatedBooks,
            errorMessage: failures.isEmpty ? nil : failures.joined(separator: "\n"),
            statusMessage: failures.isEmpty ? "导入完成，共加入 \(importedBooks.count) 本小说" : nil
        )
    }

    private nonisolated static func removeTemporaryCopies(
        _ urls: [URL],
        whenRequested: Bool,
        recordingFailuresIn failures: inout [String]
    ) {
        guard whenRequested else { return }
        for url in urls {
            do {
                try FileManager.default.removeItem(at: url)
            } catch {
                failures.append("无法清理临时文件 \(url.lastPathComponent)：\(error.localizedDescription)")
            }
        }
    }

    func importOpenedFile(at url: URL) async {
        await importBooks(from: [url])
    }

    func delete(_ book: Book) {
        do {
            books = try disk.remove(book, from: books)
        } catch {
            errorMessage = "删除失败：\(error.localizedDescription)"
        }
    }

    func chapter(for bookID: UUID, index: Int) throws -> [String] {
        try disk.readChapter(bookID: bookID, index: index)
    }

    func updatePosition(_ position: ReadingPosition, for bookID: UUID) {
        guard let index = books.firstIndex(where: { $0.id == bookID }) else { return }
        guard books[index].position != position || books[index].lastOpenedAt == nil else { return }

        books[index].position = position
        books[index].lastOpenedAt = Date()
        try? disk.saveIndex(books)
    }
}
