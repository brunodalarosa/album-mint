import Foundation

public struct DateFilter: Equatable, Sendable {
    public var from: Date
    public var through: Date

    public init(from: Date, through: Date) {
        self.from = from
        self.through = through
    }

    public enum QuickPreset: String, CaseIterable, Sendable {
        case thisYear
        case last30Days
        case lastYear
    }

    public static func preset(
        _ preset: QuickPreset,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> DateFilter {
        let year = calendar.component(.year, from: now)
        switch preset {
        case .thisYear:
            let jan1 = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? calendar.startOfDay(for: now)
            return DateFilter(from: jan1, through: now)
        case .last30Days:
            let todayStart = calendar.startOfDay(for: now)
            let start = calendar.date(byAdding: .day, value: -29, to: todayStart) ?? todayStart
            return DateFilter(from: start, through: now)
        case .lastYear:
            let jan1 = calendar.date(from: DateComponents(year: year - 1, month: 1, day: 1)) ?? now
            let dec31 = calendar.date(from: DateComponents(year: year - 1, month: 12, day: 31)) ?? now
            return DateFilter(from: jan1, through: dec31)
        }
    }

    func bounds(in calendar: Calendar) -> Range<Date>? {
        let low = min(from, through)
        let high = max(from, through)
        let start = calendar.startOfDay(for: low)
        guard let exclusiveEnd = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: high)) else {
            return nil
        }
        guard start < exclusiveEnd else { return nil }
        return start..<exclusiveEnd
    }

    public func matches(_ date: Date?, calendar: Calendar = .current) -> Bool {
        guard let date else { return false }
        return bounds(in: calendar)?.contains(date) == true
    }
}

public struct PlaceFilter: Equatable, Sendable {
    public static let minRadiusMeters: Double = 50.0
    public static let maxRadiusMeters: Double = 50_000.0
    public static let defaultRadiusMeters: Double = 250.0
    public static let defaultCenter = GeoCoordinate(latitude: 45.5048, longitude: -73.5535)
    public static let presetRadiiMeters: [Double] = [100, 250, 1000]

    public var center: GeoCoordinate
    public var radiusMeters: Double

    public init(center: GeoCoordinate, radiusMeters: Double) {
        self.center = center
        self.radiusMeters = min(max(radiusMeters, Self.minRadiusMeters), Self.maxRadiusMeters)
    }

    public static func radius(forSliderValue t: Double) -> Double {
        let clampedT = min(max(t, 0.0), 1.0)
        let computed = minRadiusMeters * pow(1000.0, clampedT)
        return min(max(computed, minRadiusMeters), maxRadiusMeters)
    }

    /// Keep the selected radius on a short press, then double it every two seconds.
    public static func radius(holding initial: Double, elapsed: TimeInterval) -> Double {
        let start = min(max(initial, minRadiusMeters), maxRadiusMeters)
        let growth = max(0, elapsed - 0.3)
        return min(maxRadiusMeters, start * exp2(growth / 2))
    }

    public static func sliderValue(forRadius meters: Double) -> Double {
        let clamped = min(max(meters, minRadiusMeters), maxRadiusMeters)
        let ratio = log(clamped / minRadiusMeters) / log(1000.0)
        return min(max(ratio, 0.0), 1.0)
    }

    public func matches(_ coordinate: GeoCoordinate?) -> Bool {
        guard let coordinate else { return false }
        let clamped = min(max(radiusMeters, Self.minRadiusMeters), Self.maxRadiusMeters)
        return GeoCoordinate.haversineMeters(from: center, to: coordinate) <= clamped
    }
}

public struct TimeOfDayFilter: Equatable, Sendable {
    public var fromMinutes: Int
    public var throughMinutes: Int

    public init(fromMinutes: Int, throughMinutes: Int) {
        self.fromMinutes = min(max(fromMinutes, 0), 1439)
        self.throughMinutes = min(max(throughMinutes, 0), 1439)
    }

    private var clampedFrom: Int {
        min(max(fromMinutes, 0), 1439)
    }

    private var clampedThrough: Int {
        min(max(throughMinutes, 0), 1439)
    }

    public var isOvernightWrap: Bool {
        clampedFrom > clampedThrough
    }

    public func matches(_ date: Date?, calendar: Calendar = .current) -> Bool {
        guard let date else { return false }
        let components = calendar.dateComponents([.hour, .minute], from: date)
        guard let hour = components.hour, let minute = components.minute else { return false }
        let totalMinutes = hour * 60 + minute
        let from = clampedFrom
        let through = clampedThrough

        if isOvernightWrap {
            return totalMinutes >= from || totalMinutes <= through
        } else {
            return totalMinutes >= from && totalMinutes <= through
        }
    }
}

public enum MediaFilterMode: String, CaseIterable, Sendable {
    case all = "All"
    case photos = "Photos"
    case videos = "Videos"
}

public struct FilterCriteria: Equatable, Sendable {
    public var isDateEnabled: Bool
    public var dateFilter: DateFilter
    public var isPlaceEnabled: Bool
    public var placeFilter: PlaceFilter
    public var isTimeEnabled: Bool
    public var timeFilter: TimeOfDayFilter
    public var hideScreenshots: Bool
    public var mediaMode: MediaFilterMode

    public init(
        isDateEnabled: Bool = false,
        dateFilter: DateFilter = .preset(.last30Days),
        isPlaceEnabled: Bool = false,
        placeFilter: PlaceFilter = PlaceFilter(
            center: PlaceFilter.defaultCenter,
            radiusMeters: PlaceFilter.defaultRadiusMeters
        ),
        isTimeEnabled: Bool = false,
        timeFilter: TimeOfDayFilter = TimeOfDayFilter(fromMinutes: 9 * 60, throughMinutes: 18 * 60),
        hideScreenshots: Bool = false,
        mediaMode: MediaFilterMode = .all
    ) {
        self.isDateEnabled = isDateEnabled
        self.dateFilter = dateFilter
        self.isPlaceEnabled = isPlaceEnabled
        self.placeFilter = placeFilter
        self.isTimeEnabled = isTimeEnabled
        self.timeFilter = timeFilter
        self.hideScreenshots = hideScreenshots
        self.mediaMode = mediaMode
    }

    public var hasActivePrimaryFilter: Bool {
        isDateEnabled || isPlaceEnabled || isTimeEnabled
    }
}
