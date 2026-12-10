import SwiftUI
import UniformTypeIdentifiers

enum BookImportTypes {
    static var allowed: [UTType] {
        [
            .item,
            .text,
            .plainText,
            UTType(importedAs: "org.idpf.epub-container", conformingTo: .data)
        ]
    }
}

struct LibraryView: View {
    @ObservedObject var library: LibraryStore

    @State private var isImporting = false
    @State private var pendingDeletion: Book?
    @State private var isShowingDeleteAlert = false

    var body: some View {
        NavigationStack {
            Group {
                if library.books.isEmpty {
                    EmptyLibraryView {
                        isImporting = true
                    }
                } else {
                    List {
                        ForEach(library.books) { book in
                            NavigationLink {
                                ReaderView(book: book, library: library)
                            } label: {
                                BookRow(book: book)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    pendingDeletion = book
                                    isShowingDeleteAlert = true
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("书架")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isImporting = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("导入小说")
                }
            }
            .fileImporter(
                isPresented: $isImporting,
                allowedContentTypes: BookImportTypes.allowed,
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    library.importBooks(from: urls)
                case .failure(let error):
                    guard (error as NSError).code != NSUserCancelledError else { return }
                    library.errorMessage = "导入失败：\(error.localizedDescription)"
                }
            }
            .confirmationDialog(
                "删除书籍？",
                isPresented: $isShowingDeleteAlert,
                titleVisibility: .visible
            ) {
                Button("删除", role: .destructive) {
                    if let pendingDeletion {
                        library.delete(pendingDeletion)
                    }
                    pendingDeletion = nil
                }
                Button("取消", role: .cancel) {
                    pendingDeletion = nil
                }
            } message: {
                Text("删除“\(pendingDeletion?.title ?? "")”及其本地阅读进度")
            }
            .alert(
                "提示",
                isPresented: Binding(
                    get: { library.errorMessage != nil },
                    set: { isPresented in
                        if !isPresented { library.errorMessage = nil }
                    }
                )
            ) {
                Button("好", role: .cancel) { library.errorMessage = nil }
            } message: {
                Text(library.errorMessage ?? "")
            }
        }
    }
}

private struct BookRow: View {
    let book: Book

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(book.title)
                    .font(.headline)
                    .lineLimit(2)

                Spacer(minLength: 8)

                Text(book.format.displayName)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 6) {
                if let author = book.author, !author.isEmpty {
                    Text(author)
                }
                Text("\(book.chapterCount) 章")
                Text(book.progressText)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)

            ProgressView(value: book.progress)
                .tint(.accentColor)
        }
        .padding(.vertical, 6)
    }
}

private struct EmptyLibraryView: View {
    let importAction: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("书架还是空的", systemImage: "books.vertical")
        } description: {
            Text("从“文件”导入 TXT 或 EPUB 小说")
        } actions: {
            Button("导入小说", action: importAction)
                .buttonStyle(.borderedProminent)
        }
    }
}
