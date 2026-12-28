import AlbumMintCore
import Foundation
import Photos

public enum PhotoKitAlbumWriter {
    private final class CountBox: @unchecked Sendable {
        var count: Int = 0
    }

    public static func createAlbum(
        title: String,
        assetIDs: [String]
    ) async throws -> AlbumWriteOutcome {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw PhotoLibraryError.emptyAlbumTitle
        }

        let uniqueIDs = deduplicatedIDs(assetIDs)
        if !uniqueIDs.isEmpty {
            let existingFetch = PHAsset.fetchAssets(withLocalIdentifiers: uniqueIDs, options: nil)
            if existingFetch.count == 0 {
                throw PhotoLibraryError.noMatchingAssetsFound
            }
        }

        let addedBox = CountBox()
        try await performLibraryChanges {
            let creationRequest = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: trimmed)
            guard !uniqueIDs.isEmpty else {
                addedBox.count = 0
                return
            }
            let assets = orderedAssets(for: uniqueIDs)
            addedBox.count = assets.count
            if !assets.isEmpty {
                creationRequest.addAssets(assets as NSArray)
            }
        }

        return AlbumWriteOutcome(
            albumTitle: trimmed,
            addedCount: addedBox.count,
            skippedDuplicateCount: 0,
            createdNewAlbum: true
        )
    }

    public static func addAssets(
        assetIDs: [String],
        toAlbum album: PhotoAlbumSummary
    ) async throws -> AlbumWriteOutcome {
        guard let collection = PHAssetCollection.fetchAssetCollections(
            withLocalIdentifiers: [album.id],
            options: nil
        ).firstObject else {
            throw PhotoLibraryError.albumNotFound(album.title)
        }

        var existingIDs: Set<String> = []
        let existingFetch = PHAsset.fetchAssets(in: collection, options: nil)
        existingFetch.enumerateObjects { asset, _, _ in
            existingIDs.insert(asset.localIdentifier)
        }

        let plan = AlbumWritePlanner.planAppend(
            selectedIDs: assetIDs,
            to: album,
            existingAlbumAssetIDs: existingIDs
        )

        if plan.assetIDsToAdd.isEmpty {
            return AlbumWriteOutcome(
                albumTitle: album.title,
                addedCount: 0,
                skippedDuplicateCount: plan.skippedDuplicateCount,
                createdNewAlbum: false
            )
        }

        let albumID = album.id
        let albumTitle = album.title
        let idsToAdd = plan.assetIDsToAdd
        let addedBox = CountBox()

        try await performLibraryChanges {
            guard let targetCollection = PHAssetCollection.fetchAssetCollections(
                withLocalIdentifiers: [albumID],
                options: nil
            ).firstObject else {
                return
            }
            guard let changeRequest = PHAssetCollectionChangeRequest(for: targetCollection) else {
                return
            }
            let assets = orderedAssets(for: idsToAdd)
            addedBox.count = assets.count
            if !assets.isEmpty {
                changeRequest.addAssets(assets as NSArray)
            }
        }

        if addedBox.count == 0 && !idsToAdd.isEmpty {
            throw PhotoLibraryError.albumNotFound(albumTitle)
        }

        return AlbumWriteOutcome(
            albumTitle: albumTitle,
            addedCount: addedBox.count,
            skippedDuplicateCount: plan.skippedDuplicateCount,
            createdNewAlbum: false
        )
    }

    private static func performLibraryChanges(
        _ changes: @escaping @Sendable () -> Void
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges(changes) { success, error in
                if let error {
                    continuation.resume(throwing: PhotoLibraryError.writeFailed(error.localizedDescription))
                } else if !success {
                    continuation.resume(throwing: PhotoLibraryError.writeFailed(L10n.text("Apple Photos could not complete the album update.")))
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }

    private static func deduplicatedIDs(_ assetIDs: [String]) -> [String] {
        var seen: Set<String> = []
        var ordered: [String] = []
        ordered.reserveCapacity(assetIDs.count)
        for id in assetIDs where !seen.contains(id) {
            seen.insert(id)
            ordered.append(id)
        }
        return ordered
    }

    private static func orderedAssets(for localIdentifiers: [String]) -> [PHAsset] {
        guard !localIdentifiers.isEmpty else { return [] }
        let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: localIdentifiers, options: nil)
        var byID: [String: PHAsset] = [:]
        byID.reserveCapacity(fetchResult.count)
        fetchResult.enumerateObjects { asset, _, _ in
            byID[asset.localIdentifier] = asset
        }
        return localIdentifiers.compactMap { byID[$0] }
    }
}
