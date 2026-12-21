import Foundation
import SwiftUI
import XCTest
import UIKit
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

    func testScreenBrightnessTargetClampsValuesAndCapsEyeProtection() {
        XCTAssertEqual(ScreenBrightnessPolicy.target(brightness: -0.2, eyeProtection: false), 0)
        XCTAssertEqual(ScreenBrightnessPolicy.target(brightness: 1.4, eyeProtection: false), 1)
        XCTAssertEqual(ScreenBrightnessPolicy.target(brightness: 0.9, eyeProtection: true), 0.68)
        XCTAssertEqual(ScreenBrightnessPolicy.target(brightness: 0.9, eyeProtection: false), 0.9)
    }

    func testScreenBrightnessInterpolationIsBoundedAndSmooth() {
        XCTAssertEqual(ScreenBrightnessPolicy.interpolate(from: 0.2, to: 0.8, progress: 0), 0.2)
        XCTAssertEqual(ScreenBrightnessPolicy.interpolate(from: 0.2, to: 0.8, progress: 0.5), 0.5, accuracy: 0.000_001)
        XCTAssertEqual(ScreenBrightnessPolicy.interpolate(from: 0.2, to: 0.8, progress: 1), 0.8)
        XCTAssertEqual(ScreenBrightnessPolicy.interpolate(from: 0.2, to: 0.8, progress: -1), 0.2)
        XCTAssertEqual(ScreenBrightnessPolicy.interpolate(from: 0.2, to: 0.8, progress: 2), 0.8)
    }

    func testScreenBrightnessSessionKeepsTheOriginalValueAcrossTargetUpdates() {
        var session = ScreenBrightnessSession()
        XCTAssertEqual(session.activate(currentBrightness: 0.31, target: 0.75), 0.75)
        XCTAssertEqual(session.originalBrightness, 0.31)
        XCTAssertEqual(session.activate(currentBrightness: 0.55, target: 0.7), 0.7)
        XCTAssertEqual(session.originalBrightness, 0.31)
        XCTAssertEqual(session.updateTarget(0.6), 0.6)
        XCTAssertEqual(session.originalBrightness, 0.31)
        XCTAssertEqual(session.deactivate(), 0.31)
        XCTAssertNil(session.originalBrightness)
    }

    func testScreenBrightnessSessionReactivationCapturesTheNewSystemValue() {
        var session = ScreenBrightnessSession()
        _ = session.activate(currentBrightness: 0.3, target: 0.8)
        _ = session.deactivate()
        XCTAssertEqual(session.activate(currentBrightness: 0.42, target: 0.7), 0.7)
        XCTAssertEqual(session.originalBrightness, 0.42)
    }

    func testReaderFontStylesUseDistinctFontsAtTheRequestedSize() {
        let fonts = ReaderFontStyle.allCases.map { $0.uiFont(size: 23) }

        XCTAssertTrue(fonts.allSatisfy { $0.pointSize == 23 })
        XCTAssertEqual(Set(fonts.map(\.fontName)).count, ReaderFontStyle.allCases.count)
    }

    func testReaderSettingsProvideAllSelectableBookBackgrounds() {
        let backgrounds = Dictionary(
            uniqueKeysWithValues: ReaderColors.backgroundChoices.map { ($0.id, $0.hex) }
        )

        XCTAssertEqual(backgrounds, [
            "white": "#FBFAF7",
            "cream": "#F3ECD9",
            "sage": "#E9EFE5",
            "blue": "#E7EEF4",
            "rose": "#F3E8E5",
            "night": "#191919"
        ])
        XCTAssertEqual(
            ReaderColors.foregroundChoices.map(\.hex),
            ["#FFFFFF", "#292722", "#486350", "#496378", "#111111", "#333333", "#515153"]
        )
        XCTAssertEqual(ReaderColors.nightForegroundChoices.count, 4)
    }

    func testNightReadingColorsRemainVisibleAgainstTheDarkBackground() {
        XCTAssertTrue(ReaderColors.nightForegroundChoices.allSatisfy { choice in
            guard choice.hex.count == 7,
                  let value = UInt64(choice.hex.dropFirst(), radix: 16) else { return false }

            let red = Double((value >> 16) & 0xFF) / 255
            let green = Double((value >> 8) & 0xFF) / 255
            let blue = Double(value & 0xFF) / 255

            return 0.2126 * red + 0.7152 * green + 0.0722 * blue > 0.45
        })
    }

    func testPendingOrFailedChapterCannotOverwriteDisplayedPosition() {
        let visible = ReadingPosition(chapter: 1, paragraph: 80, offset: 7)
        var progress = ReaderDisplayedPosition(position: visible)
        let queuedSave = progress.position
        let loading = ReadingPosition(chapter: 2)
        progress.record(loading, displayedChapter: 1)
        XCTAssertEqual(progress.position, visible)
        progress.record(loading, displayedChapter: nil)
        XCTAssertEqual(progress.position, visible)
        let landed = ReadingPosition(chapter: 0, paragraph: 95)
        progress.record(landed, displayedChapter: 0)
        XCTAssertEqual(progress.position, landed)
        XCTAssertEqual(queuedSave, visible)
    }

    func testLiveReaderProgressDoesNotRequirePublishingTheLibrary() {
        let book = Book(id: UUID(), title: "序读", author: nil, format: .txt,
                        chapterTitles: ["甲", "乙"], chapterParagraphCounts: [2, 8],
                        totalParagraphCount: 10, createdAt: Date(), lastOpenedAt: nil,
                        position: ReadingPosition(chapter: 0))
        XCTAssertEqual(book.progress(at: ReadingPosition(chapter: 1, paragraph: 2)), 0.5)
        XCTAssertEqual(book.progress, 0, "未打开的书在书架上仍应显示未开始")
    }

    func testReadingProgressCanDisplayPageNumberOrPercentage() {
        XCTAssertEqual(
            ReadingProgressDisplay.page.value(page: 3, pageCount: 12, progress: 0.5),
            "本章第 3 / 12 页"
        )
        XCTAssertEqual(
            ReadingProgressDisplay.percentage.value(page: 3, pageCount: 12, progress: 0.5),
            "已读 50%"
        )
        XCTAssertEqual(
            ReadingProgressDisplay.percentage.value(page: 3, pageCount: 12, progress: 1.5),
            "已读 100%"
        )
    }

    func testReaderTurnAnimationSeparatesHorizontalStylesAndDirection() {
        let expectations: [(ReaderTurnStyle, ReaderTurnAnimationKind, TimeInterval)] = [
            (.pageCurl, .pageCurl, 0.46),
            (.cover, .cover, 0.34),
            (.slide, .slide, 0.28),
            (.none, .none, 0)
        ]

        for (style, kind, duration) in expectations {
            XCTAssertEqual(
                style.animation(isForward: true, reduceMotion: false),
                ReaderTurnAnimation(kind: kind, direction: .forward, duration: duration)
            )
            XCTAssertEqual(
                style.animation(isForward: false, reduceMotion: false),
                ReaderTurnAnimation(kind: kind, direction: .backward, duration: duration)
            )
            XCTAssertEqual(
                style.animation(isForward: true, reduceMotion: true).kind,
                .none
            )
        }

        XCTAssertEqual(ReaderTurnStyle.vertical.animation(isForward: false, reduceMotion: false).kind, .none)
    }

    func testOnlyVerticalStyleUsesContinuousReading() {
        XCTAssertEqual(ReaderTurnStyle.allCases.filter(\.isContinuousReading), [.vertical])
    }

    func testContinuousAutoScrollAdvancesProportionallyToFrameTime() {
        XCTAssertEqual(
            ReaderAutoScroll.advance(offset: 0, viewportHeight: 600, contentHeight: 2_000, elapsed: 0.5, interval: 3),
            .scroll(to: 85)
        )
        guard case .scroll(let singleFrameOffset)? = ReaderAutoScroll.advance(
            offset: 0,
            viewportHeight: 600,
            contentHeight: 2_000,
            elapsed: 1.0 / 60.0,
            interval: 3
        ) else {
            XCTFail("单帧自动阅读应继续滚动")
            return
        }
        XCTAssertEqual(singleFrameOffset, 2.833333333333333, accuracy: 0.000_001)
        XCTAssertEqual(
            ReaderAutoScroll.advance(offset: 0, viewportHeight: 600, contentHeight: 2_000, elapsed: 1, interval: 3),
            .scroll(to: 170)
        )
    }

    func testSlowAutoReadingRetainsSubpixelTravelAndResetsAfterPause() {
        for rate in [60, 120] {
            var motion = ReaderScrollMotion()
            var visibleY = 0.0
            for frame in 1...rate {
                let target = Double(frame) / Double(rate)
                let step = motion.advance(
                    visibleOffset: visibleY, viewportHeight: 400, contentHeight: 2_000,
                    timestamp: target - 1 / Double(rate), targetTimestamp: target, interval: 20
                )
                guard case .scroll(let y)? = step else { return XCTFail("章节中途不应停止") }
                visibleY = (y * 2).rounded() / 2
            }
            XCTAssertEqual(visibleY, 17, accuracy: 0.001)
            motion = ReaderScrollMotion()
            let next = motion.advance(visibleOffset: 300, viewportHeight: 600, contentHeight: 2_000,
                                      timestamp: 9, targetTimestamp: 9.02, interval: 30)
            guard case .scroll(let y)? = next else { return XCTFail("应从手动位置继续") }
            XCTAssertEqual(y, 300.34, accuracy: 0.001)
        }
    }

    @MainActor
    func testAutoReadingMovesTextEveryFrameEvenBelowOnePixel() {
        let view = UITextView(usingTextLayoutManager: false)
        view.frame = CGRect(x: 0, y: 0, width: 320, height: 400)
        view.text = String(repeating: "自动阅读\n", count: 200)
        view.layoutIfNeeded()
        let controller = ReaderContinuousTextView.AutoScrollController()
        controller.attach(to: view)
        for rate in [60, 120] {
            view.setContentOffset(.zero, animated: false)
            controller.start(interval: 20) { XCTFail("未到章末") }
            let dt = 1.0 / Double(rate)
            for i in 1...rate {
                controller.advance(timestamp: Double(i - 1) * dt, targetTimestamp: Double(i) * dt)
                // 原生视口减去文字的图层平移，才是合成后读者看到的位置。
                let y = view.contentOffset.y - view.layer.sublayerTransform.m42
                XCTAssertEqual(y, CGFloat(i) * 17 / CGFloat(rate), accuracy: 0.0001)
                XCTAssertLessThanOrEqual(abs(view.layer.sublayerTransform.m42), 0.5)
            }
            controller.advance(timestamp: 1, targetTimestamp: 1 + dt)
            controller.stop()
            XCTAssertTrue(CATransform3DIsIdentity(view.layer.sublayerTransform))
            XCTAssertEqual(view.contentOffset.y, 17 + 17 * CGFloat(dt), accuracy: 0.5)
        }
    }

    private final class TouchTextView: UITextView {
        var fingerDown = false
        override var isTracking: Bool { fingerDown || super.isTracking }
    }

    @MainActor
    func testAutoReadingReleasesFractionalOffsetWhenFingerTakesOver() {
        let view = TouchTextView(frame: CGRect(x: 0, y: 0, width: 320, height: 400), textContainer: nil)
        view.text = String(repeating: "手指接管\n", count: 200)
        view.layoutIfNeeded()
        let controller = ReaderContinuousTextView.AutoScrollController()
        controller.attach(to: view)
        controller.start(interval: 20) { XCTFail("未到章末") }
        defer { controller.stop() }
        controller.advance(timestamp: 0, targetTimestamp: 0.01)
        XCTAssertNotEqual(view.layer.sublayerTransform.m42, 0)
        view.fingerDown = true
        view.contentOffset.y = 80
        controller.advance(timestamp: 0.01, targetTimestamp: 0.02)
        XCTAssertTrue(CATransform3DIsIdentity(view.layer.sublayerTransform))
        XCTAssertEqual(view.contentOffset.y, 80, accuracy: 0.001)
        view.fingerDown = false
        controller.advance(timestamp: 0.04, targetTimestamp: 0.05)
        XCTAssertEqual(view.contentOffset.y - view.layer.sublayerTransform.m42, 80.17, accuracy: 0.001)
    }

    @MainActor
    func testAutoReadingHandsOffAtBottomOnlyOnce() {
        let view = UITextView(usingTextLayoutManager: false)
        view.frame = CGRect(x: 0, y: 0, width: 320, height: 400)
        view.text = String(repeating: "接近章末\n", count: 200)
        view.layoutIfNeeded()
        let bottom = view.contentSize.height - view.bounds.height
        XCTAssertGreaterThan(bottom, 1)
        view.contentOffset.y = bottom - 1
        let controller = ReaderContinuousTextView.AutoScrollController()
        controller.attach(to: view)
        var endings = 0
        controller.start(interval: 3) { endings += 1 }
        controller.advance(timestamp: 0, targetTimestamp: 0.016)
        XCTAssertEqual(view.contentOffset.y, bottom, accuracy: 0.5)
        XCTAssertEqual(endings, 0)
        controller.advance(timestamp: 0.016, targetTimestamp: 0.032)
        controller.advance(timestamp: 0.032, targetTimestamp: 0.048)
        XCTAssertEqual(endings, 1)
        XCTAssertTrue(CATransform3DIsIdentity(view.layer.sublayerTransform))
    }

    func testAutoReadingAccountsForSkippedFramesWithoutCatchingUpAfterLongStalls() {
        var motion = ReaderScrollMotion()
        var visibleY = 0.0
        func tick(_ t: Double) -> Double? {
            let step = motion.advance(visibleOffset: visibleY, viewportHeight: 600, contentHeight: 2_000,
                                      timestamp: t - 0.01, targetTimestamp: t, interval: 3)
            guard case .scroll(let y)? = step else { return nil }
            visibleY = y
            return y
        }
        XCTAssertEqual(tick(1) ?? -1, 1.7, accuracy: 0.001)
        XCTAssertEqual(tick(1.03) ?? -1, 6.8, accuracy: 0.001)
        XCTAssertNil(tick(1.03))
        // 长停顿后只走本帧的 10ms，不再固定补足 50ms。
        XCTAssertEqual(tick(5) ?? -1, 8.5, accuracy: 0.001)
        XCTAssertEqual(tick(5.01) ?? -1, 10.2, accuracy: 0.001)
    }

    func testAutoReadingStaysConsistentAroundFiftyMillisecondGaps() {
        var motion = ReaderScrollMotion()
        var y = 0.0
        for target in [1.0, 1.05, 1.1, 1.15, 1.20001, 1.25] {
            let step = motion.advance(visibleOffset: y, viewportHeight: 600, contentHeight: 2_000,
                                      timestamp: target - 1.0 / 60, targetTimestamp: target, interval: 3)
            guard case .scroll(let next)? = step else { return XCTFail("应继续滚动") }
            if target > 1 { XCTAssertEqual(next - y, 8.5, accuracy: 0.005) }
            y = next
        }
    }

    func testContinuousAutoScrollClampsAtChapterEndAndRejectsInvalidTiming() {
        XCTAssertEqual(
            ReaderAutoScroll.advance(offset: 1_390, viewportHeight: 600, contentHeight: 2_000, elapsed: 0.5, interval: 3),
            .scroll(to: 1_400)
        )
        XCTAssertEqual(
            ReaderAutoScroll.advance(offset: 1_400, viewportHeight: 600, contentHeight: 2_000, elapsed: 0.5, interval: 3),
            .chapterEnd
        )
        XCTAssertEqual(
            ReaderAutoScroll.advance(offset: 0, viewportHeight: 600, contentHeight: 400, elapsed: 0.5, interval: 3),
            .chapterEnd
        )
        XCTAssertNil(ReaderAutoScroll.advance(offset: 0, viewportHeight: 600, contentHeight: 2_000, elapsed: 0, interval: 3))
        XCTAssertNil(ReaderAutoScroll.advance(offset: 0, viewportHeight: 600, contentHeight: 2_000, elapsed: -0.1, interval: 3))
        XCTAssertNil(ReaderAutoScroll.advance(offset: 0, viewportHeight: 600, contentHeight: 2_000, elapsed: .infinity, interval: 3))
        XCTAssertNil(ReaderAutoScroll.advance(offset: 0, viewportHeight: 600, contentHeight: 2_000, elapsed: .nan, interval: 3))
        XCTAssertNil(ReaderAutoScroll.advance(offset: 0, viewportHeight: 600, contentHeight: 2_000, elapsed: 0.5, interval: .leastNonzeroMagnitude))
        XCTAssertNil(ReaderAutoScroll.advance(offset: 0, viewportHeight: 600, contentHeight: 2_000, elapsed: 0.5, interval: 0))
        XCTAssertNil(ReaderAutoScroll.advance(offset: 0, viewportHeight: 0, contentHeight: 2_000, elapsed: 0.5, interval: 3))
        XCTAssertNil(ReaderAutoScroll.advance(offset: 0, viewportHeight: 600, contentHeight: 0, elapsed: 0.5, interval: 3))
        XCTAssertEqual(
            ReaderAutoScroll.advance(offset: -100, viewportHeight: 600, contentHeight: 2_000, elapsed: 0.5, interval: 3),
            .scroll(to: 85)
        )
    }

    func testHorizontalPageTurnMapsBothSwipeDirections() {
        XCTAssertEqual(
            ReaderPageSwipe.direction(translation: CGSize(width: 96, height: 4), for: .horizontal),
            .backward
        )
        XCTAssertEqual(
            ReaderPageSwipe.direction(translation: CGSize(width: -96, height: 4), for: .horizontal),
            .forward
        )
        XCTAssertNil(
            ReaderPageSwipe.direction(translation: CGSize(width: -71, height: 0), for: .horizontal)
        )
        XCTAssertNil(
            ReaderPageSwipe.direction(translation: CGSize(width: 0, height: -96), for: .horizontal)
        )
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

    func testDiskRestoresBookmarksAndSupportsOlderEmptyLibrary() throws {
        let root = try temporaryFolder()
        let disk = LibraryDisk(root: root)
        let book = try disk.store(
            ImportedBook(title: "山海", author: nil, format: .txt, chapters: [
                BookChapter(title: "第一章", paragraphs: ["风吹过山口"])
            ])
        )
        let position = ReadingPosition(chapter: 0, paragraph: 0)
        let bookmark = ReadingBookmark(
            position: position,
            excerpt: "风吹过山口"
        )

        XCTAssertTrue(try disk.loadBookmarks(for: book.id).isEmpty)

        try disk.saveBookmarks([bookmark], for: book.id)

        let reopened = LibraryDisk(root: root)
        XCTAssertEqual(try reopened.loadBookmarks(for: book.id), [bookmark])
    }

    @MainActor
    func testLibraryAddsDeduplicatesAndDeletesBookmarks() throws {
        let root = try temporaryFolder()
        let disk = LibraryDisk(root: root)
        let book = try disk.store(
            ImportedBook(title: "山海", author: nil, format: .txt, chapters: [
                BookChapter(title: "第一章", paragraphs: ["第一段", "第二段"])
            ])
        )
        try disk.saveIndex([book])
        let library = LibraryStore(disk: disk)
        let position = ReadingPosition(chapter: 0, paragraph: 1)

        let first = try library.addBookmark(at: position, excerpt: "第二段", for: book.id)
        let duplicate = try library.addBookmark(at: position, excerpt: "第二段", for: book.id)

        XCTAssertEqual(duplicate, first)
        XCTAssertEqual(try library.bookmarks(for: book.id), first)
        let bookmark = try XCTUnwrap(first.first)

        try library.deleteBookmark(bookmark.id, for: book.id)

        let reopened = LibraryStore(disk: disk)
        XCTAssertTrue(try reopened.bookmarks(for: book.id).isEmpty)
    }

    func testReadingPositionDecodesOlderIndex() throws {
        let legacy = Data(#"{"chapter":1,"paragraph":4}"#.utf8)
        let decoder = JSONDecoder()
        XCTAssertEqual(try decoder.decode(ReadingPosition.self, from: legacy), ReadingPosition(chapter: 1, paragraph: 4))
        let encoded = try JSONEncoder().encode(ReadingPosition(chapter: 1, paragraph: 4))
        XCTAssertEqual(try decoder.decode(ReadingPosition.self, from: encoded), ReadingPosition(chapter: 1, paragraph: 4))
    }

    func testReadingPositionRestoresPageOffsetAndDefaultsOlderRecordsToParagraphStart() throws {
        let decoder = JSONDecoder()
        let legacy = Data(#"{"chapter":2,"paragraph":3}"#.utf8)
        let paginated = Data(#"{"chapter":2,"paragraph":3,"offset":128}"#.utf8)

        XCTAssertEqual(
            try decoder.decode(ReadingPosition.self, from: legacy),
            ReadingPosition(chapter: 2, paragraph: 3, offset: 0)
        )
        XCTAssertEqual(
            try decoder.decode(ReadingPosition.self, from: paginated),
            ReadingPosition(chapter: 2, paragraph: 3, offset: 128)
        )
    }

    func testReaderPaginationKeepsLongParagraphTextAcrossPages() {
        let paragraph = String(repeating: "山海", count: 300)
        let configuration = ReaderPaginationConfiguration(
            chapter: 2,
            width: 140,
            height: 90,
            fontStyle: .system,
            fontSize: 14,
            textColor: ReaderColorComponents(red: 0, green: 0, blue: 0),
            lineSpacing: 3,
            paragraphSpacing: 8
        )

        let pages = ReaderPagination.makePages(
            input: ReaderPaginationInput(paragraphs: [paragraph], configuration: configuration)
        )

        XCTAssertGreaterThan(pages.count, 1)
        XCTAssertEqual(pages.map(\.text).joined(), paragraph)
        XCTAssertEqual(pages.dropFirst().first?.position.offset, pages[0].text.utf16.count)
    }

    func testContinuousReadingCannotPostponeProgressForever() {
        let start = ContinuousClock().now
        var window = ReaderSaveWindow()
        for tick in 0...24 {
            window.record(at: start.advanced(by: .milliseconds(tick * 400)))
        }
        XCTAssertEqual(window.delay(at: start.advanced(by: .milliseconds(9750))), .milliseconds(250))
        window.record(at: start.advanced(by: .seconds(10)))
        XCTAssertEqual(window.delay(at: start.advanced(by: .seconds(10))), .zero)
        window = ReaderSaveWindow()
        window.record(at: start)
        window.record(at: start.advanced(by: .milliseconds(250)))
        XCTAssertEqual(window.delay(at: start.advanced(by: .milliseconds(500))), .milliseconds(250))
        XCTAssertEqual(window.delay(at: start.advanced(by: .seconds(1))), .zero)
    }

    func testSlowAutoReadingDoesNotTreatTimeOnOneLineAsAPause() {
        let start = ContinuousClock().now
        var window = ReaderSaveWindow()
        window.record(at: start)
        let firstLine = start.advanced(by: .milliseconds(1200))
        XCTAssertEqual(window.delay(at: firstLine, isAutoScrolling: true), .milliseconds(8800))
        window.record(at: firstLine)
        XCTAssertEqual(window.delay(at: firstLine, isAutoScrolling: false), .milliseconds(500))
        XCTAssertEqual(window.delay(at: start.advanced(by: .seconds(10)), isAutoScrolling: true), .zero)
    }

    func testPageLookupFindsLastStartNotAfterBookmark() {
        let pages = [(0, 0), (0, 24), (1, 0), (5, 4)].enumerated().map { index, start in
            ReaderPaginationPage(id: index, position: ReadingPosition(chapter: 2, paragraph: start.0, offset: start.1),
                                 utf16Range: index..<(index + 1), text: "页")
        }
        for (paragraph, offset, expected) in [(0, 0, 0), (0, 23, 0), (0, 24, 1), (1, 0, 2), (5, 3, 2), (5, 4, 3), (9, 0, 3)] {
            let location = ReadingPosition(chapter: 2, paragraph: paragraph, offset: offset)
            XCTAssertEqual(ReaderPagination.pageIndex(for: location, in: pages), expected)
        }
        XCTAssertEqual(ReaderPagination.pageIndex(for: ReadingPosition(), in: []), 0)
    }

    func testResizingPageKeepsOriginalTextAnchorAndRejectsEndSentinel() {
        let paragraphs = [String(repeating: "字", count: 300)]
        let original = ReadingPosition(chapter: 2, offset: 100)
        let start = ReadingPosition(chapter: 2)
        let restored = ReaderPagination.readingAnchor(original, pageStart: start, paragraphs: paragraphs)
        XCTAssertEqual(restored, original, "边距变窄后原位置落到第一页，不能把进度重置到段首")
        let pages = [0, 100, 200].enumerated().map { i, offset in
            ReaderPaginationPage(id: i, position: ReadingPosition(chapter: 2, offset: offset),
                                 utf16Range: offset..<(offset + 100), text: String(repeating: "字", count: 100))
        }
        XCTAssertEqual(ReaderPagination.pageIndex(for: restored, in: pages), 1)
        let end = ReadingPosition(chapter: 2, paragraph: .max, offset: .max)
        XCTAssertEqual(ReaderPagination.readingAnchor(end, pageStart: pages[2].position, paragraphs: paragraphs), pages[2].position)
        let invalid = ReadingPosition(chapter: 2, offset: 301)
        XCTAssertEqual(ReaderPagination.readingAnchor(invalid, pageStart: pages[2].position, paragraphs: paragraphs), pages[2].position)
    }

    func testLongMixedChapterKeepsTextAndReversiblePageStarts() {
        let paragraphs = Array(repeating: ["甲😀乙", "", "第二段\n另起一行", "长段落"], count: 100).flatMap { $0 }
        let configuration = ReaderPaginationConfiguration(
            chapter: 3, width: 150, height: 90, fontStyle: .system, fontSize: 16,
            textColor: ReaderColorComponents(red: 0, green: 0, blue: 0), lineSpacing: 3, paragraphSpacing: 5
        )
        let pages = ReaderPagination.makePages(input: ReaderPaginationInput(paragraphs: paragraphs, configuration: configuration))
        XCTAssertGreaterThan(pages.count, 10)
        XCTAssertEqual(pages.map(\.text).joined(), paragraphs.joined(separator: "\n"))
        for (index, page) in pages.enumerated() {
            XCTAssertEqual(page.id, index)
            XCTAssertEqual(ReaderTextPositionMap.utf16Offset(for: page.position, paragraphs: paragraphs), page.utf16Range.lowerBound)
            XCTAssertEqual(ReaderPagination.pageIndex(for: page.position, in: pages), index)
        }
    }

    func testPaginationOnlyAcceptsTheLatestGeneration() {
        XCTAssertTrue(ReaderPagination.shouldApplyResult(generation: 3, currentGeneration: 3))
        XCTAssertFalse(ReaderPagination.shouldApplyResult(generation: 2, currentGeneration: 3))
    }

    func testContinuousChapterLoadResultSeparatesContentFromReadFailure() {
        XCTAssertEqual(ReaderChapterLoadResult(paragraphs: ["正文"], error: nil).paragraphs, ["正文"])
        XCTAssertEqual(ReaderChapterLoadResult(paragraphs: nil, error: "读取失败").error, "读取失败")
    }

    func testReaderTextRenderKeyChangesWhenRenderedContentOrStyleChanges() {
        let base = ReaderTextRenderKey(
            chapter: 1,
            renderGeneration: 0,
            fontStyle: "serif",
            fontSize: 20,
            textColorHex: "#292722",
            lineSpacing: 9,
            paragraphSpacing: 18,
            pageInset: 24,
            highlight: nil
        )
        let sameContent = ReaderTextRenderKey(
            chapter: 1,
            renderGeneration: 0,
            fontStyle: "serif",
            fontSize: 20,
            textColorHex: "#292722",
            lineSpacing: 9,
            paragraphSpacing: 18,
            pageInset: 24,
            highlight: nil
        )
        let changedHighlight = ReaderTextRenderKey(
            chapter: 1,
            renderGeneration: 0,
            fontStyle: "serif",
            fontSize: 20,
            textColorHex: "#292722",
            lineSpacing: 9,
            paragraphSpacing: 18,
            pageInset: 24,
            highlight: ReaderSearchHighlight(position: ReadingPosition(chapter: 1, paragraph: 1, offset: 2), length: 3)
        )
        let changedFont = ReaderTextRenderKey(
            chapter: 1,
            renderGeneration: 0,
            fontStyle: "serif",
            fontSize: 21,
            textColorHex: "#292722",
            lineSpacing: 9,
            paragraphSpacing: 18,
            pageInset: 24,
            highlight: nil
        )

        XCTAssertEqual(base, sameContent)
        XCTAssertNotEqual(base, changedHighlight)
        XCTAssertNotEqual(base, changedFont)
    }

    func testScrollPositionCoalescerEmitsOnlyTheLatestPendingPosition() {
        var coalescer = ReaderScrollPositionCoalescer(initialPosition: ReadingPosition(chapter: 0, paragraph: 0))
        coalescer.enqueue(ReadingPosition(chapter: 0, paragraph: 0, offset: 1))
        coalescer.enqueue(ReadingPosition(chapter: 0, paragraph: 0, offset: 12))
        coalescer.enqueue(ReadingPosition(chapter: 0, paragraph: 1, offset: 4))

        XCTAssertEqual(coalescer.takePending(), ReadingPosition(chapter: 0, paragraph: 1, offset: 4))
        XCTAssertNil(coalescer.takePending())

        coalescer.enqueue(ReadingPosition(chapter: 0, paragraph: 1, offset: 4))
        XCTAssertNil(coalescer.takePending())
    }

    func testScrollPositionCoalescerDropsPendingPositionWhenScrollReturnsToLastEmission() {
        let initial = ReadingPosition(chapter: 0, paragraph: 0, offset: 12)
        var coalescer = ReaderScrollPositionCoalescer(initialPosition: initial)
        coalescer.enqueue(ReadingPosition(chapter: 0, paragraph: 0, offset: 20))
        coalescer.enqueue(initial)

        XCTAssertNil(coalescer.takePending())
    }

    func testScrollPositionCoalescerResetsForANewDocument() {
        var coalescer = ReaderScrollPositionCoalescer(initialPosition: ReadingPosition(chapter: 0, paragraph: 4))
        coalescer.reset(to: ReadingPosition(chapter: 1, paragraph: 0))
        coalescer.enqueue(ReadingPosition(chapter: 1, paragraph: 0))

        XCTAssertNil(coalescer.takePending())
        coalescer.enqueue(ReadingPosition(chapter: 1, paragraph: 1, offset: 2))
        XCTAssertEqual(coalescer.takePending(), ReadingPosition(chapter: 1, paragraph: 1, offset: 2))
    }

    func testContinuousPositionMappingUsesUTF16AcrossEmojiAndParagraphs() {
        let paragraphs = ["甲😀乙", "第二段", "正文\n续行"]
        XCTAssertEqual(ReaderTextPositionMap.documentText(paragraphs: paragraphs), "甲😀乙\n第二段\n正文\n续行")
        XCTAssertEqual(
            ReaderTextPositionMap.position(forUTF16Offset: 3, paragraphs: paragraphs, chapter: 2),
            ReadingPosition(chapter: 2, paragraph: 0, offset: 3)
        )
        XCTAssertEqual(
            ReaderTextPositionMap.position(forUTF16Offset: 4, paragraphs: paragraphs, chapter: 2),
            ReadingPosition(chapter: 2, paragraph: 0, offset: 4)
        )
        XCTAssertEqual(
            ReaderTextPositionMap.position(forUTF16Offset: 5, paragraphs: paragraphs, chapter: 2),
            ReadingPosition(chapter: 2, paragraph: 1)
        )
        XCTAssertEqual(
            ReaderTextPositionMap.utf16Offset(for: ReadingPosition(chapter: 2, paragraph: 1, offset: 2), paragraphs: paragraphs),
            7
        )
        XCTAssertEqual(
            ReaderTextPositionMap.position(forUTF16Offset: 13, paragraphs: paragraphs, chapter: 2),
            ReadingPosition(chapter: 2, paragraph: 2, offset: 4)
        )
        XCTAssertEqual(
            ReaderTextPositionMap.position(forUTF16Offset: 5, paragraphs: ["甲😀乙", "第二段"], chapter: 2),
            ReadingPosition(chapter: 2, paragraph: 1, offset: 0)
        )
    }

    func testBookSearchFindsCaseInsensitiveMatchesInBookOrder() {
        let chapters = [["Apple apple", "😀APPLE"], ["中Apple文", "另一段"]]
        let results = BookSearch.search(query: "apple", chapters: chapters, chapterTitles: ["第一章", "第二章"])

        XCTAssertEqual(results.map(\.position), [
            ReadingPosition(chapter: 0, paragraph: 0, offset: 0),
            ReadingPosition(chapter: 0, paragraph: 0, offset: 6),
            ReadingPosition(chapter: 0, paragraph: 1, offset: 2),
            ReadingPosition(chapter: 1, paragraph: 0, offset: 1)
        ])
        XCTAssertEqual(results.map(\.matchLength), [5, 5, 5, 5])
        XCTAssertEqual(results.last?.chapterTitle, "第二章")
        XCTAssertEqual(results.last?.excerpt, "中Apple文")
        XCTAssertEqual(results[1].snippet().text, "Apple apple")
        XCTAssertEqual(results[1].snippet().matchRange, 6..<11)
        XCTAssertEqual(results[2].snippet().matchRange, 2..<7)
        XCTAssertTrue(BookSearch.search(query: " \n\t", chapters: chapters, chapterTitles: []).isEmpty)
    }

    func testBookSearchWaitsBeforeReadingChaptersAndPreservesMatchPositions() async throws {
        let chapters = [["Apple apple", "😀APPLE"], ["中Apple文", "另一段"]]
        var reads: [Int] = []
        var didWait = false
        let results = try await BookSearch.run(
            query: " apple ",
            chapterTitles: ["第一章", "第二章"],
            sleep: { delay in
                XCTAssertEqual(delay, .milliseconds(250))
                XCTAssertTrue(reads.isEmpty)
                didWait = true
            },
            loadChapter: { index in
                XCTAssertTrue(didWait)
                reads.append(index)
                return chapters[index]
            }
        )

        XCTAssertEqual(reads, [0, 1])
        XCTAssertEqual(results.map(\.position), [
            ReadingPosition(chapter: 0, paragraph: 0, offset: 0),
            ReadingPosition(chapter: 0, paragraph: 0, offset: 6),
            ReadingPosition(chapter: 0, paragraph: 1, offset: 2),
            ReadingPosition(chapter: 1, paragraph: 0, offset: 1)
        ])
        XCTAssertEqual(results.map(\.matchLength), [5, 5, 5, 5])
        XCTAssertEqual(results.last?.chapterTitle, "第二章")
        XCTAssertEqual(results.last?.excerpt, "中Apple文")
    }

    func testBookSearchDoesNotReadWhenDelayIsCancelled() async {
        do {
            _ = try await BookSearch.run(
                query: "关键词",
                chapterTitles: ["第一章"],
                sleep: { _ in throw CancellationError() },
                loadChapter: { _ in
                    XCTFail("延迟取消后不应读取章节")
                    return []
                }
            )
            XCTFail("应向上传递取消错误")
        } catch is CancellationError {
        } catch {
            XCTFail("收到非取消错误：\(error)")
        }
    }

    func testBookSearchStopsReadingAfterCancellationDuringScan() async {
        let scan = Task {
            var reads: [Int] = []
            do {
                _ = try await BookSearch.run(
                    query: "关键词",
                    chapterTitles: ["第一章", "第二章"],
                    sleep: { _ in },
                    loadChapter: { index in
                        reads.append(index)
                        withUnsafeCurrentTask { $0?.cancel() }
                        return ["关键词"]
                    }
                )
                XCTFail("取消后不应返回部分搜索结果")
            } catch is CancellationError {
            } catch {
                XCTFail("收到非取消错误：\(error)")
            }
            return reads
        }

        let reads = await scan.value
        XCTAssertEqual(reads, [0])
    }

    func testBookSearchSkipsDelayAndReadForWhitespace() async throws {
        let results = try await BookSearch.run(
            query: " \n\t",
            chapterTitles: ["第一章"],
            sleep: { _ in XCTFail("空白查询不应等待") },
            loadChapter: { _ in
                XCTFail("空白查询不应读取章节")
                return []
            }
        )

        XCTAssertTrue(results.isEmpty)
    }

    func testBookSearchPropagatesReadFailureWithoutScanningRemainingChapters() async throws {
        enum ReadError: Error, Equatable { case missingChapter }

        let titles = ["第一章", "第二章", "第三章"]
        var reads: [Int] = []
        do {
            _ = try await BookSearch.run(
                query: "关键词",
                chapterTitles: titles,
                sleep: { _ in },
                loadChapter: { index in
                    reads.append(index)
                    if index == 1 { throw ReadError.missingChapter }
                    return ["关键词"]
                }
            )
            XCTFail("章节读取失败后不应返回不完整的结果")
        } catch {
            XCTAssertEqual(error as? ReadError, .missingChapter)
        }
        XCTAssertEqual(reads, [0, 1])

        reads.removeAll()
        let retry = try await BookSearch.run(query: "关键词", chapterTitles: titles, sleep: { _ in }) { index in
            reads.append(index)
            return ["关键词"]
        }
        XCTAssertEqual(reads, [0, 1, 2])
        XCTAssertEqual(retry.map(\.position.chapter), [0, 1, 2])
    }

    func testBookSearchRejectsResultsForChangedOrClearedQueryBeforeGenerationChanges() {
        let input = BookSearchInput(query: "apple", bookID: UUID(), chapterTitles: ["第一章"])
        XCTAssertTrue(input.matches(query: " apple "))
        XCTAssertFalse(input.matches(query: "apples"))
        XCTAssertFalse(input.matches(query: ""))
        XCTAssertFalse(input.matches(query: " \n\t"))
    }

    func testSearchHighlightClipsTheMatchToTheVisibleTextRange() {
        let paragraphs = ["甲😀", "北冥有鱼"]
        let highlight = ReaderSearchHighlight(position: ReadingPosition(chapter: 1, paragraph: 1), length: 4)

        XCTAssertEqual(highlight.range(in: paragraphs, visibleRange: 2..<6), NSRange(location: 2, length: 2))
        XCTAssertEqual(highlight.range(in: paragraphs, visibleRange: 6..<8), NSRange(location: 0, length: 2))
        XCTAssertNil(highlight.range(in: paragraphs, visibleRange: 0..<4))
        XCTAssertNil(highlight.range(in: paragraphs, visibleRange: 8..<12))
    }

    func testReaderSearchReturnPositionPreservesFirstLocationUntilRestored() {
        var state = ReaderSearchReturnState()
        let original = ReadingPosition(chapter: 1, paragraph: 2, offset: 8)
        state.beginSearch(from: original)
        state.beginSearch(from: ReadingPosition(chapter: 4, paragraph: 0))

        XCTAssertEqual(state.returnPosition, original)
        XCTAssertEqual(state.takeReturnPosition(), original)
        XCTAssertNil(state.returnPosition)
    }

    func testDirectoryProgressIsOneBasedAndHandlesEmptyChapter() {
        XCTAssertEqual(ReaderDirectoryProgress.label(paragraph: 4, paragraphCount: 20), "第 5 / 20 段")
        XCTAssertNil(ReaderDirectoryProgress.label(paragraph: 0, paragraphCount: 0))
    }

    func testReaderKeepsCommittedPagesUntilReplacementIsReady() {
        let committed = [ReaderPaginationPage(
            id: 0, position: ReadingPosition(chapter: 0), utf16Range: 0..<4, text: "当前正文"
        )]
        let replacement = [ReaderPaginationPage(
            id: 0, position: ReadingPosition(chapter: 1), utf16Range: 0..<3, text: "新排版"
        )]

        XCTAssertEqual(
            ReaderPageDisplay.pages(committed: committed, pending: replacement, replacementIsReady: false),
            committed
        )
        XCTAssertEqual(
            ReaderPageDisplay.pages(committed: committed, pending: replacement, replacementIsReady: true),
            replacement
        )
    }

    @MainActor
    func testHostedPageTurnsActuallyMoveOnScreen() async throws {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else {
            throw XCTSkip("需要前台 iOS 测试窗口")
        }
        guard !UIAccessibility.isReduceMotionEnabled else { throw XCTSkip("系统已要求禁用动画") }
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true; window.rootViewController = nil }
        func findContainer(in view: UIView) -> ReaderPageTurnView.PageTurnContainer? {
            if let container = view as? ReaderPageTurnView.PageTurnContainer { return container }
            for child in view.subviews {
                if let found = findContainer(in: child) { return found }
            }
            return nil
        }
        for style in [ReaderTurnStyle.pageCurl, .cover, .slide] {
            func page(_ sequence: Int) -> ReaderPageTurnView {
                ReaderPageTurnView(text: NSAttributedString(string: sequence == 0 ? "旧页" : "新页"),
                                   backgroundColor: .white, pageInset: 24, turnSequence: sequence,
                                   style: style, isForward: true)
            }
            let host = UIHostingController(rootView: page(0))
            window.rootViewController = host
            window.isHidden = false
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(80))
            let container = try XCTUnwrap(findContainer(in: host.view))
            let old = try XCTUnwrap(container.subviews.first)
            XCTAssertGreaterThan(container.bounds.width, 1)
            host.rootView = page(1)
            // 只在实际渲染层上观察中间帧，不能用“动画对象已创建”代替动画可见。
            var sawMotion = false
            for _ in 0..<50 {
                try await Task.sleep(for: .milliseconds(12))
                guard let incoming = container.subviews.first(where: { $0 !== old }),
                      let a = old.layer.presentation()?.transform,
                      let b = incoming.layer.presentation()?.transform else { continue }
                switch style {
                case .pageCurl: sawMotion = abs(a.m13) > 0.05 && abs(a.m11) > 0.05
                case .cover: sawMotion = abs(a.m41) < 1 && b.m41 > 1 && b.m41 < container.bounds.width - 1
                case .slide: sawMotion = a.m41 < -1 && b.m41 > 1
                default: break
                }
                if sawMotion { break }
            }
            XCTAssertTrue(sawMotion, "\(style.title)未观察到预期中间帧")
            try await Task.sleep(for: .milliseconds(550))
            XCTAssertEqual(container.subviews.count, 1)
            XCTAssertEqual((container.subviews.first as? UITextView)?.text, "新页")
        }
    }

    @MainActor
    func testPageTurnContainerUsesDifferentLayersForEachEffect() throws {
        for forward in [true, false] {
            for style in [ReaderTurnStyle.pageCurl, .cover, .slide, .none] {
                let container = ReaderPageTurnView.PageTurnContainer(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
                func display(_ sequence: Int) {
                    // 相邻页面可能正文相同；页码改变仍应按模式翻页。
                    container.display(ReaderPageTurnView(
                        text: NSAttributedString(string: "相同正文"), backgroundColor: .white,
                        pageInset: 24, turnSequence: sequence, style: style, isForward: forward
                    ), reduceMotion: false)
                }
                display(0)
                let oldPage = try XCTUnwrap(container.subviews.first)
                display(1)
                if style == .none {
                    XCTAssertEqual(container.subviews.count, 1)
                    XCTAssertTrue(oldPage.layer.animationKeys()?.isEmpty ?? true)
                    continue
                }

                let newPage = try XCTUnwrap(container.subviews.first { $0 !== oldPage })
                let incoming = newPage.layer.animation(forKey: "readerTurn.transform") as? CABasicAnimation
                let outgoing = oldPage.layer.animation(forKey: "readerTurn.transform")
                if style == .pageCurl {
                    XCTAssertTrue(container.subviews.first === newPage)
                    XCTAssertNil(incoming)
                    XCTAssertTrue(outgoing is CAKeyframeAnimation)
                    XCTAssertEqual(oldPage.layer.anchorPoint.x, forward ? 0 : 1)
                } else {
                    let from = try XCTUnwrap(incoming?.fromValue as? NSValue)
                    XCTAssertEqual(from.caTransform3DValue.m41, forward ? 320 : -320)
                    if style == .slide {
                        let slide = try XCTUnwrap(outgoing as? CABasicAnimation)
                        let to = try XCTUnwrap(slide.toValue as? NSValue)
                        XCTAssertEqual(to.caTransform3DValue.m41, forward ? -320 : 320)
                    } else {
                        XCTAssertNil(outgoing)
                    }
                }
                container.bounds.size.height = 440
                container.layoutSubviews()
                XCTAssertEqual(container.subviews.count, 2, "仅高度变化不应取消已经开始的翻页")
                container.settleTurn()
                XCTAssertEqual(container.subviews.count, 1)
                XCTAssertTrue(newPage.layer.animationKeys()?.isEmpty ?? true)
            }
        }
    }

    @MainActor
    func testRestylingIncomingTextDoesNotEndTurnBeforeNextFrame() throws {
        for style in [ReaderTurnStyle.pageCurl, .cover, .slide] {
            let container = ReaderPageTurnView.PageTurnContainer(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
            func display(_ sequence: Int, _ text: String, _ color: UIColor, reduced: Bool = false) {
                container.display(ReaderPageTurnView(
                    text: NSAttributedString(string: text, attributes: [.foregroundColor: color]),
                    backgroundColor: .white, pageInset: 24, turnSequence: sequence,
                    style: style, isForward: true
                ), reduceMotion: reduced)
            }
            display(0, "旧页", .black)
            let old = try XCTUnwrap(container.subviews.first)
            display(1, "新页", .black)
            let incoming = try XCTUnwrap(container.subviews.first { $0 !== old } as? UITextView)
            display(1, "新页", .blue)
            display(1, "新页", .blue)
            XCTAssertEqual(container.subviews.count, 2, style.title)
            XCTAssertTrue(old.superview === container)
            XCTAssertTrue(incoming.superview === container)
            XCTAssertEqual(incoming.attributedText.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor, .blue)
            let moving = style == .pageCurl ? old : incoming
            XCTAssertNotNil(moving.layer.animation(forKey: "readerTurn.transform"), style.title)
            display(1, "新页", .blue, reduced: true)
            XCTAssertEqual(container.subviews.count, 1)
            XCTAssertNil(moving.layer.animation(forKey: "readerTurn.transform"))
        }
    }

    @MainActor
    func testJumpDuringTurnReplacesThePageWithoutAnimatingAgain() {
        let container = ReaderPageTurnView.PageTurnContainer(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        for (sequence, text) in [(0, "旧页"), (1, "新页"), (1, "搜索定位")] {
            container.display(ReaderPageTurnView(
                text: NSAttributedString(string: text), backgroundColor: .white, pageInset: 24,
                turnSequence: sequence, style: .slide, isForward: true
            ), reduceMotion: false)
        }
        XCTAssertEqual(container.subviews.count, 1)
        XCTAssertEqual((container.subviews.first as? UITextView)?.text, "搜索定位")
        XCTAssertNil(container.subviews.first?.layer.animation(forKey: "readerTurn.transform"))
    }

    func testContinuousChapterOffsetIndexMatchesExistingUTF16Mapping() {
        let paragraphs = ["甲😀乙", "", "第二段", "里\n外", ""]
        let index = ReaderChapterOffsetIndex(paragraphs: paragraphs)
        for offset in -1...20 {
            XCTAssertEqual(
                index.position(forUTF16Offset: offset, chapter: 5),
                ReaderTextPositionMap.position(forUTF16Offset: offset, paragraphs: paragraphs, chapter: 5),
                "UTF-16 偏移 \(offset)"
            )
        }
        XCTAssertEqual(index.position(forUTF16Offset: 6, chapter: 5), ReadingPosition(chapter: 5, paragraph: 2))
        let largeIndex = ReaderChapterOffsetIndex(paragraphs: Array(repeating: "😀", count: 10_000))
        XCTAssertEqual(
            largeIndex.position(forUTF16Offset: 29_998, chapter: 8),
            ReadingPosition(chapter: 8, paragraph: 9_999, offset: 1)
        )
    }

    @MainActor
    func testPageTurnContainerRetainsTextAcrossRapidUpdatesInEachStyle() {
        for style in ReaderTurnStyle.allCases {
            let container = ReaderPageTurnView.PageTurnContainer(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
            container.layoutIfNeeded()
            for (sequence, text) in ["第一页", "第二页", "第三页"].enumerated() {
                let page = ReaderPageTurnView(
                    text: NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: 20)]),
                    backgroundColor: .white, pageInset: 24, turnSequence: sequence, style: style, isForward: true
                )
                container.display(page)
                XCTAssertTrue(container.subviews.contains { ($0 as? UITextView)?.text == text }, style.title)
                XCTAssertEqual(container.accessibilityLabel, text, style.title)
            }
            container.settleTurn()
            XCTAssertEqual(container.subviews.count, 1, style.title)
            XCTAssertEqual((container.subviews.first as? UITextView)?.text, "第三页", style.title)
            XCTAssertEqual(container.subviews.first?.layer.anchorPoint, CGPoint(x: 0.5, y: 0.5), style.title)
            XCTAssertEqual(container.subviews.first?.layer.position, CGPoint(x: 160, y: 240), style.title)
            XCTAssertTrue(container.subviews.first?.layer.isDoubleSided ?? false, style.title)
        }
    }

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        return folder
    }
}
