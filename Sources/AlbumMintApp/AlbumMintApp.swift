import AlbumMintCore
import AppKit
import SwiftUI

public enum AlbumMintAbout {
    public static let designerLine = "Designed by Bruno Dala Rosa"
    public static let openSourceLine = "Proudly OpenSource"

    @MainActor
    public static func makeCredits() -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.paragraphSpacing = 4

        let result = NSMutableAttributedString(
            string: "\(designerLine)\n",
            attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .medium),
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraph
            ]
        )
        result.append(
            NSAttributedString(
                string: openSourceLine,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold),
                    .foregroundColor: NSColor(MintTheme.accent),
                    .paragraphStyle: paragraph
                ]
            )
        )
        return result
    }

    @MainActor
    public static func showStandardPanel() {
        NSApp.orderFrontStandardAboutPanel(
            options: [.credits: makeCredits()]
        )
    }
}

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
            CommandGroup(replacing: .appInfo) {
                Button(L10n.text("About AlbumMint")) {
                    AlbumMintAbout.showStandardPanel()
                }
            }
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .help) {
                Button(L10n.text("AlbumMint Help")) {
                    viewModel.openHelpSheet()
                }
                .keyboardShortcut("?", modifiers: .command)

                Button(L10n.text("Welcome to AlbumMint")) {
                    viewModel.openWelcomeSheet()
                }
            }
        }
    }
}
