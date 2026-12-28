import AlbumMintCore
import XCTest

final class AlbumWritePlannerTests: XCTestCase {
    private func makeItem(
        id: String,
        date: Date? = nil,
        mediaKind: MediaKind = .photo
    ) -> PhotoItem {
        PhotoItem(
            id: id,
            creationDate: date,
            coordinate: nil,
            mediaKind: mediaKind
        )
    }

    func testFinalItemsExcludesAndRestoresInOrder() {
        let items = [
            makeItem(id: "1"),
            makeItem(id: "2"),
            makeItem(id: "3"),
            makeItem(id: "4")
        ]

        var excluded: Set<String> = ["2", "4"]
        XCTAssertEqual(
            AlbumWritePlanner.finalItems(matchedItems: items, excludedIDs: excluded).map(\.id),
            ["1", "3"]
        )

        excluded.remove("2")
        XCTAssertEqual(
            AlbumWritePlanner.finalItems(matchedItems: items, excludedIDs: excluded).map(\.id),
            ["1", "2", "3"]
        )
    }

    func testMediaCountsAndDateSpan() {
        let d1 = Date(timeIntervalSince1970: 1_700_000_000)
        let d2 = Date(timeIntervalSince1970: 1_700_500_000)
        let d3 = Date(timeIntervalSince1970: 1_701_000_000)

        let items = [
            makeItem(id: "p1", date: d2, mediaKind: .photo),
            makeItem(id: "p2", date: nil, mediaKind: .photo),
            makeItem(id: "v1", date: d1, mediaKind: .video),
            makeItem(id: "v2", date: d3, mediaKind: .video)
        ]

        let counts = AlbumWritePlanner.mediaCounts(of: items)
        XCTAssertEqual(counts.photos, 2)
        XCTAssertEqual(counts.videos, 2)

        let span = AlbumWritePlanner.dateSpan(of: items)
        XCTAssertEqual(span?.earliest, d1)
        XCTAssertEqual(span?.latest, d3)

        XCTAssertEqual(AlbumWritePlanner.mediaCounts(of: []).photos, 0)
        XCTAssertEqual(AlbumWritePlanner.mediaCounts(of: []).videos, 0)
        XCTAssertNil(AlbumWritePlanner.dateSpan(of: []))
        XCTAssertNil(AlbumWritePlanner.dateSpan(of: [makeItem(id: "nil-only", date: nil)]))
    }

    func testExactNameCollisionsRespectsTrimAndCaseSensitivity() {
        let albums = [
            PhotoAlbumSummary(id: "a1", title: "Montreal Weekend", assetCount: 10),
            PhotoAlbumSummary(id: "a2", title: "  Kyoto Nights  ", assetCount: 5),
            PhotoAlbumSummary(id: "a3", title: "montreal weekend", assetCount: 3)
        ]

        let exact = AlbumWritePlanner.exactNameCollisions(title: "  Montreal Weekend ", in: albums)
        XCTAssertEqual(exact.map(\.id), ["a1"])

        let padded = AlbumWritePlanner.exactNameCollisions(title: "Kyoto Nights", in: albums)
        XCTAssertEqual(padded.map(\.id), ["a2"])

        let differentCase = AlbumWritePlanner.exactNameCollisions(title: "MONTREAL WEEKEND", in: albums)
        XCTAssertTrue(differentCase.isEmpty)

        let blank = AlbumWritePlanner.exactNameCollisions(title: "   \n\t ", in: albums)
        XCTAssertTrue(blank.isEmpty)
    }

    func testPlanAppendDuplicateSkippingScenarios() {
        let album = PhotoAlbumSummary(id: "a1", title: "Target", assetCount: 3)
        let existing: Set<String> = ["x1", "x2", "x3"]

        // Zero overlap
        let zeroOverlap = AlbumWritePlanner.planAppend(
            selectedIDs: ["n1", "n2", "n1"],
            to: album,
            existingAlbumAssetIDs: existing
        )
        XCTAssertEqual(zeroOverlap.targetAlbum, album)
        XCTAssertEqual(zeroOverlap.assetIDsToAdd, ["n1", "n2"])
        XCTAssertEqual(zeroOverlap.skippedDuplicateCount, 1)

        // Partial overlap
        let partialOverlap = AlbumWritePlanner.planAppend(
            selectedIDs: ["x1", "n1", "x3", "n2"],
            to: album,
            existingAlbumAssetIDs: existing
        )
        XCTAssertEqual(partialOverlap.assetIDsToAdd, ["n1", "n2"])
        XCTAssertEqual(partialOverlap.skippedDuplicateCount, 2)

        // 100% duplicates yields empty assetIDsToAdd
        let fullDuplicates = AlbumWritePlanner.planAppend(
            selectedIDs: ["x2", "x1", "x3"],
            to: album,
            existingAlbumAssetIDs: existing
        )
        XCTAssertTrue(fullDuplicates.assetIDsToAdd.isEmpty)
        XCTAssertEqual(fullDuplicates.skippedDuplicateCount, 3)
    }
}
