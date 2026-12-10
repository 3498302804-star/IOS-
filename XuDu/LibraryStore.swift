import Foundation
import Combine

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var books: [Book] = []
    @Published var errorMessage: String?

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

    func importBooks(from urls: [URL]) {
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
            errorMessage = failures.isEmpty ? nil : failures.joined(separator: "\n")
            return
        }

        do {
            books = try disk.store(importedBooks, alongside: books)
        } catch {
            failures.append("书架保存失败：\(error.localizedDescription)")
        }

        errorMessage = failures.isEmpty ? nil : failures.joined(separator: "\n")
    }

    func importOpenedFile(at url: URL) {
        importBooks(from: [url])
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
