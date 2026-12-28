import Foundation

public struct FilterEvaluationResult: Equatable, Sendable {
    public let prePlaceGeotaggedItems: [PhotoItem]
    public let matchedItems: [PhotoItem]
    public let missingGPSCount: Int

    public static let empty = FilterEvaluationResult(
        prePlaceGeotaggedItems: [],
        matchedItems: [],
        missingGPSCount: 0
    )

    public init(
        prePlaceGeotaggedItems: [PhotoItem],
        matchedItems: [PhotoItem],
        missingGPSCount: Int
    ) {
        self.prePlaceGeotaggedItems = prePlaceGeotaggedItems
        self.matchedItems = matchedItems
        self.missingGPSCount = missingGPSCount
    }
}

public enum FilterEngine {
    public static func evaluate(
        items: [PhotoItem],
        criteria: FilterCriteria,
        calendar: Calendar = .current
    ) -> FilterEvaluationResult {
        // The synchronous API always returns a complete result, including in a cancelled caller.
        evaluate(items: items, criteria: criteria, calendar: calendar, isCancelled: { false }) ?? .empty
    }

    /// Only reuse a previous result for a pin/radius edit on the same library and calendar.
    public static func evaluate(
        items: [PhotoItem],
        criteria: FilterCriteria,
        calendar: Calendar,
        previous: (criteria: FilterCriteria, result: FilterEvaluationResult)? = nil,
        isCancelled: () -> Bool
    ) -> FilterEvaluationResult? {
        guard criteria.hasActivePrimaryFilter else { return .empty }

        if let previous, criteria.isPlaceEnabled {
            var comparable = previous.criteria
            comparable.placeFilter = criteria.placeFilter
            if comparable == criteria {
                var matched: [PhotoItem] = []
                for (index, item) in previous.result.prePlaceGeotaggedItems.enumerated() {
                    if index.isMultiple(of: 512), isCancelled() { return nil }
                    if criteria.placeFilter.matches(item.coordinate) { matched.append(item) }
                }
                return FilterEvaluationResult(
                    prePlaceGeotaggedItems: previous.result.prePlaceGeotaggedItems,
                    matchedItems: matched,
                    missingGPSCount: previous.result.missingGPSCount
                )
            }
        }

        // Inclusive calendar days, even across DST. Resolve both boundaries once per edit.
        let bounds = criteria.isDateEnabled ? criteria.dateFilter.bounds(in: calendar) : nil
        var matched: [PhotoItem] = []
        var geotagged: [PhotoItem] = []
        var missingGPS = 0
        for (index, item) in items.enumerated() {
            if index.isMultiple(of: 512), isCancelled() { return nil }
            switch criteria.mediaMode {
            case .all: break
            case .photos: if item.mediaKind != .photo { continue }
            case .videos: if item.mediaKind != .video { continue }
            }
            if criteria.hideScreenshots && item.isScreenshot { continue }
            if criteria.isDateEnabled {
                guard let date = item.creationDate, bounds?.contains(date) == true else { continue }
            }
            if criteria.isTimeEnabled && !criteria.timeFilter.matches(item.creationDate, calendar: calendar) {
                continue
            }
            if let coordinate = item.coordinate {
                geotagged.append(item)
                if criteria.isPlaceEnabled && !criteria.placeFilter.matches(coordinate) { continue }
            } else if criteria.isPlaceEnabled {
                missingGPS += 1
                continue
            }
            matched.append(item)
        }
        return FilterEvaluationResult(prePlaceGeotaggedItems: geotagged,
                                      matchedItems: matched, missingGPSCount: missingGPS)
    }
}
