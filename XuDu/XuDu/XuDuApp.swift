import SwiftUI

@main
struct XuDuApp: App {
    @StateObject private var library = LibraryStore()

    var body: some Scene {
        WindowGroup {
            LibraryView(library: library)
                .onOpenURL { url in
                    Task {
                        await library.importOpenedFile(at: url)
                    }
                }
        }
    }
}
