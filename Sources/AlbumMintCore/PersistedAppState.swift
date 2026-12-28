import Foundation

/// Privacy-safe cross-session UI and filter state.
/// Stores only filter configuration, toolbar preferences, and the last dismissed
/// Welcome version — never Apple Photos asset IDs, album IDs, or media paths.
public struct PersistedAppState: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var isDateEnabled: Bool
    public var dateFrom: Date
    public var dateThrough: Date
    public var isPlaceEnabled: Bool
    public var placeCenter: GeoCoordinate
    public var placeRadiusMeters: Double
    public var selectedPlaceLabel: String
    public var isTimeEnabled: Bool
    public var timeFromMinutes: Int
    public var timeThroughMinutes: Int
    public var hideScreenshots: Bool
    public var mediaModeRawValue: String
    public var columnCount: Int

    public init(
        schemaVersion: Int = PersistedAppState.currentSchemaVersion,
        isDateEnabled: Bool,
        dateFrom: Date,
        dateThrough: Date,
        isPlaceEnabled: Bool,
        placeCenter: GeoCoordinate,
        placeRadiusMeters: Double,
        selectedPlaceLabel: String,
        isTimeEnabled: Bool,
        timeFromMinutes: Int,
        timeThroughMinutes: Int,
        hideScreenshots: Bool,
        mediaModeRawValue: String,
        columnCount: Int
    ) {
        self.schemaVersion = schemaVersion
        self.isDateEnabled = isDateEnabled
        self.dateFrom = dateFrom
        self.dateThrough = dateThrough
        self.isPlaceEnabled = isPlaceEnabled
        self.placeCenter = placeCenter
        self.placeRadiusMeters = placeRadiusMeters
        self.selectedPlaceLabel = selectedPlaceLabel
        self.isTimeEnabled = isTimeEnabled
        self.timeFromMinutes = timeFromMinutes
        self.timeThroughMinutes = timeThroughMinutes
        self.hideScreenshots = hideScreenshots
        self.mediaModeRawValue = mediaModeRawValue
        self.columnCount = columnCount
    }

    public init(
        criteria: FilterCriteria,
        selectedPlaceLabel: String,
        columnCount: Int
    ) {
        self.init(
            isDateEnabled: criteria.isDateEnabled,
            dateFrom: criteria.dateFilter.from,
            dateThrough: criteria.dateFilter.through,
            isPlaceEnabled: criteria.isPlaceEnabled,
            placeCenter: criteria.placeFilter.center,
            placeRadiusMeters: criteria.placeFilter.radiusMeters,
            selectedPlaceLabel: selectedPlaceLabel,
            isTimeEnabled: criteria.isTimeEnabled,
            timeFromMinutes: criteria.timeFilter.fromMinutes,
            timeThroughMinutes: criteria.timeFilter.throughMinutes,
            hideScreenshots: criteria.hideScreenshots,
            mediaModeRawValue: criteria.mediaMode.rawValue,
            columnCount: min(max(columnCount, 2), 6)
        )
    }

    public func restoredCriteria(fallbackCenter: GeoCoordinate = PlaceFilter.defaultCenter) -> FilterCriteria {
        let lowDate = min(dateFrom, dateThrough)
        let highDate = max(dateFrom, dateThrough)

        let validCenter: GeoCoordinate
        if placeCenter.latitude.isFinite,
           placeCenter.longitude.isFinite,
           abs(placeCenter.latitude) <= 90,
           abs(placeCenter.longitude) <= 180 {
            validCenter = placeCenter
        } else {
            validCenter = fallbackCenter
        }

        let validRadius = placeRadiusMeters.isFinite
            ? placeRadiusMeters
            : PlaceFilter.defaultRadiusMeters

        return FilterCriteria(
            isDateEnabled: isDateEnabled,
            dateFilter: DateFilter(from: lowDate, through: highDate),
            isPlaceEnabled: isPlaceEnabled,
            placeFilter: PlaceFilter(center: validCenter, radiusMeters: validRadius),
            isTimeEnabled: isTimeEnabled,
            timeFilter: TimeOfDayFilter(fromMinutes: timeFromMinutes, throughMinutes: timeThroughMinutes),
            hideScreenshots: hideScreenshots,
            mediaMode: MediaFilterMode(rawValue: mediaModeRawValue) ?? .all
        )
    }

    public var clampedColumnCount: Int {
        min(max(columnCount, 2), 6)
    }
}

public protocol AppStateStore: Sendable {
    func loadState() -> PersistedAppState?
    func saveState(_ state: PersistedAppState)
    func dismissedWelcomeVersion() -> String?
    func setDismissedWelcomeVersion(_ version: String?)
}

public final class InMemoryAppStateStore: AppStateStore, @unchecked Sendable {
    private let lock = NSLock()
    private var state: PersistedAppState?
    private var welcomeVersion: String?

    public init(state: PersistedAppState? = nil, dismissedWelcomeVersion: String? = nil) {
        self.state = state
        self.welcomeVersion = dismissedWelcomeVersion
    }

    public func loadState() -> PersistedAppState? {
        lock.withLock { state }
    }

    public func saveState(_ state: PersistedAppState) {
        lock.withLock { self.state = state }
    }

    public func dismissedWelcomeVersion() -> String? {
        lock.withLock { welcomeVersion }
    }

    public func setDismissedWelcomeVersion(_ version: String?) {
        lock.withLock { welcomeVersion = version }
    }
}

public final class UserDefaultsAppStateStore: AppStateStore, @unchecked Sendable {
    public static let stateKey = "AlbumMint.persistedState.v1"
    public static let dismissedWelcomeVersionKey = "AlbumMint.dismissedWelcomeVersion"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func loadState() -> PersistedAppState? {
        guard let data = defaults.data(forKey: Self.stateKey) else { return nil }
        return try? JSONDecoder().decode(PersistedAppState.self, from: data)
    }

    public func saveState(_ state: PersistedAppState) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        defaults.set(data, forKey: Self.stateKey)
    }

    public func dismissedWelcomeVersion() -> String? {
        defaults.string(forKey: Self.dismissedWelcomeVersionKey)
    }

    public func setDismissedWelcomeVersion(_ version: String?) {
        if let version, !version.isEmpty {
            defaults.set(version, forKey: Self.dismissedWelcomeVersionKey)
        } else {
            defaults.removeObject(forKey: Self.dismissedWelcomeVersionKey)
        }
    }
}
