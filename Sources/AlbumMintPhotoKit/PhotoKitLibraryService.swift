import AlbumMintCore
import AppKit
import AVFoundation
import Foundation
import Photos

public final class PhotoKitLibraryService: PhotoLibraryService, @unchecked Sendable {
    public let isDemoMode: Bool = false

    public init() {}

    public func authorizationStatus() -> PhotoLibraryAuthorizationStatus {
        Self.mapStatus(PHPhotoLibrary.authorizationStatus(for: .readWrite))
    }

    public func requestAuthorizationIfNeeded() async -> PhotoLibraryAuthorizationStatus {
        let current = authorizationStatus()
        guard current == .notDetermined else {
            return current
        }
        let updated = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return Self.mapStatus(updated)
    }

    public func fetchAllMetadataItems() async throws -> [PhotoItem] {
        let status = authorizationStatus()
        guard status == .authorized || status == .limited else {
            throw PhotoLibraryError.unauthorized
        }

        return await Task.detached(priority: .userInitiated) {
            let options = PHFetchOptions()
            options.includeHiddenAssets = false
            options.includeAllBurstAssets = false
            options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]

            let fetchResult = PHAsset.fetchAssets(with: options)
            var items: [PhotoItem] = []
            items.reserveCapacity(fetchResult.count)

            fetchResult.enumerateObjects { asset, _, _ in
                let mediaKind: MediaKind
                switch asset.mediaType {
                case .image:
                    mediaKind = .photo
                case .video:
                    mediaKind = .video
                default:
                    return
                }

                let coordinate = asset.location.map { loc in
                    GeoCoordinate(
                        latitude: loc.coordinate.latitude,
                        longitude: loc.coordinate.longitude
                    )
                }

                items.append(
                    PhotoItem(
                        id: asset.localIdentifier,
                        creationDate: asset.creationDate,
                        coordinate: coordinate,
                        mediaKind: mediaKind,
                        isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                        pixelWidth: asset.pixelWidth,
                        pixelHeight: asset.pixelHeight,
                        durationSeconds: asset.mediaType == .video ? asset.duration : 0
                    )
                )
            }
            return items
        }.value
    }

    public func fetchUserAlbums() async throws -> [PhotoAlbumSummary] {
        let status = authorizationStatus()
        guard status == .authorized || status == .limited else {
            throw PhotoLibraryError.unauthorized
        }

        return await Task.detached(priority: .userInitiated) {
            let collections = PHAssetCollection.fetchAssetCollections(
                with: .album,
                subtype: .albumRegular,
                options: nil
            )
            var summaries: [PhotoAlbumSummary] = []
            summaries.reserveCapacity(collections.count)

            collections.enumerateObjects { collection, _, _ in
                guard collection.canPerform(.addContent) else { return }
                let title = collection.localizedTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
                let resolvedTitle = (title?.isEmpty == false) ? title! : L10n.text("Untitled Album")
                let count = PHAsset.fetchAssets(in: collection, options: nil).count
                summaries.append(
                    PhotoAlbumSummary(
                        id: collection.localIdentifier,
                        title: resolvedTitle,
                        assetCount: count
                    )
                )
            }

            summaries.sort {
                $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
            return summaries
        }.value
    }

    public func fetchAssetIDs(inAlbumID albumID: String) async throws -> Set<String> {
        let status = authorizationStatus()
        guard status == .authorized || status == .limited else {
            throw PhotoLibraryError.unauthorized
        }

        // This nonisolated async method runs off the main actor and retains task cancellation.
        try Task.checkCancellation()
        guard let collection = PHAssetCollection.fetchAssetCollections(
            withLocalIdentifiers: [albumID],
            options: nil
        ).firstObject else {
            throw PhotoLibraryError.albumNotFound(albumID)
        }

        let assets = PHAsset.fetchAssets(in: collection, options: nil)
        var ids: Set<String> = []
        ids.reserveCapacity(assets.count)
        assets.enumerateObjects { asset, _, stop in
            if Task.isCancelled {
                stop.pointee = true
                return
            }
            ids.insert(asset.localIdentifier)
        }
        try Task.checkCancellation()
        return ids
    }

    public func loadThumbnail(for itemID: String, targetSize: CGSize) async -> NSImage? {
        let size = CGSize(width: max(targetSize.width, 64), height: max(targetSize.height, 64))
        guard case let .image(image) = await requestImage(id: itemID, size: size, thumbnail: true) else {
            return nil
        }
        return image
    }

    public func loadQuickPreview(for item: PhotoItem) async -> PhotoPreviewContent? {
        if item.mediaKind != .video {
            return await requestImage(id: item.id, size: CGSize(width: 2400, height: 2400), thumbnail: false)
        }

        guard !Task.isCancelled,
              let asset = PHAsset.fetchAssets(withLocalIdentifiers: [item.id], options: nil).firstObject
        else { return nil }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic
        return await MediaRequest().run { finish in
            PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { player, _ in
                finish(player.map(PhotoPreviewContent.playerItem))
            }
        }
    }

    private func requestImage(id: String, size: CGSize, thumbnail: Bool) async -> PhotoPreviewContent? {
        guard !Task.isCancelled,
              let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
        else { return nil }
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.resizeMode = thumbnail ? .fast : .exact
        options.isSynchronous = false
        return await MediaRequest().run { finish in
            PHImageManager.default().requestImage(
                for: asset, targetSize: size,
                contentMode: thumbnail ? .aspectFill : .aspectFit, options: options
            ) { image, info in
                if info?[PHImageCancelledKey] as? Bool == true || info?[PHImageErrorKey] != nil {
                    finish(nil)
                } else if info?[PHImageResultIsDegradedKey] as? Bool != true {
                    finish(image.map(PhotoPreviewContent.image))
                }
            }
        }
    }

    public func createAlbum(title: String, assetIDs: [String]) async throws -> AlbumWriteOutcome {
        try await PhotoKitAlbumWriter.createAlbum(title: title, assetIDs: assetIDs)
    }

    public func addAssets(assetIDs: [String], toAlbum album: PhotoAlbumSummary) async throws -> AlbumWriteOutcome {
        try await PhotoKitAlbumWriter.addAssets(assetIDs: assetIDs, toAlbum: album)
    }

    public func observeLibraryChanges(_ handler: @escaping @Sendable () -> Void) -> LibraryObservationToken? {
        let shim = PhotoChangeObserverShim(handler: handler)
        PHPhotoLibrary.shared().register(shim)
        return LibraryObservationToken {
            PHPhotoLibrary.shared().unregisterChangeObserver(shim)
        }
    }

    private static func mapStatus(_ status: PHAuthorizationStatus) -> PhotoLibraryAuthorizationStatus {
        switch status {
        case .notDetermined:
            return .notDetermined
        case .authorized:
            return .authorized
        case .limited:
            return .limited
        case .denied:
            return .denied
        case .restricted:
            return .restricted
        @unknown default:
            return .denied
        }
    }
}

/// PhotoKit can call back before returning the request ID. Cancellation can also
/// arrive during registration, so never hold the lock while calling PhotoKit.
final class MediaRequest: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<PhotoPreviewContent?, Never>?
    private var requestID: PHImageRequestID?
    private var cancelled = false
    private let cancelRequest: @Sendable (PHImageRequestID) -> Void

    init(cancel: @escaping @Sendable (PHImageRequestID) -> Void = { PHImageManager.default().cancelImageRequest($0) }) {
        cancelRequest = cancel
    }

    func run(
        start: (@escaping @Sendable (PhotoPreviewContent?) -> Void) -> PHImageRequestID
    ) async -> PhotoPreviewContent? {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let shouldStart = lock.withLock {
                    if cancelled { return false }
                    self.continuation = continuation
                    return true
                }
                guard shouldStart else {
                    continuation.resume(returning: nil)
                    return
                }
                let id = start { [self] result in finish(result) }
                let cancelNow = lock.withLock {
                    requestID = id
                    return cancelled
                }
                if cancelNow { cancelRequest(id) }
            }
        } onCancel: {
            self.finish(nil, cancelling: true)
        }
    }

    private func finish(_ result: PhotoPreviewContent?, cancelling: Bool = false) {
        let (pending, id) = lock.withLock {
            if cancelling { cancelled = true }
            defer { continuation = nil }
            return (continuation, requestID)
        }
        guard let pending else { return }
        if cancelling, let id { cancelRequest(id) }
        pending.resume(returning: result)
    }
}

private final class PhotoChangeObserverShim: NSObject, PHPhotoLibraryChangeObserver, @unchecked Sendable {
    private let handler: @Sendable () -> Void

    init(handler: @escaping @Sendable () -> Void) {
        self.handler = handler
        super.init()
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        handler()
    }
}
