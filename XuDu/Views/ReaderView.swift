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
    @State private var continuousScrollPosition: ReadingPosition?
    @State private var currentPageIndex = 0
    @State private var pages: [ReaderPaginationPage] = []
    @State private var pageTurnSequence = 0
    @State private var displayedChapter: Int?
    @State private var pageSize = CGSize.zero
    @State private var continuousTextView: UITextView?
    @State private var returnAfterLoadPosition: ReadingPosition?
    @State private var isTurningForward = true
    @State private var isPaginating = false
    @State private var chapterRequestPending = false
    @State private var retainedParagraphs: [String] = []
    @State private var pendingPages: [ReaderPaginationPage]?
    @State private var autoAdvancePendingChapter: Int?
    @State private var searchResults: [BookSearchResult] = []
    @State private var searchQuery = ""
    @State private var isSearchingBook = false
    @State private var searchErrorMessage: String?
    @State private var searchGeneration = 0
    @State private var searchTask: Task<Void, Never>?
    @State private var searchWorkerTask: Task<BookSearchBatch, Never>?
    @State private var isShowingBookSearch = false
    @State private var searchReturnState = ReaderSearchReturnState()
    @State private var searchHighlight: ReaderSearchHighlight?
    @State private var paginationGeneration = 0
    @State private var pageLayoutUpdateTask: Task<Void, Never>?
    @State private var paginationWorkerTask: Task<PaginationResult, Never>?
    @State private var readingPositionPersistenceTask: Task<Void, Never>?
    @State private var isShowingContents = false
    @State private var isShowingSettings = false
    @State private var isShowingBookmarks = false
    @State private var isShowingAddBookmark = false
    @State private var isAutoReading = false
    @State private var autoScrollTask: Task<Void, Never>?
    @State private var scrollToPositionGeneration = 0
    @State private var textRenderingGeneration = 0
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
        turnStyle == .vertical ? .vertical : .horizontal
    }

    private var pageLayoutKey: String {
        "\(fontSize)|\(fontStyleRawValue)|\(themeRawValue)|\(textColorHex)|\(nightTextColorHex)|\(backgroundColorHex)|\(eyeProtection)|\(brightness)|\(textLineSpacing)|\(paragraphSpacing)|\(pageInset)|\(showReadingStatus)"
    }

    private var isContinuousReading: Bool {
        turnStyle.isContinuousReading
    }

    private var activeReaderParagraphs: [String] {
        displayedChapter == currentChapter ? paragraphs : retainedParagraphs
    }

    private var activeReaderChapter: Int {
        displayedChapter ?? currentChapter
    }

    private var currentReadingPosition: ReadingPosition {
        ReadingPosition(
            chapter: currentChapter,
            paragraph: currentParagraph,
            offset: currentOffset
        )
    }

    private var visiblePages: [ReaderPaginationPage] {
        ReaderPageDisplay.pages(
            committed: pages,
            pending: pendingPages,
            replacementIsReady: !isPaginating
        )
    }

    private func makeAttributedPage(_ page: ReaderPaginationPage) -> ReaderPage {
        let text = NSMutableAttributedString(
            string: page.text,
            attributes: [
                .font: fontStyle.uiFont(size: CGFloat(fontSize)),
                .foregroundColor: UIColor(readerTextColor),
                .paragraphStyle: readerParagraphStyle
            ]
        )
        let sourceParagraphs = displayedChapter == page.position.chapter ? paragraphs : retainedParagraphs
        if let searchHighlight,
           searchHighlight.position.chapter == page.position.chapter,
           let highlightRange = searchHighlight.range(in: sourceParagraphs, visibleRange: page.utf16Range) {
            text.addAttributes([
                .backgroundColor: UIColor.systemYellow.withAlphaComponent(0.52),
                .foregroundColor: UIColor(readerTextColor)
            ], range: highlightRange)
        }
        return ReaderPage(id: page.id, position: page.position, text: text)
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

    @ViewBuilder
    private func readerPage(size: CGSize, availablePageSize: CGSize) -> some View {
        if isContinuousReading {
            continuousReader(size: size)
        } else {
            pagedReader(size: size, availablePageSize: availablePageSize)
        }
    }

    private func continuousLayoutSize(for size: CGSize) -> CGSize {
        CGSize(
            width: max(size.width - CGFloat(pageInset * 2), 1),
            height: max(size.height - CGFloat(pageInset * 2) - (showReadingStatus ? 56 : 0), 1)
        )
    }

    private func continuousReader(size: CGSize) -> some View {
        VStack(spacing: 0) {
            Group {
                if !activeReaderParagraphs.isEmpty || chapterRequestPending || isPaginating {
                    ReaderContinuousTextView(
                        paragraphs: activeReaderParagraphs,
                        chapter: activeReaderChapter,
                        font: fontStyle.uiFont(size: CGFloat(fontSize)),
                        textColor: UIColor(readerTextColor),
                        lineSpacing: CGFloat(fontSize * textLineSpacing),
                        paragraphSpacing: CGFloat(paragraphSpacing),
                        pageInset: CGFloat(pageInset),
                        highlightedPosition: searchHighlight?.position,
                        highlightedLength: searchHighlight?.length,
                        initialPosition: continuousScrollPosition ?? currentReadingPosition,
                        onPositionChange: updateContinuousPosition,
                        onViewReady: { view in continuousTextView = view },
                        documentGeneration: chapterRequestPending ? paginationGeneration : displayedChapter ?? -1,
                        scrollGeneration: scrollToPositionGeneration,
                        renderKey: ReaderTextRenderKey(
                            chapter: activeReaderChapter,
                            renderGeneration: textRenderingGeneration,
                            fontStyle: fontStyleRawValue,
                            fontSize: fontSize,
                            textColorHex: ReaderColors.hex(color: readerTextColor),
                            lineSpacing: fontSize * textLineSpacing,
                            paragraphSpacing: paragraphSpacing,
                            pageInset: pageInset,
                            highlight: searchHighlight?.position.chapter == activeReaderChapter ? searchHighlight : nil
                        )
                    )
                    .id("continuous-\(activeReaderChapter)")
                } else if isPaginating {
                    ProgressView().tint(readerTextColor)
                } else {
                    Text("此章节没有可阅读内容")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if showReadingStatus {
                readingStatus
                    .padding(.horizontal, pageInset)
                    .frame(height: 56)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(readerBackgroundColor.ignoresSafeArea())
        .onAppear {
            pageSize = continuousLayoutSize(for: size)
            schedulePageLayoutUpdate()
        }
        .onChange(of: size) { _, newSize in
            let newPageSize = continuousLayoutSize(for: newSize)
            guard newPageSize != pageSize else { return }
            pageSize = newPageSize
            schedulePageLayoutUpdate()
        }
        .onChange(of: pageInset) { _, _ in
            pageSize = continuousLayoutSize(for: size)
            schedulePageLayoutUpdate()
        }
        .onTapGesture(count: 2) {
            withAnimation(.easeInOut(duration: 0.2)) { isShowingControls.toggle() }
        }
    }

    private func pagedReader(size: CGSize, availablePageSize: CGSize) -> some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                if let visiblePage = visiblePages.first(where: { $0.id == currentPageIndex }) {
                    let visibleAttributedPage = makeAttributedPage(visiblePage)
                    ReaderPageTurnView(
                        text: visibleAttributedPage.text,
                        backgroundColor: UIColor(readerBackgroundColor),
                        pageInset: CGFloat(pageInset),
                        turnSequence: pageTurnSequence,
                        style: turnStyle,
                        isForward: isTurningForward
                    )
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

        ToolbarItemGroup(placement: .topBarTrailing) {
            if searchReturnState.returnPosition != nil {
                Button(action: returnToSearchOrigin) {
                    Image(systemName: "arrow.uturn.backward")
                }
                .accessibilityLabel("回到原阅读位置")
            }
            Button {
                isShowingAddBookmark = true
            } label: {
                Image(systemName: hasCurrentBookmark ? "bookmark.fill" : "bookmark")
                    .font(.body.weight(.semibold))
            }
            .accessibilityLabel(hasCurrentBookmark ? "已添加此处书签" : "添加书签")
        }

        if isShowingControls {
            ToolbarItemGroup(placement: .topBarTrailing) {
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
                        isShowingBookSearch = true
                    } label: {
                        Label("搜索整本书", systemImage: "magnifyingglass")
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
                ContentsView(book: book, selectedChapter: currentChapter, position: currentReadingPosition) { chapter in
                    clearSearchReturnState()
                    isTurningForward = chapter >= currentChapter
                    show(position: ReadingPosition(chapter: chapter, paragraph: 0))
                    isShowingContents = false
                }
            }
            .sheet(isPresented: $isShowingBookSearch) {
                BookSearchView(
                    query: $searchQuery,
                    results: searchResults,
                    isSearching: isSearchingBook,
                    errorMessage: searchErrorMessage,
                    search: scheduleBookSearch,
                    selectResult: selectSearchResult
                )
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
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
                    clearSearchReturnState()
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
            .onChange(of: fontSize) { _, _ in
                textRenderingGeneration &+= 1
                if !isContinuousReading { schedulePageLayoutUpdate(debounceNanoseconds: 180_000_000) }
            }
            .onChange(of: fontStyleRawValue) { _, _ in
                textRenderingGeneration &+= 1
                if !isContinuousReading { schedulePageLayoutUpdate(debounceNanoseconds: 180_000_000) }
            }
            .onChange(of: textColorHex) { _, _ in
                textRenderingGeneration &+= 1
                if !isContinuousReading { schedulePageLayoutUpdate(debounceNanoseconds: 180_000_000) }
            }
            .onChange(of: nightTextColorHex) { _, _ in
                textRenderingGeneration &+= 1
                if !isContinuousReading { schedulePageLayoutUpdate(debounceNanoseconds: 180_000_000) }
            }
            .onChange(of: textLineSpacing) { _, _ in
                textRenderingGeneration &+= 1
                if !isContinuousReading { schedulePageLayoutUpdate(debounceNanoseconds: 180_000_000) }
            }
            .onChange(of: paragraphSpacing) { _, _ in
                textRenderingGeneration &+= 1
                if !isContinuousReading { schedulePageLayoutUpdate(debounceNanoseconds: 180_000_000) }
            }
            .onChange(of: pageInset) { _, _ in textRenderingGeneration &+= 1 }
            .onChange(of: searchHighlight) { _, _ in textRenderingGeneration &+= 1 }
            .onChange(of: themeRawValue) { _, _ in textRenderingGeneration &+= 1 }
            .onChange(of: brightness) { _, _ in setScreenBrightness() }
            .onChange(of: eyeProtection) { _, _ in setScreenBrightness() }
            .onChange(of: backgroundColorHex) { _, _ in
                if !isContinuousReading { schedulePageLayoutUpdate(debounceNanoseconds: 180_000_000) }
            }
            .onChange(of: keepScreenOn) { _, enabled in
                UIApplication.shared.isIdleTimerDisabled = enabled
            }
            .onChange(of: isAutoReading) { _, enabled in
                if enabled, isContinuousReading { startContinuousAutoReading() }
                else { autoScrollTask?.cancel(); autoScrollTask = nil }
            }
            .onChange(of: turnStyleRawValue) { _, _ in
                if isAutoReading, isContinuousReading { startContinuousAutoReading() }
                else { autoScrollTask?.cancel(); autoScrollTask = nil }
            }
            .onChange(of: showReadingStatus) { _, _ in
                isShowingControls = true
            }
            .statusBarHidden(!showPhoneStatusBar)
        return display
            .onChange(of: themeRawValue) { _, _ in
                syncBackgroundWithTheme()
                textRenderingGeneration &+= 1
            }
    }

    private func withReaderLifecycle(_ content: some View) -> some View {
        content
            .onChange(of: scenePhase) { _, newPhase in handleScenePhase(newPhase) }
            .onDisappear(perform: cleanUpReaderState)
            .preferredColorScheme(theme == .dark ? .dark : .light)
            .task(id: "\(isAutoReading)-\(autoAdvanceInterval)-\(turnStyleRawValue)") {
                guard isAutoReading, !isContinuousReading else { return }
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

    private func updateContinuousPosition(_ position: ReadingPosition) {
        guard position.chapter == currentChapter,
              displayedChapter == currentChapter,
              !chapterRequestPending,
              !isPaginating,
              position.paragraph != currentParagraph || position.offset != currentOffset else { return }
        currentParagraph = position.paragraph
        currentOffset = position.offset
        continuousScrollPosition = position
        library.updatePosition(position, for: book.id, persist: false)
        scheduleReadingPositionPersistence()
    }

    private func startContinuousAutoReading() {
        autoScrollTask?.cancel()
        guard isAutoReading, isContinuousReading else { return }
        autoScrollTask = Task { @MainActor in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(Int64(autoAdvanceInterval * 1_000)))
                } catch {
                    return
                }
                guard !Task.isCancelled, isAutoReading, isContinuousReading,
                      displayedChapter == currentChapter, !isPaginating,
                      let textView = continuousTextView else { continue }
                let decision = ReaderAutoScroll.step(
                    offset: Double(textView.contentOffset.y),
                    viewportHeight: Double(textView.bounds.height),
                    contentHeight: Double(textView.contentSize.height)
                )
                switch decision {
                case .scroll(let y):
                    textView.setContentOffset(CGPoint(x: 0, y: y), animated: true)
                case .chapterEnd:
                    guard !chapterRequestPending,
                          autoAdvancePendingChapter != currentChapter else { continue }
                    autoAdvancePendingChapter = currentChapter
                    if currentChapter + 1 < book.chapterCount {
                        moveChapter(by: 1)
                    } else {
                        isAutoReading = false
                    }
                case .none:
                    continue
                }
            }
        }
    }

    private func scheduleBookSearch() {
        searchGeneration &+= 1
        let generation = searchGeneration
        searchTask?.cancel()
        searchWorkerTask?.cancel()
        searchErrorMessage = nil
        searchResults = []
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            isSearchingBook = false
            return
        }

        isSearchingBook = true
        let input = BookSearchInput(query: query, bookID: book.id, chapterTitles: book.chapterTitles)
        let disk = library.disk
        searchWorkerTask = Task.detached(priority: .userInitiated) {
            do {
                var chapters: [[String]] = []
                for index in input.chapterTitles.indices {
                    try Task.checkCancellation()
                    chapters.append(try disk.readChapter(bookID: input.bookID, index: index))
                }
                return BookSearchBatch(
                    results: BookSearch.search(query: input.query, chapters: chapters, chapterTitles: input.chapterTitles),
                    error: nil
                )
            } catch is CancellationError {
                return BookSearchBatch(results: [], error: nil)
            } catch {
                return BookSearchBatch(results: [], error: error.localizedDescription)
            }
        }

        guard let worker = searchWorkerTask else { return }
        searchTask = Task { @MainActor in
            let batch = await worker.value
            guard !Task.isCancelled, generation == searchGeneration else { return }
            searchTask = nil
            searchWorkerTask = nil
            isSearchingBook = false
            searchResults = batch.results
            searchErrorMessage = batch.error
        }
    }

    private func selectSearchResult(_ result: BookSearchResult) {
        searchReturnState.beginSearch(from: currentReadingPosition)
        searchHighlight = ReaderSearchHighlight(position: result.position, length: result.matchLength)
        isTurningForward = isForward(result.position)
        if result.position.chapter == currentChapter { textRenderingGeneration &+= 1 }
        show(position: result.position)
        isShowingBookSearch = false
    }

    private func returnToSearchOrigin() {
        guard let position = searchReturnState.returnPosition else { return }
        searchHighlight = nil
        isTurningForward = isForward(position)
        returnAfterLoadPosition = position
        show(position: position)
        if position.chapter == displayedChapter, !isPaginating {
            _ = searchReturnState.takeReturnPosition()
            returnAfterLoadPosition = nil
        }
    }

    private func clearSearchReturnState() {
        _ = searchReturnState.takeReturnPosition()
        returnAfterLoadPosition = nil
        searchHighlight = nil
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
        searchGeneration &+= 1
        searchTask?.cancel()
        searchWorkerTask?.cancel()
        autoScrollTask?.cancel()
        paginationGeneration &+= 1
        isPaginating = false
        chapterRequestPending = false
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
                Text(isContinuousReading
                     ? "第 \(currentParagraph + 1) / \(max(book.chapterParagraphCounts[safe: currentChapter] ?? 0, 1)) 段"
                     : progressDisplay.value(
                         page: currentPageIndex + 1,
                         pageCount: displayedPageCount,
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

    private var displayedPageCount: Int {
        isContinuousReading ? 1 : max(visiblePages.count, 1)
    }

    private func persistReadingPosition() {
        readingPositionPersistenceTask?.cancel()
        readingPositionPersistenceTask = nil
        continuousScrollPosition = currentReadingPosition
        library.updatePosition(currentReadingPosition, for: book.id)
    }

    private func show(position: ReadingPosition) {
        guard (0..<max(book.chapterCount, 1)).contains(position.chapter) else { return }
        isTurningForward = isForward(position)
        let sameChapter = position.chapter == currentChapter
        if sameChapter {
            guard displayedChapter == currentChapter, !isPaginating else {
                schedulePageLayoutUpdate(targetPosition: position)
                return
            }
            withAnimation(turnStyle.animation) {
                currentParagraph = max(position.paragraph, 0)
                currentOffset = max(position.offset, 0)
                currentPageIndex = pageIndex(for: position)
            }
            if isContinuousReading {
                continuousScrollPosition = position
                scrollToPositionGeneration &+= 1
                if let continuousTextView {
                    ReaderContinuousTextView.scroll(continuousTextView, to: position, paragraphs: activeReaderParagraphs)
                }
            }
            if searchReturnState.returnPosition != nil, position != searchReturnState.returnPosition {
                clearSearchReturnState()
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
        continuousScrollPosition = position
        schedulePageLayoutUpdate(targetPosition: position)
    }

    private func moveChapter(by offset: Int, openAtEnd: Bool = false) {
        let nextChapter = currentChapter + offset
        guard nextChapter >= 0, nextChapter < book.chapterCount else { return }
        clearSearchReturnState()
        isTurningForward = offset > 0
        withAnimation(turnStyle.animation) {
            currentParagraph = 0
            currentOffset = 0
            currentPageIndex = 0
            currentChapter = nextChapter
        }
        continuousScrollPosition = openAtEnd
            ? ReadingPosition(chapter: nextChapter, paragraph: Int.max, offset: Int.max)
            : ReadingPosition(chapter: nextChapter)
        schedulePageLayoutUpdate(
            shouldLandAtEnd: openAtEnd,
            targetPosition: openAtEnd
                ? ReadingPosition(chapter: nextChapter, paragraph: Int.max, offset: Int.max)
                : ReadingPosition(chapter: nextChapter)
        )
    }

    private func movePage(by offset: Int) {
        guard !isPaginating else { return }
        let nextPage = currentPageIndex + offset
        if pages.indices.contains(nextPage) {
            pageTurnSequence &+= 1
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
        pageIndex(for: position, in: pages)
    }

    private func pageIndex(for position: ReadingPosition, in pageCollection: [ReaderPaginationPage]) -> Int {
        guard let firstPageAfterPosition = pageCollection.firstIndex(where: { page in
            page.position.paragraph > position.paragraph ||
                (page.position.paragraph == position.paragraph && page.position.offset > position.offset)
        }) else {
            return max(pageCollection.count - 1, 0)
        }
        if pageCollection[firstPageAfterPosition].position == position { return firstPageAfterPosition }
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
        clearSearchReturnState()
        currentParagraph = position.paragraph
        currentOffset = position.offset
        continuousScrollPosition = position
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
        if isContinuousReading {
            scheduleContinuousChapterLoad(targetPosition: targetPosition, debounceNanoseconds: debounceNanoseconds)
            return
        }
        pageLayoutUpdateTask?.cancel()
        paginationWorkerTask?.cancel()
        pageLayoutUpdateTask = nil
        paginationWorkerTask = nil
        paginationGeneration &+= 1
        let generation = paginationGeneration
        isPaginating = true
        chapterRequestPending = true
        readerError = nil
        pendingPages = nil

        guard book.chapterCount > 0, pageSize.width > 1, pageSize.height > 1 else {
            isPaginating = false
            chapterRequestPending = false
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
        if displayedChapter != currentChapter, !paragraphs.isEmpty {
            retainedParagraphs = paragraphs
        }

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

    private func scheduleContinuousChapterLoad(
        targetPosition: ReadingPosition?,
        debounceNanoseconds: UInt64
    ) {
        pageLayoutUpdateTask?.cancel()
        paginationWorkerTask?.cancel()
        pageLayoutUpdateTask = nil
        paginationWorkerTask = nil
        paginationGeneration &+= 1
        let generation = paginationGeneration
        let chapter = currentChapter
        let bookID = book.id
        let disk = library.disk
        let savedPosition = targetPosition ?? currentReadingPosition
        isPaginating = true
        chapterRequestPending = true
        readerError = nil
        if displayedChapter != currentChapter, !paragraphs.isEmpty {
            retainedParagraphs = paragraphs
        }

        pageLayoutUpdateTask = Task { @MainActor in
            do {
                if debounceNanoseconds > 0 {
                    try await Task.sleep(nanoseconds: debounceNanoseconds)
                }
                let result = await Task.detached(priority: .userInitiated) {
                    do {
                        try Task.checkCancellation()
                        return ReaderChapterLoadResult(
                            paragraphs: try disk.readChapter(bookID: bookID, index: chapter),
                            error: nil
                        )
                    } catch {
                        return ReaderChapterLoadResult(paragraphs: nil, error: error.localizedDescription)
                    }
                }.value
                guard !Task.isCancelled,
                      ReaderPagination.shouldApplyResult(generation: generation, currentGeneration: paginationGeneration) else { return }
                pageLayoutUpdateTask = nil
                isPaginating = false
                chapterRequestPending = false

                if let chapterParagraphs = result.paragraphs, !chapterParagraphs.isEmpty {
                    readingPositionPersistenceTask?.cancel()
                    readingPositionPersistenceTask = nil
                    paragraphs = chapterParagraphs
                    displayedChapter = chapter
                    retainedParagraphs = chapterParagraphs
                    textRenderingGeneration &+= 1
                    let restoredOffset = savedPosition.paragraph == Int.max
                        ? (ReaderTextPositionMap.documentText(paragraphs: chapterParagraphs) as NSString).length
                        : ReaderTextPositionMap.utf16Offset(for: savedPosition, paragraphs: chapterParagraphs)
                    let restoredPosition = ReaderTextPositionMap.position(
                        forUTF16Offset: restoredOffset,
                        paragraphs: chapterParagraphs,
                        chapter: chapter
                    )
                    currentParagraph = restoredPosition.paragraph
                    currentOffset = restoredPosition.offset
                    continuousScrollPosition = restoredPosition
                    scrollToPositionGeneration &+= 1
                    autoAdvancePendingChapter = nil
                    if returnAfterLoadPosition == savedPosition,
                       searchReturnState.returnPosition == savedPosition {
                        _ = searchReturnState.takeReturnPosition()
                        returnAfterLoadPosition = nil
                    }
                    persistReadingPosition()
                } else if let error = result.error {
                    readerError = error
                    if displayedChapter != chapter {
                        paragraphs = []
                        displayedChapter = nil
                    }
                } else {
                    readerError = "此章节没有可阅读内容"
                    paragraphs = []
                    displayedChapter = chapter
                    continuousScrollPosition = ReadingPosition(chapter: chapter)
                }
            } catch {
                return
            }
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
            chapterRequestPending = false
            if let error = result.error {
                readerError = error
                if displayedChapter != currentChapter {
                    paragraphs = []
                    pages = []
                    displayedChapter = nil
                }
                return
            }

            guard !result.pages.isEmpty else {
                readerError = "此章节没有可显示的正文页面"
                if displayedChapter != currentChapter {
                    paragraphs = []
                    pages = []
                    displayedChapter = nil
                }
                persistReadingPosition()
                return
            }

            readingPositionPersistenceTask?.cancel()
            readingPositionPersistenceTask = nil
            let targetPageIndex = shouldLandAtEnd ? result.pages.count - 1 : pageIndex(for: savedPosition, in: result.pages)
            currentPageIndex = max(targetPageIndex, 0)
            paragraphs = result.paragraphs
            pages = result.pages
            pendingPages = nil
            displayedChapter = configuration.chapter
            retainedParagraphs = result.paragraphs
            currentParagraph = result.pages[currentPageIndex].position.paragraph
            currentOffset = result.pages[currentPageIndex].position.offset
            syncBackgroundWithTheme()
            autoAdvancePendingChapter = nil
            persistReadingPosition()
        }
    }

    private func showContents() {
        isShowingSettings = false
        isShowingContents = true
    }
}

struct ReaderPage: Identifiable, Equatable {
    let id: Int
    let position: ReadingPosition
    let text: NSAttributedString

    static func == (lhs: ReaderPage, rhs: ReaderPage) -> Bool {
        lhs.id == rhs.id && lhs.position == rhs.position && lhs.text.isEqual(to: rhs.text)
    }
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
                utf16Range: characterRange.location..<NSMaxRange(characterRange),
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
    let position: ReadingPosition
    let selectChapter: (Int) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    ForEach(Array(book.chapterTitles.enumerated()), id: \.offset) { index, title in
                        Button {
                            selectChapter(index)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 10) {
                                    Text(String(format: "%02d", index + 1))
                                        .font(.caption.monospacedDigit().weight(.semibold))
                                        .foregroundStyle(index == selectedChapter ? Color.accentColor : Color.secondary)
                                    Text(title)
                                        .foregroundStyle(.primary)
                                        .multilineTextAlignment(.leading)
                                    Spacer(minLength: 8)
                                    if index == selectedChapter {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(.tint)
                                    }
                                }
                                if index == selectedChapter,
                                   let progress = ReaderDirectoryProgress.label(
                                       paragraph: position.paragraph,
                                       paragraphCount: book.chapterParagraphCounts[safe: index] ?? 0
                                   ) {
                                    Text(progress)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .padding(.leading, 38)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(index)
                    }
                }
                .listStyle(.plain)
                .onAppear {
                    DispatchQueue.main.async {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            proxy.scrollTo(selectedChapter, anchor: .center)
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
