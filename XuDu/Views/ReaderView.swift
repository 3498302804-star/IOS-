import SwiftUI
import UIKit

struct ReaderView: View {
    let book: Book
    @ObservedObject var library: LibraryStore

    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("readerFontSize") private var fontSize = 20.0
    @AppStorage("readerTheme") private var themeRawValue = ReaderTheme.paper.rawValue

    @State private var paragraphs: [String] = []
    @State private var currentChapter: Int
    @State private var currentParagraph: Int
    @State private var scrollTarget: Int?
    @State private var isShowingContents = false
    @State private var readerError: String?

    private var theme: ReaderTheme {
        ReaderTheme(rawValue: themeRawValue) ?? .paper
    }

    init(book: Book, library: LibraryStore) {
        self.book = book
        self.library = library
        _currentChapter = State(initialValue: min(
            max(book.position.chapter, 0),
            max(book.chapterCount - 1, 0)
        ))
        _currentParagraph = State(initialValue: max(book.position.paragraph, 0))
        _scrollTarget = State(initialValue: max(book.position.paragraph, 0))
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { index, paragraph in
                    Text(paragraph)
                        .font(.system(size: CGFloat(fontSize), design: .serif))
                        .foregroundStyle(theme.foreground)
                        .lineSpacing(CGFloat(fontSize * 0.45))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id(index)
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, 22)
            .padding(.top, 24)
            .padding(.bottom, 40)
        }
        .scrollPosition(id: $scrollTarget, anchor: .top)
        .id(currentChapter)
        .scrollDismissesKeyboard(.immediately)
        .background(theme.background.ignoresSafeArea())
        .onAppear {
            loadCurrentChapter()
            scrollTarget = currentParagraph
        }
        .onChange(of: currentChapter) { _, _ in
            loadCurrentChapter()
            scrollTarget = currentParagraph
        }
        .onChange(of: scrollTarget) { _, newTarget in
            guard let newTarget else { return }
            currentParagraph = newTarget
            persistReadingPosition()
        }
        .navigationTitle(book.chapterTitles[safe: currentChapter] ?? book.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(theme.background, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        isShowingContents = true
                    } label: {
                        Label("目录", systemImage: "list.bullet")
                    }

                    Menu("字号") {
                        Button("减小") {
                            fontSize = max(16, fontSize - 1)
                        }
                        Button("当前 \(Int(fontSize))") {}
                            .disabled(true)
                        Button("增大") {
                            fontSize = min(32, fontSize + 1)
                        }
                    }

                    Menu("主题") {
                        ForEach(ReaderTheme.allCases) { option in
                            Button {
                                themeRawValue = option.rawValue
                            } label: {
                                if option == theme {
                                    Label(option.title, systemImage: "checkmark")
                                } else {
                                    Text(option.title)
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("阅读设置")
            }

            ToolbarItemGroup(placement: .bottomBar) {
                Button {
                    moveChapter(by: -1)
                } label: {
                    Label("上一章", systemImage: "chevron.left")
                }
                .disabled(currentChapter == 0)

                Spacer()

                Text("\(currentChapter + 1) / \(max(book.chapterCount, 1))")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(theme.foreground.opacity(0.7))

                Spacer()

                Button {
                    moveChapter(by: 1)
                } label: {
                    Label("下一章", systemImage: "chevron.right")
                }
                .disabled(currentChapter >= book.chapterCount - 1)
            }
        }
        .sheet(isPresented: $isShowingContents) {
            ContentsView(book: book, selectedChapter: currentChapter) { chapter in
                let chapterChanged = chapter != currentChapter
                currentChapter = chapter
                currentParagraph = 0
                persistReadingPosition(ReadingPosition(chapter: chapter, paragraph: 0))
                if !chapterChanged {
                    scrollTarget = 0
                }
                isShowingContents = false
            }
        }
        .alert("无法打开章节", isPresented: Binding(
            get: { readerError != nil },
            set: { isPresented in
                if !isPresented { readerError = nil }
            }
        )) {
            Button("好", role: .cancel) { readerError = nil }
        } message: {
            Text(readerError ?? "")
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                persistReadingPosition()
            }
        }
        .onDisappear {
            persistReadingPosition()
        }
        .preferredColorScheme(theme == .dark ? .dark : .light)
    }

    private func loadCurrentChapter() {
        guard book.chapterCount > 0 else {
            paragraphs = []
            return
        }

        do {
            paragraphs = try library.chapter(for: book.id, index: currentChapter)
            currentParagraph = min(
                max(currentParagraph, 0),
                max(paragraphs.count - 1, 0)
            )
        } catch {
            paragraphs = []
            readerError = error.localizedDescription
        }
    }

    private func persistReadingPosition(_ position: ReadingPosition? = nil) {
        library.updatePosition(
            position ?? ReadingPosition(chapter: currentChapter, paragraph: currentParagraph),
            for: book.id
        )
    }

    private func moveChapter(by offset: Int) {
        let nextChapter = currentChapter + offset
        guard nextChapter >= 0, nextChapter < book.chapterCount else { return }
        currentParagraph = 0
        currentChapter = nextChapter
        scrollTarget = 0
        persistReadingPosition(ReadingPosition(chapter: nextChapter, paragraph: 0))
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

private enum ReaderTheme: String, CaseIterable, Identifiable {
    case paper
    case sepia
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .paper:
            return "白纸"
        case .sepia:
            return "暖黄"
        case .dark:
            return "夜间"
        }
    }

    var background: Color {
        switch self {
        case .paper:
            return Color(uiColor: .systemBackground)
        case .sepia:
            return Color(red: 0.96, green: 0.92, blue: 0.82)
        case .dark:
            return Color(red: 0.08, green: 0.08, blue: 0.09)
        }
    }

    var foreground: Color {
        switch self {
        case .paper:
            return Color(uiColor: .label)
        case .sepia:
            return Color(red: 0.22, green: 0.18, blue: 0.12)
        case .dark:
            return Color(red: 0.88, green: 0.87, blue: 0.83)
        }
    }
}

private extension Collection {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
