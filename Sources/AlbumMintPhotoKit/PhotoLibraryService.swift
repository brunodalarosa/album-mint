import AlbumMintCore
import AppKit
import AVFoundation
import Foundation

public enum PhotoLibraryAuthorizationStatus: Equatable, Sendable {
    case notDetermined
    case authorized
    case limited
    case denied
    case restricted
}

public final class LibraryObservationToken: @unchecked Sendable {
    private let lock = NSLock()
    private var onInvalidate: (@Sendable () -> Void)?

    public init(onInvalidate: @escaping @Sendable () -> Void) {
        self.onInvalidate = onInvalidate
    }

    public func invalidate() {
        let handler: (@Sendable () -> Void)?
        lock.lock()
        handler = onInvalidate
        onInvalidate = nil
        lock.unlock()
        handler?()
    }

    deinit {
        invalidate()
    }
}

public enum PhotoPreviewContent: @unchecked Sendable {
    case image(NSImage)
    case playerItem(AVPlayerItem)
}

public struct AlbumWriteOutcome: Equatable, Sendable {
    public let albumTitle: String
    public let addedCount: Int
    public let skippedDuplicateCount: Int
    public let createdNewAlbum: Bool

    public init(
        albumTitle: String,
        addedCount: Int,
        skippedDuplicateCount: Int,
        createdNewAlbum: Bool
    ) {
        self.albumTitle = albumTitle
        self.addedCount = addedCount
        self.skippedDuplicateCount = skippedDuplicateCount
        self.createdNewAlbum = createdNewAlbum
    }
}

public enum PhotoLibraryError: LocalizedError, Equatable, Sendable {
    case emptyAlbumTitle
    case albumNotFound(String)
    case noMatchingAssetsFound
    case unauthorized
    case writeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .emptyAlbumTitle:
            return L10n.text("Please enter an album name.")
        case .albumNotFound(let title):
            return L10n.text("The target album “\(title)” could not be found in Apple Photos.")
        case .noMatchingAssetsFound:
            return L10n.text("No matching photos or videos were found in Apple Photos.")
        case .unauthorized:
            return L10n.text("Photos library permission is required to read or write albums.")
        case .writeFailed(let message):
            return message
        }
    }
}

public protocol PhotoLibraryService: Sendable {
    var isDemoMode: Bool { get }
    func authorizationStatus() -> PhotoLibraryAuthorizationStatus
    func requestAuthorizationIfNeeded() async -> PhotoLibraryAuthorizationStatus
    func fetchAllMetadataItems() async throws -> [PhotoItem]
    func fetchUserAlbums() async throws -> [PhotoAlbumSummary]
    func fetchAssetIDs(inAlbumID albumID: String) async throws -> Set<String>
    func loadThumbnail(for itemID: String, targetSize: CGSize) async -> NSImage?
    func loadQuickPreview(for item: PhotoItem) async -> PhotoPreviewContent?
    func createAlbum(title: String, assetIDs: [String]) async throws -> AlbumWriteOutcome
    func addAssets(assetIDs: [String], toAlbum album: PhotoAlbumSummary) async throws -> AlbumWriteOutcome
    func observeLibraryChanges(_ handler: @escaping @Sendable () -> Void) -> LibraryObservationToken?
}
