import CoreGraphics
import Foundation

public struct GeoCoordinate: Equatable, Hashable, Sendable, Codable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    public static func haversineMeters(from a: GeoCoordinate, to b: GeoCoordinate) -> Double {
        let earthRadiusMeters = 6_371_000.0
        let dLat = (b.latitude - a.latitude) * .pi / 180.0
        let dLon = (b.longitude - a.longitude) * .pi / 180.0
        let lat1 = a.latitude * .pi / 180.0
        let lat2 = b.latitude * .pi / 180.0

        let sinHalfLat = sin(dLat / 2.0)
        let sinHalfLon = sin(dLon / 2.0)
        let h = sinHalfLat * sinHalfLat + cos(lat1) * cos(lat2) * sinHalfLon * sinHalfLon
        let clampedSqrt = min(1.0, sqrt(max(0.0, h)))
        return 2.0 * earthRadiusMeters * asin(clampedSqrt)
    }
}

public enum MediaKind: String, Equatable, Hashable, Sendable, CaseIterable {
    case photo
    case video
}

public struct PhotoItem: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let creationDate: Date?
    public let coordinate: GeoCoordinate?
    public let mediaKind: MediaKind
    public let isScreenshot: Bool
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let durationSeconds: TimeInterval

    public init(
        id: String,
        creationDate: Date?,
        coordinate: GeoCoordinate?,
        mediaKind: MediaKind,
        isScreenshot: Bool = false,
        pixelWidth: Int = 1200,
        pixelHeight: Int = 900,
        durationSeconds: TimeInterval = 0
    ) {
        self.id = id
        self.creationDate = creationDate
        self.coordinate = coordinate
        self.mediaKind = mediaKind
        self.isScreenshot = isScreenshot
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.durationSeconds = durationSeconds
    }

    public var aspectRatio: CGFloat {
        let width = CGFloat(max(pixelWidth, 1))
        let height = CGFloat(max(pixelHeight, 1))
        let raw = width / height
        return min(max(raw, 0.45), 2.2)
    }
}

public struct PhotoAlbumSummary: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let assetCount: Int

    public init(id: String, title: String, assetCount: Int) {
        self.id = id
        self.title = title
        self.assetCount = assetCount
    }
}
