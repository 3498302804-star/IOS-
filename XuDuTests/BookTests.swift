import Foundation
import XCTest
import UniformTypeIdentifiers
import ZIPFoundation
@testable import XuDu

final class BookTests: XCTestCase {
    func testTXTReadsChineseEncodingAndMixedLineEndings() throws {
        let url = try temporaryFolder().appendingPathComponent("旧书.txt")
        try Data([0xC4, 0xE3, 0xBA, 0xC3, 0x0D, 0x0A, 0xCA, 0xC0, 0xBD, 0xE7])
            .write(to: url)

        let book = try BookImporter.read(url)
        XCTAssertEqual(book.title, "旧书")
        XCTAssertEqual(book.chapters.first?.paragraphs, ["你好", "世界"])
    }

    func testTXTReadsGB18030FourByteCharacters() throws {
        let url = try temporaryFolder().appendingPathComponent("扩展汉字.txt")
        try Data([0x95, 0x32, 0x82, 0x36]).write(to: url)

        let book = try BookImporter.read(url)

        XCTAssertEqual(book.chapters.first?.paragraphs, ["𠀀"])
    }

    @MainActor
    func testOpenedTXTFileIsImportedIntoLibrary() async throws {
        let folder = try temporaryFolder()
        let url = folder.appendingPathComponent("从文件打开.txt")
        try "正文内容".write(to: url, atomically: true, encoding: .utf8)
        let library = LibraryStore(disk: LibraryDisk(root: folder.appendingPathComponent("书架")))

        await library.importOpenedFile(at: url)

        XCTAssertEqual(library.books.map(\.title), ["从文件打开"])
        XCTAssertEqual(library.statusMessage, "导入完成，共加入 1 本小说")
        XCTAssertFalse(library.isImporting)
        let bookID = try XCTUnwrap(library.books.first?.id)
        XCTAssertEqual(try library.chapter(for: bookID, index: 0), ["正文内容"])
    }

    @MainActor
    func testPickedTXTFileIsCopiedIntoLibraryThenTemporaryCopyIsRemoved() async throws {
        let folder = try temporaryFolder()
        let url = folder.appendingPathComponent("文件选择器副本.txt")
        try "可读正文".write(to: url, atomically: true, encoding: .utf8)
        let library = LibraryStore(disk: LibraryDisk(root: folder.appendingPathComponent("书架")))

        await library.importBooks(from: [url], removeSourceFilesAfterImport: true)

        XCTAssertEqual(library.books.map(\.title), ["文件选择器副本"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        let bookID = try XCTUnwrap(library.books.first?.id)
        XCTAssertEqual(try library.chapter(for: bookID, index: 0), ["可读正文"])
    }

    @MainActor
    func testFailedImportReportsTheFilenameAndResetsLoadingState() async throws {
        let folder = try temporaryFolder()
        let url = folder.appendingPathComponent("不支持的文件.bin")
        try Data([0x01]).write(to: url)
        let library = LibraryStore(disk: LibraryDisk(root: folder.appendingPathComponent("书架")))

        await library.importBooks(from: [url])

        XCTAssertEqual(library.errorMessage, "不支持的文件.bin：暂不支持这种文件格式")
        XCTAssertFalse(library.isImporting)
    }

    func testImportSelectionAcceptsCommonTextAndEPUBTypes() {
        XCTAssertTrue(BookImportTypes.allowed.contains(UTType.item))
        XCTAssertTrue(BookImportTypes.allowed.contains(.text))
        XCTAssertTrue(BookImportTypes.allowed.contains(.plainText))
        XCTAssertTrue(BookImportTypes.allowed.contains(UTType(importedAs: "org.idpf.epub-container", conformingTo: .data)))
    }

    func testTXTFindsHeadingsAndKeepsTextBeforeThem() throws {
        let url = try temporaryFolder().appendingPathComponent("短篇.txt")
        try "前言内容\r第一章 山雨\r\n出发。\n第2章 城门\n抵达。".write(to: url, atomically: true, encoding: .utf8)

        let book = try BookImporter.read(url)
        XCTAssertEqual(book.chapters.map(\.title), ["正文", "第一章 山雨", "第2章 城门"])
        XCTAssertEqual(book.chapters.map(\.paragraphs), [["前言内容"], ["出发。"], ["抵达。"]])
    }

    func testTXTHandlesLongUnbrokenTextWithoutLosingContent() throws {
        let url = try temporaryFolder().appendingPathComponent("长篇.txt")
        let text = String(repeating: "山川", count: 2_000)
        try text.write(to: url, atomically: true, encoding: .utf8)

        let paragraphs = try BookImporter.read(url).chapters.flatMap(\.paragraphs)
        XCTAssertGreaterThan(paragraphs.count, 1)
        XCTAssertEqual(paragraphs.joined(), text)
    }

    func testEmptyTXTIsRejected() throws {
        let url = try temporaryFolder().appendingPathComponent("空.txt")
        try "　\n\r\t".write(to: url, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try BookImporter.read(url))
    }

    func testEPUBUsesSpineOrderAndResolvesEncodedRelativePaths() throws {
        let url = try temporaryFolder().appendingPathComponent("小说.epub")
        let archive = try Archive(url: url, accessMode: .create)
        let files = [
            "META-INF/container.xml": "<container><rootfiles><rootfile full-path=\"OPS/pkg/book.opf\"/></rootfiles></container>",
            "OPS/pkg/book.opf": """
            <package xmlns:dc="http://purl.org/dc/elements/1.1/">
              <metadata><dc:title>山海</dc:title><dc:creator>佚名</dc:creator></metadata>
              <manifest>
                <item id="b" href="../text/second.xhtml" media-type="application/xhtml+xml"/>
                <item id="a" href="../text/first%20part.xhtml" media-type="application/xhtml+xml"/>
              </manifest>
              <spine><itemref idref="a"/><itemref idref="b"/></spine>
            </package>
            """,
            "OPS/text/first part.xhtml": "<html><body><h1>出发</h1><p>山<span>雨</span>。<br/>天晴。</p></body></html>",
            "OPS/text/second.xhtml": "<html><body><h1>归来</h1><p>抵达。</p></body></html>"
        ]
        for (path, text) in files {
            let bytes = Data(text.utf8)
            try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(bytes.count)) { position, size in
                let start = Int(position)
                return bytes.subdata(in: start..<(start + size))
            }
        }

        let book = try BookImporter.read(url)
        XCTAssertEqual(book.title, "山海")
        XCTAssertEqual(book.author, "佚名")
        XCTAssertEqual(book.chapters.map(\.title), ["出发", "归来"])
        XCTAssertEqual(book.chapters.first?.paragraphs, ["山雨。\n天晴。"])
    }

    func testDiskRestoresReadingPositionAndChapterText() throws {
        let root = try temporaryFolder()
        let disk = LibraryDisk(root: root)
        let book = try disk.store(
            ImportedBook(title: "山海", author: nil, format: .txt, chapters: [
                BookChapter(title: "第一章", paragraphs: ["第一段", "第二段"])
            ])
        )
        var saved = book
        saved.position = ReadingPosition(chapter: 0, paragraph: 1)
        try disk.saveIndex([saved])

        let reopened = LibraryDisk(root: root)
        XCTAssertEqual(try reopened.loadIndex().first?.position, ReadingPosition(chapter: 0, paragraph: 1))
        XCTAssertEqual(try reopened.readChapter(bookID: book.id, index: 0), ["第一段", "第二段"])
    }

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        return folder
    }
}
