import SwiftUI
import UIKit

struct ReaderView: View {
    let book: Book
    @ObservedObject var library: LibraryStore

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @AppStorage("readerFontSize") private var fontSize = 20.0
    @AppStorage("readerFontStyle") private var fontStyleRawValue = ReaderFontStyle.serif.rawValue
    @AppStorage("readerTheme") private var themeRawValue = ReaderTheme.paper.rawValue
    @AppStorage("readerTextColor") private var textColorHex = "#292722"
    @AppStorage("readerBackgroundColor") private var backgroundColorHex = ""
    @AppStorage("readerTurnStyle") private var turnStyleRawValue = ReaderTurnStyle.cover.rawValue
    @AppStorage("readerBrightness") private var brightness = 0.75
    @AppStorage("readerEyeProtection") private var eyeProtection = false
    @AppStorage("readerAutoAdvanceInterval") private var autoAdvanceInterval = 10.0
    @AppStorage("readerTextLineSpacing") private var textLineSpacing = 0.45
    @AppStorage("readerParagraphSpacing") private var paragraphSpacing = 18.0
    @AppStorage("readerPageInset") private var pageInset = 24.0
    @AppStorage("readerKeepScreenOn") private var keepScreenOn = false
    @AppStorage("readerSingleHandMode") private var singleHandMode = false
    @AppStorage("readerShowReadingStatus") private var showReadingStatus = true
    @AppStorage("readerPullToAddBookmark") private var pullToAddBookmark = true
    @AppStorage("readerNightTextColor") private var nightTextColorHex = "#E7E4DB"
    @AppStorage("readerProgressDisplay") private var progressDisplayRawValue = ReadingProgressDisplay.page.rawValue
    @AppStorage("readerShowPhoneStatusBar") private var showPhoneStatusBar = true

    @State private var paragraphs: [String] = []
    @State private var currentChapter: Int
    @State private var currentParagraph: Int
    @State private var currentOffset: Int
    @State private var currentPageIndex = 0
    @State private var pages: [ReaderPaginationPage] = []
    @State private var pageSize = CGSize.zero
    @State private var isTurningForward = true
    @State private var isPaginating = false
    @State private var paginationGeneration = 0
    @State private var pageLayoutUpdateTask: Task<Void, Never>?
    @State private var paginationWorkerTask: Task<PaginationResult, Never>?
    @State private var readingPositionPersistenceTask: Task<Void, Never>?
    @State private var isShowingContents = false
    @State private var isShowingSettings = false
    @State private var isShowingBookmarks = false
    @State private var isShowingAddBookmark = false
    @State private var isAutoReading = false
    @State private var isShowingControls = true
    @State private var originalScreenBrightness: CGFloat?
    @State private var readerError: String?
    @State private var currentTime = Date()
    @State private var batteryLevel: Float = -1
    @State private var wasBatteryMonitoringEnabled = false

    private var fontStyle: ReaderFontStyle {
        ReaderFontStyle(rawValue: fontStyleRawValue) ?? .serif
    }

    private var theme: ReaderTheme {
        ReaderTheme(rawValue: themeRawValue) ?? .paper
    }

    private var readerTextColor: Color {
        theme == .dark ? ReaderColors.color(hex: nightTextColorHex) : ReaderColors.color(hex: textColorHex)
    }

    private var readerBackgroundColor: Color {
        if eyeProtection && theme != .dark && theme != .custom {
            return ReaderColors.color(hex: "#E9E6D9")
        }
        if theme == .dark {
            return ReaderColors.color(hex: "#191919")
        }
        if !backgroundColorHex.isEmpty {
            return ReaderColors.color(hex: backgroundColorHex)
        }
        return ReaderColors.color(hex: backgroundHex(for: theme))
    }

    private var turnStyle: ReaderTurnStyle {
        ReaderTurnStyle(rawValue: turnStyleRawValue) ?? .cover
    }

    private var pageAxis: ReaderPageAxis {
        turnStyle.pageTurnAxis
    }

    private var pageLayoutKey: String {
        "\(fontSize)|\(fontStyleRawValue)|\(themeRawValue)|\(textColorHex)|\(nightTextColorHex)|\(backgroundColorHex)|\(eyeProtection)|\(brightness)|\(textLineSpacing)|\(paragraphSpacing)|\(pageInset)|\(showReadingStatus)"
    }

    private var currentReadingPosition: ReadingPosition {
        ReadingPosition(
            chapter: currentChapter,
            paragraph: currentParagraph,
            offset: currentOffset
        )
    }

    private var visiblePageIdentity: String {
        let page = pages[safe: currentPageIndex]
        return "\(page?.position.chapter ?? currentChapter)-\(currentPageIndex)"
    }

    private var visibleAttributedPage: ReaderPage? {
        guard let page = pages[safe: currentPageIndex] else { return nil }
        return ReaderPage(
            id: currentPageIndex,
            position: page.position,
            text: NSAttributedString(
                string: page.text,
                attributes: [
                    .font: fontStyle.uiFont(size: CGFloat(fontSize)),
                    .foregroundColor: UIColor(readerTextColor),
                    .paragraphStyle: readerParagraphStyle
                ]
            )
        )
    }

    private var readerParagraphStyle: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = CGFloat(fontSize * textLineSpacing)
        style.paragraphSpacing = CGFloat(paragraphSpacing)
        return style
    }

    private var progressDisplay: ReadingProgressDisplay {
        ReadingProgressDisplay(rawValue: progressDisplayRawValue) ?? .page
    }

    init(book: Book, library: LibraryStore) {
        self.book = book
        self.library = library
        _currentChapter = State(initialValue: min(
            max(book.position.chapter, 0),
            max(book.chapterCount - 1, 0)
        ))
        _currentParagraph = State(initialValue: max(book.position.paragraph, 0))
        _currentOffset = State(initialValue: max(book.position.offset, 0))
    }

    var body: some View {
        GeometryReader { geometry in
            readerContent(in: geometry.size)
        }
    }

    private func readerContent(in size: CGSize) -> some View {
        let margins = CGFloat(pageInset * 2)
        let statusHeight: CGFloat = showReadingStatus ? 56 : 0
        let availablePageSize = CGSize(
            width: max(size.width - margins, 1),
            height: max(size.height - margins - statusHeight, 1)
        )
        let page = readerPage(size: size, availablePageSize: availablePageSize)
        let navigation = withReaderNavigation(page)
        let presentations = withReaderPresentations(navigation)
        let preferences = withReaderPreferences(presentations)
        return withReaderLifecycle(preferences)
    }

    private func readerPage(size: CGSize, availablePageSize: CGSize) -> some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                if let visibleAttributedPage {
                    ReaderPageContent(page: visibleAttributedPage)
                        .padding(.horizontal, pageInset)
                        .padding(.vertical, pageInset)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .id(visiblePageIdentity)
                        .transition(turnStyle.transition(isForward: isTurningForward))
                } else if isPaginating {
                    ProgressView()
                        .tint(readerTextColor)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()

            if showReadingStatus {
                readingStatus
                    .padding(.horizontal, pageInset)
                    .frame(height: 56)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .contentShape(Rectangle())
        .background(readerBackgroundColor.ignoresSafeArea())
        .onTapGesture { (location: CGPoint) in
            handlePageTap(at: location, size: size)
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: ReaderPageSwipe.minimumDistance).onEnded(handlePageDrag)
        )
        .onChange(of: pageLayoutKey) { _, _ in
            schedulePageLayoutUpdate(debounceNanoseconds: 180_000_000)
        }
        .onAppear { prepareReader(availablePageSize: availablePageSize) }
        .onChange(of: availablePageSize) { _, newSize in
            guard newSize != pageSize else { return }
            pageSize = newSize
            schedulePageLayoutUpdate()
        }
    }

    private func withReaderNavigation(_ content: some View) -> some View {
        content
            .navigationTitle(book.chapterTitles[safe: currentChapter] ?? book.title)
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(true)
            .toolbarBackground(readerBackgroundColor, for: .navigationBar)
            .toolbar(.visible, for: .navigationBar)
            .toolbar(isShowingControls ? .visible : .hidden, for: .bottomBar)
            .toolbar { readerToolbar }
    }

    @ToolbarContentBuilder
    private var readerToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
            }
            .accessibilityLabel("返回书架")
        }

        if isShowingControls {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    isShowingAddBookmark = true
                } label: {
                    Image(systemName: hasCurrentBookmark ? "bookmark.fill" : "bookmark")
                }
                .accessibilityLabel(hasCurrentBookmark ? "已添加此处书签" : "添加书签")

                Menu {
                    Button {
                        isShowingContents = true
                    } label: {
                        Label("目录", systemImage: "list.bullet")
                    }

                    Button {
                        isShowingBookmarks = true
                    } label: {
                        Label("书签", systemImage: "bookmark")
                    }

                    Button {
                        isShowingSettings = true
                    } label: {
                        Label("阅读设置", systemImage: "slider.horizontal.3")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("阅读菜单")
            }
        }

        ToolbarItem(placement: .bottomBar) {
            HStack(spacing: 0) {
                Button {
                    moveChapter(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 44, height: 42)
                }
                .disabled(currentChapter == 0)
                .accessibilityLabel("上一章")

                Spacer()

                Menu {
                    Button {
                        isShowingContents = true
                    } label: {
                        Label("目录", systemImage: "list.bullet")
                    }

                    Button {
                        isShowingBookmarks = true
                    } label: {
                        Label("书签", systemImage: "bookmark")
                    }

                    Button {
                        isShowingSettings = true
                    } label: {
                        Label("设置", systemImage: "slider.horizontal.3")
                    }
                } label: {
                    VStack(spacing: 3) {
                        Text("\(currentChapter + 1) / \(max(book.chapterCount, 1))")
                            .font(.caption.monospacedDigit().weight(.medium))
                        Text(book.chapterTitles[safe: currentChapter] ?? book.title)
                            .font(.caption2)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("目录和阅读设置")

                Spacer()

                Button {
                    moveChapter(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .frame(width: 44, height: 42)
                }
                .disabled(currentChapter >= book.chapterCount - 1)
                .accessibilityLabel("下一章")
            }
            .foregroundStyle(readerTextColor.opacity(0.8))
        }
    }

    private func withReaderPresentations(_ content: some View) -> some View {
        let sheets = content
            .sheet(isPresented: $isShowingContents) {
                ContentsView(book: book, selectedChapter: currentChapter) { chapter in
                    isTurningForward = chapter >= currentChapter
                    show(position: ReadingPosition(chapter: chapter, paragraph: 0))
                    isShowingContents = false
                }
            }
            .sheet(isPresented: $isShowingAddBookmark) {
                AddBookmarkView(
                    isAlreadySaved: hasCurrentBookmark,
                    addBookmark: addBookmark
                )
                .presentationDetents([.height(300)])
                .presentationDragIndicator(.hidden)
            }
            .sheet(isPresented: $isShowingBookmarks) {
                BookmarksView(
                    book: book,
                    bookmarks: library.bookmarks(for: book.id),
                    deleteBookmark: deleteBookmark
                ) { bookmark in
                    isTurningForward = isForward(bookmark.position)
                    show(position: bookmark.position)
                    isShowingBookmarks = false
                }
            }
            .sheet(isPresented: $isShowingSettings) {
                readerSettingsSheet
            }
        return sheets.alert("阅读器出错", isPresented: readerErrorIsPresented) {
            Button("好", role: .cancel) { readerError = nil }
        } message: {
            Text(readerError ?? "")
        }
    }

    private var readerSettingsSheet: some View {
        ReaderSettingsView(
            fontSize: $fontSize,
            fontStyleRawValue: $fontStyleRawValue,
            textColorHex: $textColorHex,
            backgroundColorHex: $backgroundColorHex,
            turnStyleRawValue: $turnStyleRawValue,
            brightness: $brightness,
            eyeProtection: $eyeProtection,
            themeRawValue: $themeRawValue,
            autoAdvanceInterval: $autoAdvanceInterval,
            isAutoReading: $isAutoReading,
            textLineSpacing: $textLineSpacing,
            paragraphSpacing: $paragraphSpacing,
            pageInset: $pageInset,
            keepScreenOn: $keepScreenOn,
            singleHandMode: $singleHandMode,
            showReadingStatus: $showReadingStatus,
            pullToAddBookmark: $pullToAddBookmark,
            nightTextColorHex: $nightTextColorHex,
            progressDisplayRawValue: $progressDisplayRawValue,
            showPhoneStatusBar: $showPhoneStatusBar,
            showContents: showContents
        )
        .presentationDetents([.fraction(0.72), .large])
        .presentationDragIndicator(.visible)
    }

    private var readerErrorIsPresented: Binding<Bool> {
        Binding(
            get: { readerError != nil },
            set: { isPresented in
                if !isPresented { readerError = nil }
            }
        )
    }

    private func withReaderPreferences(_ content: some View) -> some View {
        let display = content
            .onChange(of: brightness) { _, _ in setScreenBrightness() }
            .onChange(of: eyeProtection) { _, _ in setScreenBrightness() }
            .onChange(of: keepScreenOn) { _, enabled in
                UIApplication.shared.isIdleTimerDisabled = enabled
            }
            .onChange(of: showReadingStatus) { _, _ in
                isShowingControls = true
            }
            .statusBarHidden(!showPhoneStatusBar)
        return display
            .onChange(of: themeRawValue) { _, _ in
                syncBackgroundWithTheme()
            }
    }

    private func withReaderLifecycle(_ content: some View) -> some View {
        content
            .onChange(of: scenePhase) { _, newPhase in handleScenePhase(newPhase) }
            .onDisappear(perform: cleanUpReaderState)
            .preferredColorScheme(theme == .dark ? .dark : .light)
            .task(id: isAutoReading ? autoAdvanceInterval : nil) {
                guard isAutoReading else { return }
                while !Task.isCancelled {
                    do {
                        try await Task.sleep(for: .milliseconds(Int64(autoAdvanceInterval * 1_000)))
                    } catch {
                        return
                    }
                    guard !Task.isCancelled else { return }
                    advanceAutoReading()
                    guard isAutoReading else { return }
                }
            }
            .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { now in
                currentTime = now
            }
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in
                batteryLevel = UIDevice.current.batteryLevel
            }
    }

    private func handlePageTap(at location: CGPoint, size: CGSize) {
        let isCenterTap = abs(location.x - size.width / 2) <= size.width * 0.26 &&
            (pageAxis == .vertical
                ? abs(location.y - size.height / 2) <= size.height * 0.2
                : abs(location.y - size.height / 2) <= size.height * 0.42)
        if isCenterTap {
            withAnimation(.easeInOut(duration: 0.2)) {
                isShowingControls.toggle()
            }
        } else if pageAxis == .vertical {
            if location.y > size.height * 0.76 {
                movePage(by: 1)
            } else if location.y < size.height * 0.24 {
                movePage(by: -1)
            } else {
                withAnimation(.easeInOut(duration: 0.2)) { isShowingControls.toggle() }
            }
        } else if singleHandMode {
            movePage(by: 1)
        } else if location.x < size.width * 0.24 {
            movePage(by: -1)
        } else if location.x > size.width * 0.76 {
            movePage(by: 1)
        } else {
            withAnimation(.easeInOut(duration: 0.2)) {
                isShowingControls.toggle()
            }
        }
    }

    private func handlePageDrag(_ value: DragGesture.Value) {
        guard !isPaginating else { return }
        if pageAxis == .horizontal,
           pullToAddBookmark,
           value.startLocation.y <= 72,
           value.startLocation.x <= 72,
           ReaderPageSwipe.direction(translation: value.translation, for: .vertical) == .backward {
            addBookmark()
            return
        }

        let pageDirection = ReaderPageSwipe.direction(translation: value.translation, for: pageAxis)
        if let pageDirection {
            isTurningForward = pageDirection == .forward
            isShowingControls = true
            movePage(by: pageDirection == .forward ? 1 : -1)
        }
    }

    private func prepareReader(availablePageSize: CGSize) {
        originalScreenBrightness = UIScreen.main.brightness
        wasBatteryMonitoringEnabled = UIDevice.current.isBatteryMonitoringEnabled
        UIDevice.current.isBatteryMonitoringEnabled = true
        batteryLevel = UIDevice.current.batteryLevel
        UIApplication.shared.isIdleTimerDisabled = keepScreenOn
        setScreenBrightness()
        pageSize = availablePageSize
        schedulePageLayoutUpdate()
    }

    private func handleScenePhase(_ newPhase: ScenePhase) {
        if newPhase == .background {
            isAutoReading = false
            persistReadingPosition()
            restoreScreenBrightness()
        } else if newPhase == .active {
            UIApplication.shared.isIdleTimerDisabled = keepScreenOn
            setScreenBrightness()
        }
    }

    private var hasCurrentBookmark: Bool {
        library.bookmarks(for: book.id).contains {
            $0.position.chapter == currentChapter &&
                $0.position.paragraph == currentParagraph &&
                $0.position.offset == currentOffset
        }
    }

    private func cleanUpReaderState() {
        isAutoReading = false
        paginationGeneration &+= 1
        isPaginating = false
        pageLayoutUpdateTask?.cancel()
        paginationWorkerTask?.cancel()
        readingPositionPersistenceTask?.cancel()
        persistReadingPosition()
        restoreScreenBrightness()
        UIApplication.shared.isIdleTimerDisabled = false
        UIDevice.current.isBatteryMonitoringEnabled = wasBatteryMonitoringEnabled
    }

    private var readingStatus: some View {
        VStack(spacing: 5) {
            ProgressView(value: currentBookProgress)
                .tint(readerTextColor.opacity(0.78))
            HStack {
                Text(progressDisplay.value(
                    page: currentPageIndex + 1,
                    pageCount: max(pages.count, 1),
                    progress: currentBookProgress
                ))
                Spacer()
                Text(currentTime.formatted(date: .omitted, time: .shortened))
                if batteryLevel >= 0 {
                    Text("\(Int((batteryLevel * 100).rounded()))%")
                }
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(readerTextColor.opacity(0.76))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(readerBackgroundColor.opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
    }

    private var currentBookProgress: Double {
        library.books.first(where: { $0.id == book.id })?.progress ?? book.progress
    }

    private func persistReadingPosition() {
        readingPositionPersistenceTask?.cancel()
        readingPositionPersistenceTask = nil
        library.updatePosition(currentReadingPosition, for: book.id)
    }

    private func show(position: ReadingPosition) {
        guard (0..<max(book.chapterCount, 1)).contains(position.chapter) else { return }
        isTurningForward = isForward(position)
        let sameChapter = position.chapter == currentChapter
        if sameChapter {
            guard !isPaginating else {
                schedulePageLayoutUpdate(targetPosition: position)
                return
            }
            withAnimation(turnStyle.animation) {
                currentParagraph = max(position.paragraph, 0)
                currentOffset = max(position.offset, 0)
                currentPageIndex = pageIndex(for: position)
            }
            persistReadingPosition()
            return
        }

        withAnimation(turnStyle.animation) {
            currentChapter = position.chapter
            currentParagraph = max(position.paragraph, 0)
            currentOffset = max(position.offset, 0)
            currentPageIndex = 0
        }
        schedulePageLayoutUpdate(targetPosition: position)
    }

    private func moveChapter(by offset: Int, openAtEnd: Bool = false) {
        let nextChapter = currentChapter + offset
        guard nextChapter >= 0, nextChapter < book.chapterCount else { return }
        isTurningForward = offset > 0
        withAnimation(turnStyle.animation) {
            currentParagraph = 0
            currentOffset = 0
            currentPageIndex = 0
            currentChapter = nextChapter
        }
        schedulePageLayoutUpdate(shouldLandAtEnd: openAtEnd)
    }

    private func movePage(by offset: Int) {
        guard !isPaginating else { return }
        let nextPage = currentPageIndex + offset
        if pages.indices.contains(nextPage) {
            isTurningForward = offset > 0
            withAnimation(turnStyle.animation) {
                currentPageIndex = nextPage
                updatePosition(from: pages[nextPage].position)
            }
            return
        }

        guard (offset < 0 && currentChapter > 0) ||
                (offset > 0 && currentChapter + 1 < book.chapterCount) else { return }
        moveChapter(by: offset < 0 ? -1 : 1, openAtEnd: offset < 0)
    }

    private func backgroundHex(for theme: ReaderTheme) -> String {
        switch theme {
        case .paper:
            "#FBFAF7"
        case .sepia:
            "#F3ECD9"
        case .sage:
            "#E9EFE5"
        case .blue:
            "#E7EEF4"
        case .rose:
            "#F3E8E5"
        case .dark:
            "#191919"
        case .custom:
            "#FBFAF7"
        }
    }

    private func syncBackgroundWithTheme() {
        guard theme != .custom else { return }
        guard backgroundColorHex != backgroundHex(for: theme) else { return }
        backgroundColorHex = backgroundHex(for: theme)
    }

    private func advanceAutoReading() {
        guard currentPageIndex + 1 < pages.count || currentChapter + 1 < book.chapterCount else {
            isAutoReading = false
            return
        }
        movePage(by: 1)
    }

    private func addBookmark() {
        guard !isPaginating, !hasCurrentBookmark else {
            isShowingAddBookmark = false
            return
        }
        do {
            _ = try library.addBookmark(
                at: ReadingPosition(
                    chapter: currentChapter,
                    paragraph: currentParagraph,
                    offset: currentOffset
                ),
                excerpt: paragraphs[safe: currentParagraph] ?? "",
                for: book.id
            )
            isShowingAddBookmark = false
        } catch {
            readerError = "保存书签失败：\(error.localizedDescription)"
        }
    }

    private func deleteBookmark(_ bookmark: ReadingBookmark) {
        do {
            try library.deleteBookmark(bookmark.id, for: book.id)
        } catch {
            readerError = "删除书签失败：\(error.localizedDescription)"
        }
    }

    private func setScreenBrightness() {
        guard scenePhase != .background else { return }
        let target = eyeProtection ? min(brightness, 0.68) : brightness
        UIScreen.main.brightness = CGFloat(target)
    }

    private func restoreScreenBrightness() {
        guard let originalScreenBrightness else { return }
        UIScreen.main.brightness = originalScreenBrightness
    }

    private func pageIndex(for position: ReadingPosition) -> Int {
        guard let firstPageAfterPosition = pages.firstIndex(where: { page in
            page.position.paragraph > position.paragraph ||
                (page.position.paragraph == position.paragraph && page.position.offset > position.offset)
        }) else {
            return max(pages.count - 1, 0)
        }
        if pages[firstPageAfterPosition].position == position { return firstPageAfterPosition }
        return max(firstPageAfterPosition - 1, 0)
    }

    private func isForward(_ position: ReadingPosition) -> Bool {
        let isAfterCurrentPosition = position.chapter > currentChapter ||
            (position.chapter == currentChapter && position.paragraph > currentParagraph) ||
            (position.chapter == currentChapter && position.paragraph == currentParagraph &&
                position.offset >= currentOffset)
        return isAfterCurrentPosition
    }

    private func updatePosition(from position: ReadingPosition) {
        currentParagraph = position.paragraph
        currentOffset = position.offset
        library.updatePosition(currentReadingPosition, for: book.id, persist: false)
        scheduleReadingPositionPersistence()
    }

    private func scheduleReadingPositionPersistence() {
        readingPositionPersistenceTask?.cancel()
        readingPositionPersistenceTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(500))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            readingPositionPersistenceTask = nil
            library.updatePosition(currentReadingPosition, for: book.id)
        }
    }

    private func schedulePageLayoutUpdate(
        shouldLandAtEnd: Bool = false,
        targetPosition: ReadingPosition? = nil,
        debounceNanoseconds: UInt64 = 0
    ) {
        pageLayoutUpdateTask?.cancel()
        paginationWorkerTask?.cancel()
        pageLayoutUpdateTask = nil
        paginationWorkerTask = nil
        paginationGeneration &+= 1
        let generation = paginationGeneration
        isPaginating = true
        readerError = nil
        pages = []
        currentPageIndex = 0

        guard book.chapterCount > 0, pageSize.width > 1, pageSize.height > 1 else {
            isPaginating = false
            paragraphs = []
            readerError = book.chapterCount == 0 ? "这本书没有可阅读章节" : nil
            persistReadingPosition()
            return
        }

        let chapter = currentChapter
        let bookID = book.id
        let disk = library.disk
        let configuration = ReaderPaginationConfiguration(
            chapter: chapter,
            width: Double(pageSize.width),
            height: Double(pageSize.height),
            fontStyle: fontStyle,
            fontSize: fontSize,
            textColor: ReaderColorComponents(color: readerTextColor),
            lineSpacing: fontSize * textLineSpacing,
            paragraphSpacing: paragraphSpacing
        )
        let savedPosition = targetPosition ?? currentReadingPosition

        pageLayoutUpdateTask = Task { @MainActor in
            do {
                if debounceNanoseconds > 0 {
                    try await Task.sleep(nanoseconds: debounceNanoseconds)
                }
            } catch {
                return
            }
            guard !Task.isCancelled,
                  ReaderPagination.shouldApplyResult(generation: generation, currentGeneration: paginationGeneration) else { return }

            startPaginationWorker(
                configuration: configuration,
                bookID: bookID,
                disk: disk,
                generation: generation,
                savedPosition: savedPosition,
                shouldLandAtEnd: shouldLandAtEnd
            )
        }
    }

    private func startPaginationWorker(
        configuration: ReaderPaginationConfiguration,
        bookID: UUID,
        disk: LibraryDisk,
        generation: Int,
        savedPosition: ReadingPosition,
        shouldLandAtEnd: Bool
    ) {
        paginationWorkerTask = Task.detached(priority: .userInitiated) {
            do {
                let chapterParagraphs = try disk.readChapter(bookID: bookID, index: configuration.chapter)
                guard !Task.isCancelled else {
                    return PaginationResult(generation: generation, paragraphs: [], pages: [], error: nil)
                }
                let pages = ReaderPagination.makePages(
                    input: ReaderPaginationInput(paragraphs: chapterParagraphs, configuration: configuration)
                )
                guard !Task.isCancelled else {
                    return PaginationResult(generation: generation, paragraphs: [], pages: [], error: nil)
                }
                return PaginationResult(generation: generation, paragraphs: chapterParagraphs, pages: pages, error: nil)
            } catch {
                return PaginationResult(generation: generation, paragraphs: [], pages: [], error: error.localizedDescription)
            }
        }

        guard let workerTask = paginationWorkerTask else {
            isPaginating = false
            return
        }
        pageLayoutUpdateTask = Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(80))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            let result = await workerTask.value
            guard !Task.isCancelled,
                  ReaderPagination.shouldApplyResult(generation: generation, currentGeneration: paginationGeneration),
                  ReaderPagination.shouldApplyResult(generation: result.generation, currentGeneration: paginationGeneration) else { return }

            pageLayoutUpdateTask = nil
            paginationWorkerTask = nil
            isPaginating = false
            if let error = result.error {
                paragraphs = []
                pages = []
                currentPageIndex = 0
                readerError = error
                return
            }

            if result.pages.isEmpty {
                paragraphs = result.paragraphs
                pages = []
                currentPageIndex = 0
                readerError = "此章节没有可显示的正文页面"
                persistReadingPosition()
                return
            }

            readingPositionPersistenceTask?.cancel()
            readingPositionPersistenceTask = nil
            paragraphs = result.paragraphs
            pages = result.pages
            syncBackgroundWithTheme()
            guard !pages.isEmpty else {
                currentPageIndex = 0
                persistReadingPosition()
                return
            }

            if shouldLandAtEnd {
                currentPageIndex = pages.count - 1
            } else {
                currentPageIndex = pageIndex(for: savedPosition)
            }
            if let page = pages[safe: currentPageIndex] {
                currentParagraph = page.position.paragraph
                currentOffset = page.position.offset
            }
            persistReadingPosition()
        }
    }

    private func showContents() {
        isShowingSettings = false
        isShowingContents = true
    }
}

struct ReaderPage: Identifiable {
    let id: Int
    let position: ReadingPosition
    let text: NSAttributedString
}

enum ReaderPagination {
    static func shouldApplyResult(generation: Int, currentGeneration: Int) -> Bool {
        generation == currentGeneration
    }

    static func makePages(input: ReaderPaginationInput) -> [ReaderPaginationPage] {
        let configuration = input.configuration
        guard !input.paragraphs.isEmpty, configuration.width > 0, configuration.height > 0 else { return [] }

        let font = configuration.fontStyle.uiFont(size: CGFloat(configuration.fontSize))
        let textColor = UIColor(
            red: CGFloat(configuration.textColor.red),
            green: CGFloat(configuration.textColor.green),
            blue: CGFloat(configuration.textColor.blue),
            alpha: CGFloat(configuration.textColor.alpha)
        )
        let size = CGSize(width: CGFloat(configuration.width), height: CGFloat(configuration.height))
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = CGFloat(configuration.lineSpacing)
        paragraphStyle.paragraphSpacing = CGFloat(configuration.paragraphSpacing)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor,
            .paragraphStyle: paragraphStyle
        ]

        let textStorage = NSTextStorage()
        var paragraphRanges: [NSRange] = []
        for (index, paragraph) in input.paragraphs.enumerated() {
            paragraphRanges.append(NSRange(location: textStorage.length, length: (paragraph as NSString).length))
            textStorage.append(NSAttributedString(string: paragraph, attributes: attributes))
            if index < input.paragraphs.count - 1 {
                textStorage.append(NSAttributedString(string: "\n", attributes: attributes))
            }
        }

        let layoutManager = NSLayoutManager()
        layoutManager.usesFontLeading = true
        textStorage.addLayoutManager(layoutManager)

        var pages: [ReaderPaginationPage] = []
        var nextCharacter = 0
        while nextCharacter < textStorage.length {
            let textContainer = NSTextContainer(size: size)
            textContainer.lineFragmentPadding = 0
            layoutManager.addTextContainer(textContainer)
            layoutManager.ensureLayout(for: textContainer)
            let glyphRange = layoutManager.glyphRange(for: textContainer)
            let characterRange = layoutManager.characterRange(
                forGlyphRange: glyphRange,
                actualGlyphRange: nil
            )
            guard !Task.isCancelled, characterRange.length > 0 else { break }

            let firstParagraph = paragraphRanges.firstIndex { range in
                NSMaxRange(range) > characterRange.location || range.location >= characterRange.location
            } ?? max(paragraphRanges.count - 1, 0)
            let range = paragraphRanges[firstParagraph]
            let offset = min(max(characterRange.location - range.location, 0), range.length)
            pages.append(ReaderPaginationPage(
                id: pages.count,
                position: ReadingPosition(chapter: input.configuration.chapter, paragraph: firstParagraph, offset: offset),
                text: textStorage.attributedSubstring(from: characterRange).string
            ))
            nextCharacter = NSMaxRange(characterRange)
        }
        return pages
    }
}

private struct ReaderPageContent: UIViewRepresentable {
    let page: ReaderPage

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.backgroundColor = .clear
        textView.isEditable = false
        textView.isSelectable = false
        textView.isScrollEnabled = false
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return textView
    }

    func updateUIView(_ textView: UITextView, context: Context) {
        guard textView.attributedText?.isEqual(to: page.text) != true else { return }
        textView.attributedText = page.text
    }
}

private struct ContentsView: View {
    let book: Book
    let selectedChapter: Int
    let selectChapter: (Int) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(book.chapterTitles.enumerated()), id: \.offset) { index, title in
                    Button {
                        selectChapter(index)
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            Text(title)
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                            Spacer()
                            if index == selectedChapter {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                }
            }
            .navigationTitle("目录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

private struct BookmarksView: View {
    let book: Book
    let bookmarks: [ReadingBookmark]
    let deleteBookmark: (ReadingBookmark) -> Void
    let selectBookmark: (ReadingBookmark) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if bookmarks.isEmpty {
                    ContentUnavailableView(
                        "还没有书签",
                        systemImage: "bookmark",
                        description: Text("阅读时点按书签图标，即可保存阅读位置")
                    )
                } else {
                    List {
                        ForEach(bookmarks) { bookmark in
                            Button {
                                selectBookmark(bookmark)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(book.chapterTitles[safe: bookmark.position.chapter] ?? book.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Text(bookmark.excerpt.isEmpty ? "章节开头" : bookmark.excerpt)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                .padding(.vertical, 5)
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    deleteBookmark(bookmark)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("书签")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

private extension ReaderTurnStyle {
    var animation: Animation? {
        self == .none ? nil : .easeInOut(duration: self == .pageCurl ? 0.46 : 0.32)
    }

    func transition(isForward: Bool) -> AnyTransition {
        switch self {
        case .pageCurl:
            .asymmetric(
                insertion: .modifier(
                    active: ReaderPageTurn(progress: 0, isForward: isForward),
                    identity: ReaderPageTurn(progress: 1, isForward: isForward)
                ),
                removal: .modifier(
                    active: ReaderPageTurn(progress: 1, isForward: isForward),
                    identity: ReaderPageTurn(progress: 0, isForward: isForward)
                )
            )
        case .cover:
            .asymmetric(
                insertion: .move(edge: isForward ? .trailing : .leading),
                removal: .opacity
            )
        case .slide:
            .asymmetric(
                insertion: .move(edge: isForward ? .trailing : .leading).combined(with: .opacity),
                removal: .move(edge: isForward ? .leading : .trailing).combined(with: .opacity)
            )
        case .vertical:
            .modifier(
                active: ReaderPageFlipTransition(
                    rotation: isForward ? -88 : 88,
                    isForward: isForward
                ),
                identity: ReaderPageFlipTransition(rotation: 0, isForward: isForward)
            )
        case .none:
            .identity
        }
    }
}

private struct ReaderPageTurn: ViewModifier {
    let progress: Double
    let isForward: Bool

    func body(content: Content) -> some View {
        content
            .rotation3DEffect(
                .degrees(progress == 0 ? (isForward ? -82 : 82) : 0),
                axis: (x: 0, y: 1, z: 0),
                anchor: isForward ? .leading : .trailing,
                perspective: 0.72
            )
            .opacity(progress)
            .clipped()
    }
}

private struct ReaderPageFlipTransition: ViewModifier, Animatable {
    var rotation: Double
    let isForward: Bool

    var animatableData: Double {
        get { rotation }
        set { rotation = newValue }
    }

    init(rotation: Double, isForward: Bool) {
        self.rotation = rotation
        self.isForward = isForward
    }

    func body(content: Content) -> some View {
        content
            .rotation3DEffect(
                .degrees(rotation),
                axis: (x: 1, y: 0, z: 0),
                anchor: isForward ? .bottom : .top,
                perspective: 0.72
            )
            .shadow(
                color: .black.opacity(min(abs(rotation) / 88, 1) * 0.18),
                radius: 12,
                x: 0,
                y: isForward ? -5 : 5
            )
            .clipped()
    }
}

private extension Collection {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
