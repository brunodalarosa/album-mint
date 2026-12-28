import AlbumMintCore
import AlbumMintPhotoKit
@preconcurrency import AVFoundation
import XCTest

final class DemoPhotoLibraryServiceTests: XCTestCase {
    func testDemoModeMetadataAndLibraryComposition() async throws {
        let fixedNow = Date(timeIntervalSince1970: 1_780_000_000)
        let service = DemoPhotoLibraryService(now: fixedNow)

        XCTAssertTrue(service.isDemoMode)
        XCTAssertEqual(service.authorizationStatus(), .authorized)
        let requested = await service.requestAuthorizationIfNeeded()
        XCTAssertEqual(requested, .authorized)
        XCTAssertNil(service.observeLibraryChanges { })

        let items = try await service.fetchAllMetadataItems()
        XCTAssertEqual(items.count, 72)

        // Verify Montreal + Kyoto clusters, missing-GPS items, screenshots, videos, and overnight timestamps.
        let montrealCenter = GeoCoordinate(latitude: 45.5048, longitude: -73.5535)
        let kyotoCenter = GeoCoordinate(latitude: 35.0116, longitude: 135.7681)

        let montrealItems = items.filter { item in
            guard let coord = item.coordinate else { return false }
            return GeoCoordinate.haversineMeters(from: montrealCenter, to: coord) < 15_000
        }
        let kyotoItems = items.filter { item in
            guard let coord = item.coordinate else { return false }
            return GeoCoordinate.haversineMeters(from: kyotoCenter, to: coord) < 15_000
        }
        let missingGPSItems = items.filter { $0.coordinate == nil }
        let screenshots = items.filter(\.isScreenshot)
        let videos = items.filter { $0.mediaKind == .video }

        XCTAssertEqual(montrealItems.count, 52)
        XCTAssertEqual(kyotoItems.count, 12)
        XCTAssertEqual(missingGPSItems.count, 8)
        XCTAssertEqual(screenshots.count, 8)
        XCTAssertEqual(videos.count, 6)

        let overnightFilter = TimeOfDayFilter(fromMinutes: 21 * 60, throughMinutes: 3 * 60)
        let overnightMatches = items.filter { overnightFilter.matches($0.creationDate) }
        XCTAssertFalse(overnightMatches.isEmpty)
    }

    func testFetchUserAlbumsAndAssetIDs() async throws {
        let service = DemoPhotoLibraryService()
        let albums = try await service.fetchUserAlbums()

        XCTAssertEqual(Set(albums.map(\.title)), [L10n.text("Best of Summer"), L10n.text("Montreal Weekend")])
        for album in albums {
            let ids = try await service.fetchAssetIDs(inAlbumID: album.id)
            XCTAssertEqual(ids.count, album.assetCount)
            XCTAssertFalse(ids.isEmpty)
        }

        do {
            _ = try await service.fetchAssetIDs(inAlbumID: "non-existent-album")
            XCTFail("Expected PhotoLibraryError.albumNotFound")
        } catch let error as PhotoLibraryError {
            XCTAssertEqual(error, .albumNotFound("non-existent-album"))
        }
    }

    func testCreateAlbumUpdatesAlbumsAndRejectsWhitespaceOnlyTitle() async throws {
        let service = DemoPhotoLibraryService()
        let items = try await service.fetchAllMetadataItems()
        let sampleIDs = Array(items.prefix(4).map(\.id))

        for badTitle in ["", "   ", "\n\t "] {
            do {
                _ = try await service.createAlbum(title: badTitle, assetIDs: sampleIDs)
                XCTFail("Expected emptyAlbumTitle for '\(badTitle)'")
            } catch let error as PhotoLibraryError {
                XCTAssertEqual(error, .emptyAlbumTitle)
            }
        }

        let outcome = try await service.createAlbum(
            title: "  Kyoto Highlights  ",
            assetIDs: sampleIDs + [sampleIDs[0], "unknown-asset-id"]
        )
        XCTAssertEqual(outcome.albumTitle, "Kyoto Highlights")
        XCTAssertEqual(outcome.addedCount, 4)
        XCTAssertEqual(outcome.skippedDuplicateCount, 0)
        XCTAssertTrue(outcome.createdNewAlbum)

        let albums = try await service.fetchUserAlbums()
        let created = try XCTUnwrap(albums.first { $0.title == "Kyoto Highlights" })
        XCTAssertEqual(created.assetCount, 4)

        let storedIDs = try await service.fetchAssetIDs(inAlbumID: created.id)
        XCTAssertEqual(storedIDs, Set(sampleIDs))
    }

    func testAddAssetsSkipsDuplicatesAndNoOpsAt100PercentOverlap() async throws {
        let service = DemoPhotoLibraryService()
        let items = try await service.fetchAllMetadataItems()
        let albums = try await service.fetchUserAlbums()
        let target = try XCTUnwrap(albums.first { $0.id == "demo-album-montreal-weekend" })
        let existingIDs = try await service.fetchAssetIDs(inAlbumID: target.id)

        let newIDs = items.map(\.id).filter { !existingIDs.contains($0) }.prefix(3)
        let overlapBatch = Array(existingIDs.prefix(2)) + Array(newIDs)

        let partialOutcome = try await service.addAssets(assetIDs: overlapBatch, toAlbum: target)
        XCTAssertEqual(partialOutcome.albumTitle, target.title)
        XCTAssertEqual(partialOutcome.addedCount, 3)
        XCTAssertEqual(partialOutcome.skippedDuplicateCount, 2)
        XCTAssertFalse(partialOutcome.createdNewAlbum)

        let updatedIDs = try await service.fetchAssetIDs(inAlbumID: target.id)
        XCTAssertEqual(updatedIDs.count, existingIDs.count + 3)

        // 100%-duplicate clean no-op
        let duplicateBatch = Array(updatedIDs.prefix(5))
        let noOpOutcome = try await service.addAssets(assetIDs: duplicateBatch, toAlbum: target)
        XCTAssertEqual(noOpOutcome.albumTitle, target.title)
        XCTAssertEqual(noOpOutcome.addedCount, 0)
        XCTAssertEqual(noOpOutcome.skippedDuplicateCount, duplicateBatch.count)
        XCTAssertFalse(noOpOutcome.createdNewAlbum)

        let finalIDs = try await service.fetchAssetIDs(inAlbumID: target.id)
        XCTAssertEqual(finalIDs, updatedIDs)
    }

    func testEveryDemoThumbnailIncludingNightScenesRenders() async throws {
        let service = DemoPhotoLibraryService()
        let items = try await service.fetchAllMetadataItems()
        XCTAssertEqual(items.count, 72)
        for item in items {
            let image = await service.loadThumbnail(for: item.id, targetSize: CGSize(width: 160, height: 160))
            XCTAssertNotNil(image, item.id)
        }
    }

    @MainActor
    func testLoadThumbnailAndQuickPreviewForPhotoAndVideo() async throws {
        let service = DemoPhotoLibraryService()
        let items = try await service.fetchAllMetadataItems()
        let photoItem = try XCTUnwrap(items.first { $0.mediaKind == .photo && !$0.isScreenshot })
        let videoItem = try XCTUnwrap(items.first { $0.mediaKind == .video })

        let thumb = await service.loadThumbnail(for: photoItem.id, targetSize: CGSize(width: 240, height: 240))
        XCTAssertNotNil(thumb)
        let missingThumb = await service.loadThumbnail(for: "missing-id", targetSize: CGSize(width: 240, height: 240))
        XCTAssertNil(missingThumb)

        let photoPreview = await service.loadQuickPreview(for: photoItem)
        switch photoPreview {
        case .image(let image):
            XCTAssertGreaterThan(image.size.width, 0)
            XCTAssertGreaterThan(image.size.height, 0)
        default:
            XCTFail("Expected image preview for photo item")
        }

        let videoPreview = await service.loadQuickPreview(for: videoItem)
        switch videoPreview {
        case .playerItem(let playerItem):
            let maybeURLAsset = playerItem.asset as? AVURLAsset
            let urlAsset = try XCTUnwrap(maybeURLAsset)
            XCTAssertTrue(FileManager.default.fileExists(atPath: urlAsset.url.path))
            let tracks = try await urlAsset.loadTracks(withMediaType: .video)
            XCTAssertFalse(tracks.isEmpty)
        default:
            XCTFail("Expected playerItem preview for video item")
        }
    }
}
