import Foundation

public enum AlbumWritePlanner {
    public struct AppendPlan: Equatable, Sendable {
        public let targetAlbum: PhotoAlbumSummary
        public let assetIDsToAdd: [String]
        public let skippedDuplicateCount: Int

        public init(
            targetAlbum: PhotoAlbumSummary,
            assetIDsToAdd: [String],
            skippedDuplicateCount: Int
        ) {
            self.targetAlbum = targetAlbum
            self.assetIDsToAdd = assetIDsToAdd
            self.skippedDuplicateCount = skippedDuplicateCount
        }
    }

    public static func finalItems(
        matchedItems: [PhotoItem],
        excludedIDs: Set<String>
    ) -> [PhotoItem] {
        if excludedIDs.isEmpty { return matchedItems }
        return matchedItems.filter { !excludedIDs.contains($0.id) }
    }

    public static func dateSpan(of items: [PhotoItem]) -> (earliest: Date, latest: Date)? {
        let dates = items.compactMap(\.creationDate)
        guard let earliest = dates.min(), let latest = dates.max() else {
            return nil
        }
        return (earliest, latest)
    }

    public static func mediaCounts(of items: [PhotoItem]) -> (photos: Int, videos: Int) {
        var photos = 0
        var videos = 0
        for item in items {
            switch item.mediaKind {
            case .photo:
                photos += 1
            case .video:
                videos += 1
            }
        }
        return (photos, videos)
    }

    public static func exactNameCollisions(
        title: String,
        in albums: [PhotoAlbumSummary]
    ) -> [PhotoAlbumSummary] {
        let normalized = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return [] }
        return albums.filter {
            $0.title.trimmingCharacters(in: .whitespacesAndNewlines) == normalized
        }
    }

    public static func planAppend(
        selectedIDs: [String],
        to album: PhotoAlbumSummary,
        existingAlbumAssetIDs: Set<String>
    ) -> AppendPlan {
        var seen = existingAlbumAssetIDs
        var toAdd: [String] = []
        var skipped = 0

        for id in selectedIDs {
            if seen.contains(id) {
                skipped += 1
            } else {
                seen.insert(id)
                toAdd.append(id)
            }
        }

        return AppendPlan(
            targetAlbum: album,
            assetIDsToAdd: toAdd,
            skippedDuplicateCount: skipped
        )
    }
}
