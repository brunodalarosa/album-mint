import Foundation

public enum L10n {
    // The signed app has the .lproj directories at its root for macOS and TCC.
    // SwiftPM's command-line executable and XCTest use the package resource bundle.
    public static let bundle = Bundle.main.bundleIdentifier == "com.balzana.AlbumMint"
        ? Bundle.main : Bundle.module

    public static func text(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: bundle)
    }

    public static func items(_ count: Int) -> String {
        count == 1 ? text("1 item") : text("\(count) items")
    }

    public static func added(_ count: Int) -> String {
        count == 1 ? text("1 item added") : text("\(count) items added")
    }
}

extension MediaFilterMode {
    public var localizedTitle: String {
        switch self {
        case .all: L10n.text("All")
        case .photos: L10n.text("Photos")
        case .videos: L10n.text("Videos")
        }
    }
}
