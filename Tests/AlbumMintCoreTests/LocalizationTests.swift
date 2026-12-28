import AlbumMintCore
import Foundation
import XCTest

final class LocalizationTests: XCTestCase {
    private func table(_ name: String, language: String) throws -> [String: String] {
        let root = try XCTUnwrap(L10n.bundle.resourceURL)
        let url = root.appending(path: "\(language).lproj/\(name).strings")
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        return try XCTUnwrap(plist as? [String: String])
    }

    func testAllTranslationsHaveMatchingKeysArgumentsAndPermissionText() throws {
        XCTAssertEqual(L10n.bundle.developmentLocalization, "en")
        let english = try table("Localizable", language: "en")
        XCTAssertFalse(english.isEmpty)
        for language in ["en", "pt-BR", "fr", "es"] {
            let strings = try table("Localizable", language: language)
            XCTAssertEqual(Set(strings.keys), Set(english.keys), language)
            for (key, value) in strings {
                XCTAssertFalse(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                let placeholders = #/%(?:lld|@)/#
                XCTAssertEqual(key.matches(of: placeholders).map { String($0.output) },
                               value.matches(of: placeholders).map { String($0.output) },
                               "\(language) · \(key)")
            }
            let info = try table("InfoPlist", language: language)
            let usage = try XCTUnwrap(info["NSPhotoLibraryUsageDescription"])
            XCTAssertTrue(usage.contains("AlbumMint"))
            if language != "en" {
                XCTAssertNotEqual(usage, try table("InfoPlist", language: "en")["NSPhotoLibraryUsageDescription"])
            }
        }
    }

    func testBundleInterpolatesNumbersAndPreservesUserSuppliedTitles() throws {
        let title = "Été 100% 🎞️"
        let count = 7
        for (language, expected) in [
            ("en", "Create Album (7)"), ("pt-BR", "Criar álbum (7)"),
            ("fr", "Créer l’album (7)"), ("es", "Crear álbum (7)")
        ] {
            let root = try XCTUnwrap(L10n.bundle.resourceURL)
            let bundle = try XCTUnwrap(Bundle(url: root.appending(path: "\(language).lproj")))
            XCTAssertEqual(String(localized: "Create Album (\(count))", bundle: bundle), expected)
            XCTAssertTrue(String(localized: "Created “\(title)”", bundle: bundle).contains(title))
        }
    }
}
