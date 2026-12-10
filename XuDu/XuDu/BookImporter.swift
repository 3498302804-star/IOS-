import Foundation
import CoreFoundation
import ZIPFoundation

enum BookImporterError: LocalizedError {
    case unsupportedFormat
    case unreadableText
    case emptyBook
    case invalidEPUB(String)
    case missingEPUBEntry(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            return "暂不支持这种文件格式"
        case .unreadableText:
            return "无法识别 TXT 文件的文字编码"
        case .emptyBook:
            return "文件中没有可阅读的正文"
        case .invalidEPUB(let reason):
            return "EPUB 文件无效：\(reason)"
        case .missingEPUBEntry(let path):
            return "EPUB 缺少文件：\(path)"
        }
    }
}

enum BookImporter {
    static func read(_ url: URL) throws -> ImportedBook {
        var coordinationError: NSError?
        var result: Result<ImportedBook, Error>?

        NSFileCoordinator(filePresenter: nil).coordinate(
            readingItemAt: url,
            options: [],
            error: &coordinationError
        ) { coordinatedURL in
            result = Result {
                switch coordinatedURL.pathExtension.lowercased() {
                case "txt":
                    return try readTXT(coordinatedURL)
                case "epub":
                    return try readEPUB(coordinatedURL)
                default:
                    throw BookImporterError.unsupportedFormat
                }
            }
        }

        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }

    private static func readTXT(_ url: URL) throws -> ImportedBook {
        let data = try Data(contentsOf: url)
        let text = try decodeText(data)
        let chapters = makeTXTChapters(from: text)

        guard !chapters.isEmpty else {
            throw BookImporterError.emptyBook
        }

        return ImportedBook(
            title: url.deletingPathExtension().lastPathComponent,
            author: nil,
            format: .txt,
            chapters: chapters
        )
    }

    private static func decodeText(_ data: Data) throws -> String {
        if data.starts(with: [0xEF, 0xBB, 0xBF]),
           let text = String(data: data.dropFirst(3), encoding: .utf8) {
            return text
        }

        if data.starts(with: [0xFF, 0xFE]),
           let text = String(data: data.dropFirst(2), encoding: .utf16LittleEndian) {
            return text
        }

        if data.starts(with: [0xFE, 0xFF]),
           let text = String(data: data.dropFirst(2), encoding: .utf16BigEndian) {
            return text
        }

        if let text = String(data: data, encoding: .utf8) {
            return text
        }

        let nullByteCount = data.filter { $0 == 0 }.count
        if data.count.isMultiple(of: 2), nullByteCount > data.count / 4 {
            if let text = String(data: data, encoding: .utf16LittleEndian) {
                return text
            }
            if let text = String(data: data, encoding: .utf16BigEndian) {
                return text
            }
        }

        let gb18030RawValue = CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(0x0632)
        )
        let encodings = [
            String.Encoding(rawValue: UInt(gb18030RawValue)),
            String.Encoding(rawValue: UInt(CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(0x0930)
            )))
        ]
        for encoding in encodings {
            if let text = String(data: data, encoding: encoding), !text.contains("\u{FFFD}") {
                return text
            }
        }

        throw BookImporterError.unreadableText
    }

    private static func makeTXTChapters(from source: String) -> [BookChapter] {
        let normalized = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var chapters: [BookChapter] = []
        var currentTitle = "正文"
        var currentParagraphs: [String] = []

        func finishChapter() {
            let paragraphs = currentParagraphs
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .flatMap(splitLongParagraph)

            guard !paragraphs.isEmpty else { return }
            chapters.append(BookChapter(title: currentTitle, paragraphs: paragraphs))
            currentParagraphs.removeAll(keepingCapacity: true)
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            if isChapterHeading(trimmed) {
                finishChapter()
                currentTitle = trimmed
            } else {
                currentParagraphs.append(trimmed)
            }
        }

        finishChapter()
        return chapters
    }

    private static func splitLongParagraph(_ paragraph: String) -> [String] {
        let characters = Array(paragraph)
        let maximumLength = 900
        guard characters.count > maximumLength else { return [paragraph] }

        return stride(from: 0, to: characters.count, by: maximumLength).map { start in
            let end = min(start + maximumLength, characters.count)
            return String(characters[start..<end])
        }
    }

    private static func isChapterHeading(_ text: String) -> Bool {
        let pattern = #"^\s*(第\s*[0-9０-９一二三四五六七八九十百千万零〇两]+\s*[章节卷部篇回集].*|[Cc]hapter\s+[0-9０-９]+.*|[0-9０-９]{1,4}[、.．]\s*.+)\s*$"#
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return false }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return expression.firstMatch(in: text, range: range) != nil
    }

    private static func readEPUB(_ url: URL) throws -> ImportedBook {
        let archive = try Archive(url: url, accessMode: .read)
        let containerData = try archiveData(at: "META-INF/container.xml", in: archive)
        let containerParser = ContainerParser()

        guard XMLParser(data: containerData).parse(using: containerParser),
              let packagePath = containerParser.rootFilePath else {
            throw BookImporterError.invalidEPUB("找不到 OPF 书目文件")
        }

        let normalizedPackagePath = normalizeArchivePath(packagePath)
        let packageData = try archiveData(at: normalizedPackagePath, in: archive)
        let packageParser = PackageParser()

        guard XMLParser(data: packageData).parse(using: packageParser) else {
            throw BookImporterError.invalidEPUB("无法解析 OPF 书目文件")
        }

        let packageDirectory = (normalizedPackagePath as NSString).deletingLastPathComponent
        var chapters: [BookChapter] = []

        for (index, idref) in packageParser.spineIDs.enumerated() {
            guard let item = packageParser.manifest[idref] else { continue }
            let relativePath = item.href.components(separatedBy: "#").first ?? item.href
            let chapterPath = normalizeArchivePath(joinArchivePath(packageDirectory, relativePath))
            let chapterData = try archiveData(at: chapterPath, in: archive)
            let blocks = XHTMLTextParser.parse(data: chapterData)

            guard !blocks.isEmpty else { continue }
            let heading = blocks.first(where: { $0.isHeading })
            let title = heading?.text ?? "第\(index + 1)章"
            let paragraphs = blocks
                .filter { !$0.isHeading }
                .map(\.text)
                .flatMap(splitLongParagraph)

            guard !paragraphs.isEmpty else { continue }
            chapters.append(BookChapter(title: title, paragraphs: paragraphs))
        }

        guard !chapters.isEmpty else {
            throw BookImporterError.emptyBook
        }

        let fallbackTitle = url.deletingPathExtension().lastPathComponent
        let title = packageParser.title?.isEmpty == false ? packageParser.title! : fallbackTitle
        let author = packageParser.author?.isEmpty == false ? packageParser.author : nil

        return ImportedBook(title: title, author: author, format: .epub, chapters: chapters)
    }

    private static func archiveData(at path: String, in archive: Archive) throws -> Data {
        guard let entry = archive[path] else {
            throw BookImporterError.missingEPUBEntry(path)
        }

        var data = Data()
        try archive.extract(entry) { chunk in
            data.append(chunk)
        }
        return data
    }

    private static func joinArchivePath(_ directory: String, _ path: String) -> String {
        if path.hasPrefix("/") { return path }
        if directory.isEmpty { return path }
        return "\(directory)/\(path)"
    }

    private static func normalizeArchivePath(_ path: String) -> String {
        let decoded = path.removingPercentEncoding ?? path
        var components: [String] = []

        for component in decoded.split(separator: "/") {
            switch component {
            case ".":
                continue
            case "..":
                if !components.isEmpty { components.removeLast() }
            default:
                components.append(String(component))
            }
        }

        return components.joined(separator: "/")
    }
}

private extension XMLParser {
    func parse(using delegate: XMLParserDelegate) -> Bool {
        self.delegate = delegate
        return parse()
    }
}

private final class ContainerParser: NSObject, XMLParserDelegate {
    var rootFilePath: String?

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        guard elementName.lowercased() == "rootfile" else { return }
        rootFilePath = attributeDict["full-path"]
    }
}

private struct ManifestItem {
    let href: String
    let mediaType: String
}

private final class PackageParser: NSObject, XMLParserDelegate {
    var title: String?
    var author: String?
    var manifest: [String: ManifestItem] = [:]
    var spineIDs: [String] = []

    private var currentValueName: String?
    private var currentValue = ""

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let name = localName(elementName, qualifiedName: qName)

        if name == "item", let id = attributeDict["id"], let href = attributeDict["href"] {
            manifest[id] = ManifestItem(
                href: href,
                mediaType: attributeDict["media-type"] ?? ""
            )
        }

        if name == "itemref", let idref = attributeDict["idref"] {
            spineIDs.append(idref)
        }

        if name == "title" || name == "creator" {
            currentValueName = name
            currentValue = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard currentValueName != nil else { return }
        currentValue.append(string)
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let name = localName(elementName, qualifiedName: qName)
        guard name == currentValueName else { return }

        let value = currentValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if name == "title" {
            title = value
        } else if name == "creator" {
            author = value
        }
        currentValueName = nil
        currentValue = ""
    }

    private func localName(_ elementName: String, qualifiedName: String?) -> String {
        let value = qualifiedName ?? elementName
        return value.split(separator: ":").last.map(String.init) ?? value
    }
}

private struct XHTMLBlock {
    let text: String
    let isHeading: Bool
}

private final class XHTMLTextParser: NSObject, XMLParserDelegate {
    private var blocks: [XHTMLBlock] = []
    private var currentText = ""
    private var blockTags: [String] = []
    private var currentIsHeading = false
    private var ignoredDepth = 0

    static func parse(data: Data) -> [XHTMLBlock] {
        let parserDelegate = XHTMLTextParser()
        let parser = XMLParser(data: data)
        parser.delegate = parserDelegate

        guard parser.parse() else {
            return fallbackText(from: data)
        }

        parserDelegate.finishBlock()
        return parserDelegate.blocks
    }

    private static func fallbackText(from data: Data) -> [XHTMLBlock] {
        guard let source = String(data: data, encoding: .utf8) else { return [] }
        let withoutTags = source.replacingOccurrences(
            of: #"<[^>]+>"#,
            with: " ",
            options: .regularExpression
        )
        let value = withoutTags.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return [] }
        return [XHTMLBlock(text: value, isHeading: false)]
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let name = (qName ?? elementName).split(separator: ":").last.map(String.init) ?? elementName

        if name == "script" || name == "style" {
            ignoredDepth += 1
            return
        }
        guard ignoredDepth == 0 else { return }

        if name == "br" {
            currentText.append("\n")
            return
        }

        guard isBlockTag(name) else { return }
        finishBlock()
        blockTags.append(name)
        currentIsHeading = isHeadingTag(name)
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard ignoredDepth == 0 else { return }
        currentText.append(string)
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let name = (qName ?? elementName).split(separator: ":").last.map(String.init) ?? elementName

        if name == "script" || name == "style" {
            ignoredDepth = max(0, ignoredDepth - 1)
            return
        }
        guard ignoredDepth == 0, isBlockTag(name), blockTags.last == name else { return }

        finishBlock()
        blockTags.removeLast()
    }

    private func finishBlock() {
        let value = currentText
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty {
            blocks.append(XHTMLBlock(text: value, isHeading: currentIsHeading))
        }
        currentText = ""
        currentIsHeading = false
    }

    private func isBlockTag(_ name: String) -> Bool {
        ["p", "div", "li", "blockquote", "pre", "h1", "h2", "h3", "h4", "h5", "h6"].contains(name.lowercased())
    }

    private func isHeadingTag(_ name: String) -> Bool {
        ["h1", "h2", "h3", "h4", "h5", "h6"].contains(name.lowercased())
    }
}
