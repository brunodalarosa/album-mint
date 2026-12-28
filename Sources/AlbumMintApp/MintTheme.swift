import AlbumMintCore
import SwiftUI

public enum MintTheme {
    public static let accent = Color(red: 0.12, green: 0.68, blue: 0.48)
    public static let freshMint = Color(red: 0.34, green: 0.86, blue: 0.66)
    public static let deepMint = Color(red: 0.05, green: 0.31, blue: 0.23)

    public static let circleFill = accent.opacity(0.18)
    public static let circleStroke = accent.opacity(0.85)
    public static let dotOutside = Color.secondary.opacity(0.75)

    public static let cardCornerRadius: CGFloat = 16
    public static let tileCornerRadius: CGFloat = 12

    public static func formattedDate(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }

    public static func formattedDateTime(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    public static func formattedDateSpan(_ span: (earliest: Date, latest: Date)?) -> String {
        guard let span else { return L10n.text("No dated items") }
        let start = formattedDate(span.earliest)
        let end = formattedDate(span.latest)
        return start == end ? start : "\(start) – \(end)"
    }

    public static func formattedBreakdown(photos: Int, videos: Int) -> String {
        var parts: [String] = []
        if photos > 0 {
            parts.append(photos == 1 ? L10n.text("1 photo") : L10n.text("\(photos) photos"))
        }
        if videos > 0 {
            parts.append(videos == 1 ? L10n.text("1 video") : L10n.text("\(videos) videos"))
        }
        return parts.isEmpty ? L10n.items(0) : parts.joined(separator: " · ")
    }

    public static func formattedCoordinate(_ coordinate: GeoCoordinate) -> String {
        let latDir = coordinate.latitude >= 0 ? "N" : "S"
        let lonDir = coordinate.longitude >= 0 ? L10n.text("E") : L10n.text("W")
        return String(
            format: "%.4f° %@, %.4f° %@",
            locale: Locale.current,
            abs(coordinate.latitude),
            latDir,
            abs(coordinate.longitude),
            lonDir
        )
    }
}
