import AlbumMintCore
import SwiftUI

@main
struct AlbumMintApp: App {
    @State private var viewModel = AppViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView(viewModel: viewModel)
                .frame(minWidth: 980, minHeight: 640)
        }
        .defaultSize(width: 1260, height: 820)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .help) {
                Button(L10n.text("Welcome to AlbumMint")) {
                    viewModel.openWelcomeSheet()
                }
            }
        }
    }
}
