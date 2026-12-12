import SwiftUI

struct BookSearchView: View {
    @Binding var query: String
    let results: [BookSearchResult]
    let isSearching: Bool
    let errorMessage: String?
    let search: () -> Void
    let selectResult: (BookSearchResult) -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var isQueryFocused: Bool

    var body: some View {
        NavigationStack {
            Group {
                if isSearching {
                    ProgressView("正在搜索整本书…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage {
                    ContentUnavailableView {
                        Label("搜索失败", systemImage: "exclamationmark.magnifyingglass")
                    } description: {
                        Text(errorMessage)
                    } actions: {
                        Button("重试", action: search)
                    }
                } else if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ContentUnavailableView(
                        "搜索整本书",
                        systemImage: "text.magnifyingglass",
                        description: Text("输入关键词查找当前书籍中的段落")
                    )
                } else if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    List(results) { result in
                        Button {
                            selectResult(result)
                        } label: {
                            SearchResultRow(result: result, query: query)
                        }
                        .buttonStyle(.plain)
                        .listRowSeparator(.visible)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("搜索整本书")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "输入关键词")
            .searchFocused($isQueryFocused)
            .onChange(of: query) { _, _ in search() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

private struct SearchResultRow: View {
    let result: BookSearchResult
    let query: String

    private var highlightedExcerpt: Text {
        let snippet = result.snippet()
        let source = snippet.text as NSString
        let lower = min(max(snippet.matchRange.lowerBound, 0), source.length)
        let upper = min(max(snippet.matchRange.upperBound, lower), source.length)
        let prefix = source.substring(to: lower)
        let match = source.substring(with: NSRange(location: lower, length: upper - lower))
        let suffix = source.substring(from: upper)
        return Text(prefix).foregroundColor(.secondary) +
            Text(match).foregroundColor(.orange).bold() +
            Text(suffix).foregroundColor(.secondary)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(result.chapterTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("第 \(result.position.paragraph + 1) 段")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Text(highlightedExcerpt)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("跳转到关键词所在位置")
    }
}
