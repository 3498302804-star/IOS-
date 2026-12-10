import SwiftUI

struct AddBookmarkView: View {
    let isAlreadySaved: Bool
    let addBookmark: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if isAlreadySaved {
                Label("已添加此处书签", systemImage: "bookmark.fill")
                    .font(.headline)
                    .padding(.leading, 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Button(action: addBookmark) {
                    VStack(spacing: 11) {
                        Image(systemName: "bookmark.badge.plus")
                            .font(.system(size: 30, weight: .regular))
                            .frame(width: 86, height: 86)
                            .background(Color.primary.opacity(0.045), in: Circle())
                        Text("添加书签")
                            .font(.subheadline)
                    }
                    .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("添加当前阅读位置的书签")
            }

            Spacer(minLength: 16)

            Button("取消") {
                dismiss()
            }
            .font(.title3)
            .frame(maxWidth: .infinity, minHeight: 54)
        }
        .foregroundStyle(.primary)
        .padding(25)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
    }
}
