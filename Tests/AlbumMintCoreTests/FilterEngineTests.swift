import AlbumMintCore
import XCTest

final class FilterEngineTests: XCTestCase {
    private var fixedCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }

    private func makeDate(
        year: Int,
        month: Int,
        day: Int,
        hour: Int = 12,
        minute: Int = 0,
        second: Int = 0,
        nanosecond: Int = 0
    ) -> Date {
        var components = DateComponents()
        components.calendar = fixedCalendar
        components.timeZone = fixedCalendar.timeZone
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        components.nanosecond = nanosecond
        return fixedCalendar.date(from: components)!
    }

    private func makeItem(
        id: String,
        date: Date? = nil,
        coordinate: GeoCoordinate? = GeoCoordinate(latitude: 45.5048, longitude: -73.5535),
        mediaKind: MediaKind = .photo,
        isScreenshot: Bool = false
    ) -> PhotoItem {
        PhotoItem(
            id: id,
            creationDate: date,
            coordinate: coordinate,
            mediaKind: mediaKind,
            isScreenshot: isScreenshot,
            pixelWidth: 1600,
            pixelHeight: 1200,
            durationSeconds: mediaKind == .video ? 10 : 0
        )
    }

    // MARK: - Zero-Active-Filter Guard

    func testZeroActiveFilterGuardReturnsEmptyEvenWhenItemsExist() {
        let items = [
            makeItem(id: "p1", date: makeDate(year: 2026, month: 6, day: 15, hour: 12, minute: 0)),
            makeItem(id: "p2", date: makeDate(year: 2026, month: 6, day: 16, hour: 22, minute: 0), mediaKind: .video),
            makeItem(id: "p3", date: nil, coordinate: nil, isScreenshot: true)
        ]

        let criteria = FilterCriteria(
            isDateEnabled: false,
            isPlaceEnabled: false,
            isTimeEnabled: false,
            hideScreenshots: true,
            mediaMode: .photos
        )

        XCTAssertFalse(criteria.hasActivePrimaryFilter)
        let result = FilterEngine.evaluate(items: items, criteria: criteria, calendar: fixedCalendar)
        XCTAssertTrue(result.matchedItems.isEmpty)
        XCTAssertTrue(result.prePlaceGeotaggedItems.isEmpty)
        XCTAssertEqual(result.missingGPSCount, 0)
    }

    // MARK: - DateFilter

    func testDateFilterInclusiveCalendarDayBoundariesAndNilExclusion() {
        let from = makeDate(year: 2026, month: 5, day: 10, hour: 15, minute: 30)
        let through = makeDate(year: 2026, month: 5, day: 12, hour: 8, minute: 15)
        let filter = DateFilter(from: from, through: through)

        let oneSecondBeforeStart = makeDate(year: 2026, month: 5, day: 9, hour: 23, minute: 59, second: 59)
        let exactStart = makeDate(year: 2026, month: 5, day: 10, hour: 0, minute: 0, second: 0)
        let exactEnd = makeDate(year: 2026, month: 5, day: 12, hour: 23, minute: 59, second: 59, nanosecond: 999_000_000)
        let oneMillisecondAfterEnd = makeDate(year: 2026, month: 5, day: 13, hour: 0, minute: 0, second: 0)

        XCTAssertFalse(filter.matches(oneSecondBeforeStart, calendar: fixedCalendar))
        XCTAssertTrue(filter.matches(exactStart, calendar: fixedCalendar))
        XCTAssertTrue(filter.matches(exactEnd, calendar: fixedCalendar))
        XCTAssertFalse(filter.matches(oneMillisecondAfterEnd, calendar: fixedCalendar))
        XCTAssertFalse(filter.matches(nil, calendar: fixedCalendar))
    }

    func testDateFilterNormalizesReversedFromAndThrough() {
        let earlier = makeDate(year: 2026, month: 3, day: 1)
        let later = makeDate(year: 2026, month: 3, day: 5)
        let reversed = DateFilter(from: later, through: earlier)

        XCTAssertTrue(reversed.matches(makeDate(year: 2026, month: 3, day: 1, hour: 0, minute: 0), calendar: fixedCalendar))
        XCTAssertTrue(reversed.matches(makeDate(year: 2026, month: 3, day: 3, hour: 12, minute: 0), calendar: fixedCalendar))
        XCTAssertTrue(reversed.matches(makeDate(year: 2026, month: 3, day: 5, hour: 23, minute: 59), calendar: fixedCalendar))
        XCTAssertFalse(reversed.matches(makeDate(year: 2026, month: 2, day: 28, hour: 23, minute: 59), calendar: fixedCalendar))
        XCTAssertFalse(reversed.matches(makeDate(year: 2026, month: 3, day: 6, hour: 0, minute: 0), calendar: fixedCalendar))
    }

    func testDateFilterQuickPresets() {
        let now = makeDate(year: 2026, month: 7, day: 20, hour: 14, minute: 45)

        let thisYear = DateFilter.preset(.thisYear, now: now, calendar: fixedCalendar)
        XCTAssertTrue(thisYear.matches(makeDate(year: 2026, month: 1, day: 1, hour: 0, minute: 0), calendar: fixedCalendar))
        XCTAssertTrue(thisYear.matches(now, calendar: fixedCalendar))
        XCTAssertFalse(thisYear.matches(makeDate(year: 2025, month: 12, day: 31, hour: 23, minute: 59), calendar: fixedCalendar))

        let last30Days = DateFilter.preset(.last30Days, now: now, calendar: fixedCalendar)
        // July 20 - 29 days = June 21 (30 inclusive days: June 21..July 20)
        XCTAssertTrue(last30Days.matches(makeDate(year: 2026, month: 6, day: 21, hour: 0, minute: 0), calendar: fixedCalendar))
        XCTAssertTrue(last30Days.matches(now, calendar: fixedCalendar))
        XCTAssertFalse(last30Days.matches(makeDate(year: 2026, month: 6, day: 20, hour: 23, minute: 59), calendar: fixedCalendar))

        let lastYear = DateFilter.preset(.lastYear, now: now, calendar: fixedCalendar)
        XCTAssertTrue(lastYear.matches(makeDate(year: 2025, month: 1, day: 1, hour: 0, minute: 0), calendar: fixedCalendar))
        XCTAssertTrue(lastYear.matches(makeDate(year: 2025, month: 12, day: 31, hour: 23, minute: 59), calendar: fixedCalendar))
        XCTAssertFalse(lastYear.matches(makeDate(year: 2024, month: 12, day: 31, hour: 23, minute: 59), calendar: fixedCalendar))
        XCTAssertFalse(lastYear.matches(makeDate(year: 2026, month: 1, day: 1, hour: 0, minute: 0), calendar: fixedCalendar))
    }

    // MARK: - PlaceFilter & Haversine

    func testPlaceFilterHaversineBoundaryAndMissingGPS() {
        let center = GeoCoordinate(latitude: 45.5048, longitude: -73.5535)
        // 1 degree of latitude is ~111,194.9 m on a 6,371,000 m sphere.
        // Move north by an exact delta that yields ~500 m and ~501 m.
        let earthRadius = 6_371_000.0
        let insideCoord = GeoCoordinate(
            latitude: center.latitude + (499.0 / earthRadius) * (180.0 / .pi),
            longitude: center.longitude
        )
        let exactCoord = GeoCoordinate(
            latitude: center.latitude + (500.0 / earthRadius) * (180.0 / .pi),
            longitude: center.longitude
        )
        let outsideCoord = GeoCoordinate(
            latitude: center.latitude + (501.0 / earthRadius) * (180.0 / .pi),
            longitude: center.longitude
        )

        XCTAssertEqual(GeoCoordinate.haversineMeters(from: center, to: center), 0, accuracy: 0.0001)
        XCTAssertEqual(GeoCoordinate.haversineMeters(from: center, to: exactCoord), 500.0, accuracy: 0.01)

        // Antipodal clamping must not produce NaN.
        let antipode = GeoCoordinate(latitude: -center.latitude, longitude: center.longitude + 180.0)
        XCTAssertFalse(GeoCoordinate.haversineMeters(from: center, to: antipode).isNaN)

        let placeFilter = PlaceFilter(center: center, radiusMeters: 500.0)
        XCTAssertTrue(placeFilter.matches(insideCoord))
        XCTAssertTrue(placeFilter.matches(exactCoord))
        XCTAssertFalse(placeFilter.matches(outsideCoord))
        XCTAssertFalse(placeFilter.matches(nil))

        let date = makeDate(year: 2026, month: 6, day: 1, hour: 12, minute: 0)
        let outOfDate = makeDate(year: 2025, month: 1, day: 1, hour: 12, minute: 0)
        let items = [
            makeItem(id: "inside", date: date, coordinate: insideCoord),
            makeItem(id: "exact", date: date, coordinate: exactCoord),
            makeItem(id: "outside", date: date, coordinate: outsideCoord),
            makeItem(id: "missing1", date: date, coordinate: nil),
            makeItem(id: "missing2", date: date, coordinate: nil),
            makeItem(id: "missing_wrong_date", date: outOfDate, coordinate: nil),
            makeItem(id: "outside_wrong_date", date: outOfDate, coordinate: outsideCoord)
        ]

        let dateRange = DateFilter(
            from: makeDate(year: 2026, month: 5, day: 30),
            through: makeDate(year: 2026, month: 6, day: 2)
        )

        // With Place enabled: missingGPSCount counts only Date+Time+Media items lacking GPS,
        // while prePlaceGeotaggedItems includes all Date+Time+Media items with GPS regardless of radius.
        let placeEnabledCriteria = FilterCriteria(
            isDateEnabled: true,
            dateFilter: dateRange,
            isPlaceEnabled: true,
            placeFilter: placeFilter
        )
        let placeResult = FilterEngine.evaluate(items: items, criteria: placeEnabledCriteria, calendar: fixedCalendar)
        XCTAssertEqual(placeResult.matchedItems.map(\.id), ["inside", "exact"])
        XCTAssertEqual(placeResult.missingGPSCount, 2)
        XCTAssertEqual(placeResult.prePlaceGeotaggedItems.map(\.id), ["inside", "exact", "outside"])

        // With Place disabled: missingGPSCount is 0 and missing-GPS items are included in matchedItems.
        let placeDisabledCriteria = FilterCriteria(
            isDateEnabled: true,
            dateFilter: dateRange,
            isPlaceEnabled: false,
            placeFilter: placeFilter
        )
        let noPlaceResult = FilterEngine.evaluate(items: items, criteria: placeDisabledCriteria, calendar: fixedCalendar)
        XCTAssertEqual(noPlaceResult.missingGPSCount, 0)
        XCTAssertEqual(
            noPlaceResult.matchedItems.map(\.id),
            ["inside", "exact", "outside", "missing1", "missing2"]
        )
        XCTAssertEqual(noPlaceResult.prePlaceGeotaggedItems.map(\.id), ["inside", "exact", "outside"])
    }

    func testPlaceFilterLogarithmicSliderRoundtripAndClamping() {
        XCTAssertEqual(PlaceFilter.radius(forSliderValue: -0.5), PlaceFilter.minRadiusMeters, accuracy: 0.001)
        XCTAssertEqual(PlaceFilter.radius(forSliderValue: 0.0), 50.0, accuracy: 0.001)
        XCTAssertEqual(PlaceFilter.radius(forSliderValue: 1.0), 50_000.0, accuracy: 0.001)
        XCTAssertEqual(PlaceFilter.radius(forSliderValue: 1.5), PlaceFilter.maxRadiusMeters, accuracy: 0.001)

        XCTAssertEqual(PlaceFilter.sliderValue(forRadius: 10.0), 0.0, accuracy: 0.0001)
        XCTAssertEqual(PlaceFilter.sliderValue(forRadius: 100_000.0), 1.0, accuracy: 0.0001)

        for meters in [50.0, 100.0, 250.0, 1_000.0, 5_000.0, 25_000.0, 50_000.0] {
            let t = PlaceFilter.sliderValue(forRadius: meters)
            let roundtrip = PlaceFilter.radius(forSliderValue: t)
            XCTAssertEqual(roundtrip, meters, accuracy: 0.01)
        }
    }

    func testPlaceFilterLongPressRadiusGrowthAndClamping() {
        // Keeps the starting radius during the initial 0.3s grace window.
        XCTAssertEqual(PlaceFilter.radius(holding: 250, elapsed: 0.0), 250.0, accuracy: 0.001)
        XCTAssertEqual(PlaceFilter.radius(holding: 250, elapsed: 0.3), 250.0, accuracy: 0.001)

        // Doubles every two seconds after 0.3s.
        XCTAssertEqual(PlaceFilter.radius(holding: 250, elapsed: 2.3), 500.0, accuracy: 0.01)
        XCTAssertEqual(PlaceFilter.radius(holding: 250, elapsed: 4.3), 1000.0, accuracy: 0.01)

        // Clamps below minimum and above maximum.
        XCTAssertEqual(PlaceFilter.radius(holding: 10, elapsed: 0.0), PlaceFilter.minRadiusMeters, accuracy: 0.001)
        XCTAssertEqual(PlaceFilter.radius(holding: 10, elapsed: 2.3), PlaceFilter.minRadiusMeters * 2.0, accuracy: 0.01)
        XCTAssertEqual(PlaceFilter.radius(holding: 25_000, elapsed: 10.0), PlaceFilter.maxRadiusMeters, accuracy: 0.001)
        XCTAssertEqual(PlaceFilter.radius(holding: 80_000, elapsed: 0.0), PlaceFilter.maxRadiusMeters, accuracy: 0.001)
    }

    // MARK: - TimeOfDayFilter

    func testTimeOfDayFilterDaytimeInclusiveBoundariesAndNilDate() {
        let filter = TimeOfDayFilter(fromMinutes: 9 * 60, throughMinutes: 18 * 60)
        XCTAssertFalse(filter.isOvernightWrap)

        XCTAssertFalse(filter.matches(makeDate(year: 2026, month: 6, day: 1, hour: 8, minute: 59), calendar: fixedCalendar))
        XCTAssertTrue(filter.matches(makeDate(year: 2026, month: 6, day: 1, hour: 9, minute: 0), calendar: fixedCalendar))
        XCTAssertTrue(filter.matches(makeDate(year: 2026, month: 6, day: 1, hour: 13, minute: 30), calendar: fixedCalendar))
        XCTAssertTrue(filter.matches(makeDate(year: 2026, month: 6, day: 1, hour: 18, minute: 0), calendar: fixedCalendar))
        XCTAssertFalse(filter.matches(makeDate(year: 2026, month: 6, day: 1, hour: 18, minute: 1), calendar: fixedCalendar))
        XCTAssertFalse(filter.matches(nil, calendar: fixedCalendar))
    }

    func testTimeOfDayFilterOvernightWrap() {
        // 21:00 -> 03:00
        let filter = TimeOfDayFilter(fromMinutes: 21 * 60, throughMinutes: 3 * 60)
        XCTAssertTrue(filter.isOvernightWrap)

        XCTAssertFalse(filter.matches(makeDate(year: 2026, month: 6, day: 1, hour: 20, minute: 59), calendar: fixedCalendar))
        XCTAssertTrue(filter.matches(makeDate(year: 2026, month: 6, day: 1, hour: 21, minute: 0), calendar: fixedCalendar))
        XCTAssertTrue(filter.matches(makeDate(year: 2026, month: 6, day: 1, hour: 23, minute: 59), calendar: fixedCalendar))
        XCTAssertTrue(filter.matches(makeDate(year: 2026, month: 6, day: 2, hour: 0, minute: 0), calendar: fixedCalendar))
        XCTAssertTrue(filter.matches(makeDate(year: 2026, month: 6, day: 2, hour: 3, minute: 0), calendar: fixedCalendar))
        XCTAssertFalse(filter.matches(makeDate(year: 2026, month: 6, day: 2, hour: 3, minute: 1), calendar: fixedCalendar))
        XCTAssertFalse(filter.matches(nil, calendar: fixedCalendar))
    }

    // MARK: - Media & Screenshot Chips

    func testMediaModeAndHideScreenshotsFiltering() {
        let date = makeDate(year: 2026, month: 6, day: 10, hour: 11, minute: 0)
        let items = [
            makeItem(id: "photo", date: date, mediaKind: .photo, isScreenshot: false),
            makeItem(id: "screenshot", date: date, mediaKind: .photo, isScreenshot: true),
            makeItem(id: "video", date: date, mediaKind: .video, isScreenshot: false)
        ]

        let allWithScreenshots = FilterCriteria(
            isTimeEnabled: true,
            timeFilter: TimeOfDayFilter(fromMinutes: 10 * 60, throughMinutes: 12 * 60),
            hideScreenshots: false,
            mediaMode: .all
        )
        XCTAssertEqual(
            FilterEngine.evaluate(items: items, criteria: allWithScreenshots, calendar: fixedCalendar).matchedItems.map(\.id),
            ["photo", "screenshot", "video"]
        )

        var hideScreenshots = allWithScreenshots
        hideScreenshots.hideScreenshots = true
        XCTAssertEqual(
            FilterEngine.evaluate(items: items, criteria: hideScreenshots, calendar: fixedCalendar).matchedItems.map(\.id),
            ["photo", "video"]
        )

        var photosOnly = hideScreenshots
        photosOnly.mediaMode = .photos
        XCTAssertEqual(
            FilterEngine.evaluate(items: items, criteria: photosOnly, calendar: fixedCalendar).matchedItems.map(\.id),
            ["photo"]
        )

        var photosIncludingScreenshots = allWithScreenshots
        photosIncludingScreenshots.mediaMode = .photos
        XCTAssertEqual(
            FilterEngine.evaluate(items: items, criteria: photosIncludingScreenshots, calendar: fixedCalendar).matchedItems.map(\.id),
            ["photo", "screenshot"]
        )

        var videosOnly = hideScreenshots
        videosOnly.mediaMode = .videos
        XCTAssertEqual(
            FilterEngine.evaluate(items: items, criteria: videosOnly, calendar: fixedCalendar).matchedItems.map(\.id),
            ["video"]
        )
    }

    // MARK: - MapClusterer

    func testMapClustererClusteringAndRadiusInsideStatus() {
        let insideA = GeoCoordinate(latitude: 45.50480, longitude: -73.55350)
        let insideB = GeoCoordinate(latitude: 45.50485, longitude: -73.55355)
        let outside = GeoCoordinate(latitude: 45.65000, longitude: -73.80000)

        let items = [
            makeItem(id: "a", coordinate: insideA),
            makeItem(id: "b", coordinate: insideB),
            makeItem(id: "c", coordinate: outside),
            makeItem(id: "nogps", coordinate: nil)
        ]

        let placeFilter = PlaceFilter(center: insideA, radiusMeters: 500)
        let clusters = MapClusterer.cluster(items: items, placeFilter: placeFilter, spanDegrees: 0.22)

        XCTAssertEqual(clusters.count, 2)
        let insideCluster = clusters.first { $0.isInsideRadius }
        let outsideCluster = clusters.first { !$0.isInsideRadius }

        XCTAssertEqual(insideCluster?.count, 2)
        XCTAssertEqual(insideCluster?.coordinate.latitude ?? 0, (insideA.latitude + insideB.latitude) / 2.0, accuracy: 1e-6)
        XCTAssertEqual(insideCluster?.coordinate.longitude ?? 0, (insideA.longitude + insideB.longitude) / 2.0, accuracy: 1e-6)

        XCTAssertEqual(outsideCluster?.count, 1)
        XCTAssertEqual(outsideCluster?.coordinate.latitude ?? 0, outside.latitude, accuracy: 1e-6)

        // When placeFilter is nil, all clusters mark isInsideRadius = true.
        let unfilteredClusters = MapClusterer.cluster(items: items, placeFilter: nil, spanDegrees: 0.22)
        XCTAssertTrue(unfilteredClusters.allSatisfy(\.isInsideRadius))
    }
}
