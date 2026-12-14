import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum BookImportTypes {
    static let allowed: [UTType] = [
        .item,
        .text,
        .plainText,
        UTType(importedAs: "org.idpf.epub-container", conformingTo: .data)
    ]
}

struct LibraryView: View {
    @ObservedObject var library: LibraryStore

    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("readerBrightness") private var readerBrightness = 0.75
    @AppStorage("readerEyeProtection") private var readerEyeProtection = false
    @StateObject private var brightnessController = ScreenBrightnessController()
    @State private var isShowingDocumentPicker = false
    @State private var pendingDeletion: Book?
    @State private var isShowingDeleteAlert = false

    var body: some View {
        NavigationStack {
            Group {
                if library.books.isEmpty {
                    EmptyLibraryView(isImporting: library.isImporting) {
                        isShowingDocumentPicker = true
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
                    importButton
                }
            }
            .sheet(isPresented: $isShowingDocumentPicker) {
                FilePickerBridge(isPresented: $isShowingDocumentPicker) { urls in
                    Task {
                        await library.importBooks(from: urls, removeSourceFilesAfterImport: true)
                    }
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
                library.errorMessage == nil ? "导入完成" : "导入失败",
                isPresented: Binding(
                    get: { library.errorMessage != nil || library.statusMessage != nil },
                    set: { isPresented in
                        if !isPresented {
                            library.errorMessage = nil
                            library.statusMessage = nil
                        }
                    }
                )
            ) {
                Button("好", role: .cancel) {
                    library.errorMessage = nil
                    library.statusMessage = nil
                }
            } message: {
                Text(library.errorMessage ?? library.statusMessage ?? "")
            }
        }
        .onAppear(perform: applyAppBrightness)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { applyAppBrightness() }
            else { brightnessController.deactivate() }
        }
        .onChange(of: readerBrightness) { _, _ in updateAppBrightness() }
        .onChange(of: readerEyeProtection) { _, _ in updateAppBrightness() }
    }

    private var targetBrightness: Double {
        ScreenBrightnessPolicy.target(
            brightness: readerBrightness,
            eyeProtection: readerEyeProtection
        )
    }

    private func applyAppBrightness() {
        brightnessController.activate(target: targetBrightness)
    }

    private func updateAppBrightness() {
        guard scenePhase == .active else { return }
        brightnessController.updateTarget(targetBrightness)
    }

    private var importButton: some View {
        Button {
            isShowingDocumentPicker = true
        } label: {
            if library.isImporting {
                ProgressView()
            } else {
                Image(systemName: "plus")
            }
        }
        .disabled(library.isImporting)
        .accessibilityLabel(library.isImporting ? "正在导入小说" : "导入小说")
    }

}

private struct FilePickerBridge: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let onPick: ([URL]) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: BookImportTypes.allowed,
            asCopy: true
        )
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(isPresented: $isPresented, onPick: onPick)
    }

    @MainActor
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        @Binding var isPresented: Bool
        let onPick: ([URL]) -> Void

        init(isPresented: Binding<Bool>, onPick: @escaping ([URL]) -> Void) {
            _isPresented = isPresented
            self.onPick = onPick
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls)
            isPresented = false
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            isPresented = false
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
    let isImporting: Bool
    let importAction: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("书架还是空的", systemImage: "books.vertical")
        } description: {
            Text("从“文件”导入 TXT 或 EPUB 小说")
        } actions: {
            Button(isImporting ? "正在导入…" : "导入小说", action: importAction)
                .buttonStyle(.borderedProminent)
                .disabled(isImporting)
        }
    }
}
