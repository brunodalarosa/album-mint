import AlbumMintCore
@testable import AlbumMintPhotoKit
import Foundation
import XCTest

final class PerformanceRegressionTests: XCTestCase {
    func testDateBoundsAcrossShortAndLongDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Toronto"))
        for (month, day, hours) in [(3, 8, 23), (11, 1, 25)] {
            let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: month, day: day)))
            let end = start.addingTimeInterval(Double(hours) * 3600)
            let dates: [Date?] = [start - 1, start, end - 1, end, nil]
            let items = dates.enumerated().map { index, date in
                PhotoItem(id: String(index), creationDate: date, coordinate: nil, mediaKind: .photo)
            }
            let criteria = FilterCriteria(isDateEnabled: true, dateFilter: DateFilter(from: end - 1, through: start))
            let result = FilterEngine.evaluate(items: items, criteria: criteria, calendar: calendar)
            XCTAssertEqual(result.matchedItems.map(\.id), ["1", "2"])
        }
    }

    func testPinReuseMatchesFullPassIncludingOrderMissingGPSAndOtherFilterChanges() async throws {
        let items = try await DemoPhotoLibraryService().fetchAllMetadataItems()
        let calendar = Calendar.current
        var criteria = FilterCriteria(isPlaceEnabled: true, isTimeEnabled: true,
            timeFilter: TimeOfDayFilter(fromMinutes: 21 * 60, throughMinutes: 3 * 60))
        let original = FilterEngine.evaluate(items: items, criteria: criteria, calendar: calendar)
        let previous = (criteria, original)
        for step in 0..<7 {
            switch step {
            case 0: criteria.placeFilter.radiusMeters = 250
            case 1: criteria.placeFilter.center = GeoCoordinate(latitude: 35.0116, longitude: 135.7681)
            case 2: criteria.hideScreenshots = true
            case 3: criteria.isTimeEnabled = false
            case 4: criteria.mediaMode = .videos
            case 5: criteria.isDateEnabled = true
            default: criteria.isPlaceEnabled = false
            }
            let full = FilterEngine.evaluate(items: items, criteria: criteria, calendar: calendar)
            let cached = FilterEngine.evaluate(items: items, criteria: criteria, calendar: calendar,
                                               previous: previous, isCancelled: { false })
            XCTAssertEqual(full, cached)
        }
        XCTAssertNil(FilterEngine.evaluate(items: items, criteria: criteria, calendar: calendar, isCancelled: { true }))
    }

    func testMediaCancellationDuringRegistrationAndLateCompletion() async {
        let cancelled = expectation(description: "Cancel the exact PhotoKit request")
        let request = MediaRequest(cancel: { id in
            XCTAssertEqual(id, 42)
            cancelled.fulfill()
        })
        let task = Task {
            await request.run { finish in
                withUnsafeCurrentTask { $0?.cancel() }
                finish(nil)
                return 42
            }
        }
        let result = await task.value
        XCTAssertNil(result)
        await fulfillment(of: [cancelled], timeout: 1)
    }

    func testMediaCompletionBeforeIDAndRepeatedCallbackResumeOnlyOnce() async {
        let request = MediaRequest(cancel: { _ in XCTFail("Completed request was cancelled") })
        let result = await request.run { finish in
            finish(nil)
            finish(nil)
            return 13
        }
        XCTAssertNil(result)
    }
}
