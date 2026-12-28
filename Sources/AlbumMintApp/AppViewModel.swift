import AlbumMintCore
import AlbumMintPhotoKit
import AppKit
import Foundation
import Observation

public enum GridMoveDirection: Sendable {
    case left
    case right
    case up
    case down
}

public struct MasonryLayout: Sendable {
    struct Position: Sendable {
        let col: Int
        let row: Int
        let index: Int
    }

    let columns: [[PhotoItem]]
    let positions: [String: Position]

    init(items: [PhotoItem], columnCount: Int) {
        let count = min(max(columnCount, 2), 6)
        var columns: [[PhotoItem]] = Array(repeating: [], count: count)
        var heights: [CGFloat] = Array(repeating: 0, count: count)
        var positions: [String: Position] = [:]
        positions.reserveCapacity(items.count)
        for (index, item) in items.enumerated() {
            var shortest = 0
            for col in 1..<count where heights[col] < heights[shortest] { shortest = col }
            positions[item.id] = Position(col: shortest, row: columns[shortest].count, index: index)
            columns[shortest].append(item)
            heights[shortest] += (1.0 / max(item.aspectRatio, 0.25)) + 0.06
        }
        self.columns = columns
        self.positions = positions
    }

    public static func distribute(items: [PhotoItem], columnCount: Int) -> [[PhotoItem]] {
        Self(items: items, columnCount: columnCount).columns
    }

    public static func nextFocusedID(
        currentID: String?, direction: GridMoveDirection, items: [PhotoItem], columnCount: Int
    ) -> String? {
        Self(items: items, columnCount: columnCount).nextFocusedID(currentID: currentID, direction: direction)
    }

    func nextFocusedID(currentID: String?, direction: GridMoveDirection) -> String? {
        guard let currentID, let pos = positions[currentID] else { return columns.first?.first?.id }

        switch direction {
        case .up:
            let targetRow = max(pos.row - 1, 0)
            return columns[pos.col][targetRow].id
        case .down:
            let targetRow = min(pos.row + 1, columns[pos.col].count - 1)
            return columns[pos.col][targetRow].id
        case .left:
            guard pos.col > 0 else { return currentID }
            for offset in 1...pos.col {
                let targetCol = pos.col - offset
                let targetItems = columns[targetCol]
                if !targetItems.isEmpty {
                    let clampedRow = min(pos.row, targetItems.count - 1)
                    return targetItems[clampedRow].id
                }
            }
            return currentID
        case .right:
            guard pos.col < columns.count - 1 else { return currentID }
            for targetCol in (pos.col + 1)..<columns.count {
                let targetItems = columns[targetCol]
                if !targetItems.isEmpty {
                    let clampedRow = min(pos.row, targetItems.count - 1)
                    return targetItems[clampedRow].id
                }
            }
            return currentID
        }
    }
}

private struct EvaluationSnapshot: Sendable {
    let result: FilterEvaluationResult
    let layout: MasonryLayout
    let clusters: [MapCluster]
    let spanDegrees: Double

    init?(
        items: [PhotoItem], criteria: FilterCriteria, calendar: Calendar,
        previous: (FilterCriteria, FilterEvaluationResult)?, columnCount: Int, spanDegrees: Double
    ) {
        guard let result = FilterEngine.evaluate(
            items: items, criteria: criteria, calendar: calendar, previous: previous,
            isCancelled: { Task.isCancelled }
        ), !Task.isCancelled else { return nil }
        self.result = result
        self.spanDegrees = spanDegrees
        layout = MasonryLayout(items: result.matchedItems, columnCount: columnCount)
        guard !Task.isCancelled else { return nil }
        clusters = MapClusterer.cluster(
            items: result.prePlaceGeotaggedItems,
            placeFilter: criteria.isPlaceEnabled ? criteria.placeFilter : nil,
            spanDegrees: spanDegrees
        )
    }
}

public enum ActiveSheet: Identifiable, Equatable, Sendable {
    case welcome
    case help
    case confirmNewAlbum
    case addToExisting

    public var id: String {
        switch self {
        case .welcome: return "welcome"
        case .help: return "help"
        case .confirmNewAlbum: return "confirmNewAlbum"
        case .addToExisting: return "addToExisting"
        }
    }
}

public struct StatusToast: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let detail: String?
    public let isError: Bool

    public init(id: UUID = UUID(), title: String, detail: String? = nil, isError: Bool = false) {
        self.id = id
        self.title = title
        self.detail = detail
        self.isError = isError
    }
}

private final class ObservationTokenHolder: @unchecked Sendable {
    private let lock = NSLock()
    private var token: LibraryObservationToken?

    var hasToken: Bool {
        lock.lock()
        defer { lock.unlock() }
        return token != nil
    }

    func store(_ newToken: LibraryObservationToken?) {
        let oldToken: LibraryObservationToken?
        lock.lock()
        oldToken = token
        token = newToken
        lock.unlock()
        oldToken?.invalidate()
    }

    func invalidate() {
        store(nil)
    }

    deinit {
        invalidate()
    }
}

@Observable
@MainActor
public final class AppViewModel {
    public let service: any PhotoLibraryService

    public var criteria: FilterCriteria {
        didSet {
            guard criteria != oldValue else { return }
            handleCriteriaChanged(from: oldValue)
        }
    }

    public private(set) var authorizationStatus: PhotoLibraryAuthorizationStatus
    public private(set) var allItems: [PhotoItem] = []
    public private(set) var hasLoadedLibrary: Bool = false
    public private(set) var isLoadingLibrary: Bool = false
    public private(set) var libraryLoadError: String?
    public private(set) var isEvaluating = false
    public private(set) var evaluationResult: FilterEvaluationResult = .empty
    private(set) var layout = MasonryLayout(items: [], columnCount: 4)
    public private(set) var mapClusters: [MapCluster] = []
    private var selectionIsCurrent: Bool {
        !isAdjustingPlace && !isEvaluating && !isLoadingLibrary && !isWritingAlbum
    }

    public var canWriteSelection: Bool {
        selectionIsCurrent && finalCount > 0
    }

    private(set) var selectionRevision = 0
    public var excludedIDs: Set<String> = [] {
        didSet { selectionRevision &+= 1 }
    }
    public var focusedItemID: String?
    public var isMapExpanded: Bool = false
    public var columnCount: Int = 4 {
        didSet {
            let clamped = min(max(columnCount, 2), 6)
            if columnCount != clamped {
                columnCount = clamped
            }
            if oldValue != columnCount {
                layout = MasonryLayout(items: matchedItems, columnCount: columnCount)
                persistStateIfConfigured()
            }
        }
    }
    public var spanDegrees: Double = 0.08 {
        didSet {
            if spanDegrees != oldValue { updateClusters() }
        }
    }
    public private(set) var mapCameraZoomTrigger: Int = 0
    public var selectedPlaceLabel: String = L10n.text("Old Port, Montreal") {
        didSet {
            if selectedPlaceLabel != oldValue {
                persistStateIfConfigured()
            }
        }
    }

    public var isQuickPreviewPresented: Bool = false
    public var activeSheet: ActiveSheet?
    public let appVersion: String
    public private(set) var writableAlbums: [PhotoAlbumSummary] = []
    public private(set) var isLoadingAlbums: Bool = false
    public private(set) var isWritingAlbum: Bool = false
    public var sheetWriteError: String?
    public var statusToast: StatusToast?

    @ObservationIgnored private let stateStore: (any AppStateStore)?
    @ObservationIgnored private var isRestoringState = false
    @ObservationIgnored private let observationHolder = ObservationTokenHolder()
    // Keep high-frequency map changes independent of criteria observed by the photo grid.
    private var placeDraft: PlaceFilter?
    private(set) var isAdjustingPlace = false
    @ObservationIgnored private var placeCommitTask: Task<Void, Never>?
    @ObservationIgnored private var isCommittingMapEdit = false
    @ObservationIgnored private var evaluationTask: Task<Void, Never>?
    @ObservationIgnored private var evaluatedCriteria: FilterCriteria?
    @ObservationIgnored private var evaluatedCalendar: Calendar?
    @ObservationIgnored private var reloadPending = false
    @ObservationIgnored private var albumRevision = 0
    @ObservationIgnored private var activeLoadTask: Task<Void, Never>?
    @ObservationIgnored private var toastDismissTask: Task<Void, Never>?
    @ObservationIgnored private var albumAssetIDCache: [String: Set<String>] = [:]

    public init(
        service: any PhotoLibraryService,
        stateStore: (any AppStateStore)? = nil,
        appVersion: String = AppViewModel.bundleAppVersion
    ) {
        self.service = service
        self.stateStore = stateStore
        self.appVersion = appVersion
        self.isRestoringState = true
        self.criteria = FilterCriteria(
            isDateEnabled: false,
            dateFilter: .preset(.last30Days),
            isPlaceEnabled: false,
            placeFilter: PlaceFilter(
                center: PlaceFilter.defaultCenter,
                radiusMeters: PlaceFilter.defaultRadiusMeters
            ),
            isTimeEnabled: false,
            timeFilter: TimeOfDayFilter(fromMinutes: 21 * 60, throughMinutes: 3 * 60),
            hideScreenshots: false,
            mediaMode: .all
        )
        self.authorizationStatus = service.authorizationStatus()

        if let saved = stateStore?.loadState() {
            self.criteria = saved.restoredCriteria()
            if !saved.selectedPlaceLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                self.selectedPlaceLabel = saved.selectedPlaceLabel
            }
            self.columnCount = saved.clampedColumnCount
        }
        self.isRestoringState = false

        if let stateStore, stateStore.dismissedWelcomeVersion() != appVersion {
            self.activeSheet = .welcome
        }

        if criteria.hasActivePrimaryFilter,
           service.isDemoMode || authorizationStatus == .authorized || authorizationStatus == .limited {
            scheduleLibraryLoad()
        }
    }

    public static var bundleAppVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.1.1"
    }

    public convenience init(arguments: [String] = CommandLine.arguments) {
        let isDemo = arguments.contains("--demo")
        let demoPhotosDir: URL? = {
            guard isDemo,
                  let flagIndex = arguments.firstIndex(of: "--demo-photos"),
                  flagIndex + 1 < arguments.count else { return nil }
            return URL(fileURLWithPath: arguments[flagIndex + 1])
        }()

        let selectedService: any PhotoLibraryService = isDemo
            ? DemoPhotoLibraryService(customPhotosDirectory: demoPhotosDir)
            : PhotoKitLibraryService()

        let demoGrid = isDemo && arguments.contains("--demo-grid")
        let demoMap = isDemo && arguments.contains("--demo-map")
        let demoConfirm = isDemo && arguments.contains("--demo-confirm")
        let hasDemoPreset = demoGrid || demoMap || demoConfirm

        let selectedStore: any AppStateStore = isDemo
            ? InMemoryAppStateStore(dismissedWelcomeVersion: hasDemoPreset ? Self.bundleAppVersion : nil)
            : UserDefaultsAppStateStore()
        self.init(service: selectedService, stateStore: selectedStore)

        if hasDemoPreset {
            applyDatePreset(.thisYear)
            selectSearchedPlace(
                coordinate: GeoCoordinate(latitude: 45.5048, longitude: -73.5535),
                label: L10n.text("Old Port, Montreal")
            )
            applyPlaceRadiusPreset(demoMap ? 1000 : 4000)
            hideScreenshots = true
            isMapExpanded = demoMap

            Task { @MainActor [weak self] in
                guard let self else { return }
                if let loadTask = self.activeLoadTask {
                    await loadTask.value
                } else {
                    await self.loadLibraryIfNeeded()
                }
                if demoGrid, self.matchedItems.count > 2 {
                    self.toggleExclusion(for: self.matchedItems[2].id)
                }
                if demoConfirm, self.canWriteSelection {
                    self.openConfirmNewAlbumSheet()
                }
            }
        }
    }

    public var isWelcomeDismissedForCurrentVersion: Bool {
        stateStore?.dismissedWelcomeVersion() == appVersion
    }

    public func openWelcomeSheet() {
        sheetWriteError = nil
        activeSheet = .welcome
    }

    public func openHelpSheet() {
        sheetWriteError = nil
        activeSheet = .help
    }

    public func dismissWelcome(dontShowAgainForVersion: Bool) {
        if let stateStore {
            if dontShowAgainForVersion {
                stateStore.setDismissedWelcomeVersion(appVersion)
            } else if stateStore.dismissedWelcomeVersion() == appVersion {
                stateStore.setDismissedWelcomeVersion(nil)
            }
        }
        if activeSheet == .welcome {
            activeSheet = nil
        }
    }

    public func flushPendingState() {
        guard let stateStore else { return }
        var effectiveCriteria = criteria
        if let placeDraft {
            effectiveCriteria.placeFilter = placeDraft
            effectiveCriteria.isPlaceEnabled = true
        }
        stateStore.saveState(
            PersistedAppState(
                criteria: effectiveCriteria,
                selectedPlaceLabel: selectedPlaceLabel,
                columnCount: columnCount
            )
        )
    }

    private func persistStateIfConfigured() {
        guard !isRestoringState, let stateStore else { return }
        stateStore.saveState(
            PersistedAppState(
                criteria: criteria,
                selectedPlaceLabel: selectedPlaceLabel,
                columnCount: columnCount
            )
        )
    }

    // MARK: - Derived Properties

    public var isDemoMode: Bool {
        service.isDemoMode
    }

    public var hasActivePrimaryFilter: Bool {
        criteria.hasActivePrimaryFilter
    }

    public var matchedItems: [PhotoItem] {
        evaluationResult.matchedItems
    }

    public var prePlaceGeotaggedItems: [PhotoItem] {
        evaluationResult.prePlaceGeotaggedItems
    }

    public var missingGPSCount: Int {
        evaluationResult.missingGPSCount
    }

    public var finalItems: [PhotoItem] {
        AlbumWritePlanner.finalItems(matchedItems: matchedItems, excludedIDs: excludedIDs)
    }

    public var finalCount: Int {
        matchedItems.count - excludedMatchedCount
    }

    public var excludedMatchedCount: Int {
        excludedIDs.count(where: { layout.positions[$0] != nil })
    }

    public var finalMediaCounts: (photos: Int, videos: Int) {
        AlbumWritePlanner.mediaCounts(of: finalItems)
    }

    public var finalDateSpan: (earliest: Date, latest: Date)? {
        AlbumWritePlanner.dateSpan(of: finalItems)
    }

    var quickPreviewIndex: Int? {
        guard isQuickPreviewPresented, !matchedItems.isEmpty else { return nil }
        return focusedItemID.flatMap { layout.positions[$0]?.index } ?? 0
    }

    public var quickPreviewItem: PhotoItem? {
        quickPreviewIndex.map { matchedItems[$0] }
    }

    public var needsPhotosPermissionPrompt: Bool {
        !isDemoMode && hasActivePrimaryFilter && authorizationStatus != .authorized && authorizationStatus != .limited
    }

    // MARK: - Filter Mutators & Bindings

    public var isDateEnabled: Bool {
        get { criteria.isDateEnabled }
        set { criteria.isDateEnabled = newValue }
    }

    public var dateFrom: Date {
        get { criteria.dateFilter.from }
        set {
            var updated = criteria.dateFilter
            updated.from = newValue
            if updated.from > updated.through {
                updated.through = updated.from
            }
            criteria.dateFilter = updated
        }
    }

    public var dateThrough: Date {
        get { criteria.dateFilter.through }
        set {
            var updated = criteria.dateFilter
            updated.through = max(updated.from, newValue)
            criteria.dateFilter = updated
        }
    }

    public func applyDatePreset(_ preset: DateFilter.QuickPreset, now: Date = Date(), calendar: Calendar = .current) {
        criteria.dateFilter = .preset(preset, now: now, calendar: calendar)
        if !criteria.isDateEnabled {
            criteria.isDateEnabled = true
        }
    }

    public var isPlaceEnabled: Bool {
        get { isAdjustingPlace || criteria.isPlaceEnabled }
        set {
            let place = displayedPlace
            cancelMapEdit()
            var next = criteria
            next.isPlaceEnabled = newValue
            next.placeFilter = place
            criteria = next
        }
    }

    private var displayedPlace: PlaceFilter {
        placeDraft ?? criteria.placeFilter
    }

    public var placeCenter: GeoCoordinate {
        get { displayedPlace.center }
        set {
            var place = displayedPlace
            cancelMapEdit()
            place.center = newValue
            criteria.placeFilter = place
        }
    }

    public var placeRadiusMeters: Double {
        get { displayedPlace.radiusMeters }
        set {
            let place = PlaceFilter(center: placeCenter, radiusMeters: newValue)
            cancelMapEdit()
            criteria.placeFilter = place
        }
    }

    public func selectSearchedPlace(coordinate: GeoCoordinate, label: String?) {
        let place = PlaceFilter(center: coordinate, radiusMeters: placeRadiusMeters)
        if let label, !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            selectedPlaceLabel = label
        } else {
            selectedPlaceLabel = MintTheme.formattedCoordinate(coordinate)
        }
        applyPlace(place, reframe: true)
    }

    /// Discrete drops and slider edits commit after half a second of quiet.
    public func movePlacePin(to coordinate: GeoCoordinate) {
        previewPlacePin(at: coordinate)
        finishMapEdit()
    }

    func previewPlacePin(at coordinate: GeoCoordinate) {
        guard abs(coordinate.latitude) <= 90, abs(coordinate.longitude) <= 180 else { return }
        if !isAdjustingPlace || displayedPlace.center != coordinate {
            selectedPlaceLabel = L10n.text("Dropped pin")
        }
        stagePlace(PlaceFilter(center: coordinate, radiusMeters: placeRadiusMeters))
    }

    func previewRadius(_ meters: Double) {
        stagePlace(PlaceFilter(center: placeCenter, radiusMeters: meters))
    }

    private func stagePlace(_ place: PlaceFilter) {
        placeCommitTask?.cancel()
        placeCommitTask = nil
        if !isAdjustingPlace { isAdjustingPlace = true }
        placeDraft = place
    }

    func finishMapEdit() {
        guard isAdjustingPlace else { return }
        placeCommitTask?.cancel()
        placeCommitTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            guard let self, !Task.isCancelled, let place = self.placeDraft else { return }
            self.placeCommitTask = nil
            self.applyPlace(place, reframe: false)
        }
    }

    private func cancelMapEdit() {
        placeCommitTask?.cancel()
        placeCommitTask = nil
        placeDraft = nil
        isAdjustingPlace = false
    }

    private func applyPlace(_ place: PlaceFilter, reframe: Bool) {
        cancelMapEdit()
        var next = criteria
        next.placeFilter = place
        next.isPlaceEnabled = true
        isCommittingMapEdit = true
        criteria = next
        isCommittingMapEdit = false
        if reframe { mapCameraZoomTrigger += 1 }
    }

    public func applyPlaceRadiusPreset(_ meters: Double) {
        applyPlace(PlaceFilter(center: placeCenter, radiusMeters: meters), reframe: true)
    }

    public func updateMapSpanDegrees(_ span: Double) {
        let clamped = max(span, 0.0005)
        if abs(clamped - spanDegrees) > 0.0001 {
            spanDegrees = clamped
        }
    }

    public var isTimeEnabled: Bool {
        get { criteria.isTimeEnabled }
        set { criteria.isTimeEnabled = newValue }
    }

    public var timeFromMinutes: Int {
        get { criteria.timeFilter.fromMinutes }
        set {
            var updated = criteria.timeFilter
            updated.fromMinutes = min(max(newValue, 0), 1439)
            criteria.timeFilter = updated
        }
    }

    public var timeThroughMinutes: Int {
        get { criteria.timeFilter.throughMinutes }
        set {
            var updated = criteria.timeFilter
            updated.throughMinutes = min(max(newValue, 0), 1439)
            criteria.timeFilter = updated
        }
    }

    public var hideScreenshots: Bool {
        get { criteria.hideScreenshots }
        set { criteria.hideScreenshots = newValue }
    }

    public var mediaMode: MediaFilterMode {
        get { criteria.mediaMode }
        set { criteria.mediaMode = newValue }
    }

    // MARK: - Library Loading & Observation (Zero-Active-Filter + TCC Guarded)

    private func handleCriteriaChanged(from oldValue: FilterCriteria) {
        guard !isRestoringState else { return }
        persistStateIfConfigured()

        if !isCommittingMapEdit && !oldValue.isPlaceEnabled && criteria.isPlaceEnabled {
            mapCameraZoomTrigger += 1
        }

        if !criteria.hasActivePrimaryFilter {
            clearEvaluation()
            isQuickPreviewPresented = false
            isMapExpanded = false
            return
        }

        if hasLoadedLibrary {
            recomputeEvaluation()
        } else {
            scheduleLibraryLoad()
        }
    }

    private func scheduleLibraryLoad() {
        guard activeLoadTask == nil else { return }
        activeLoadTask = Task { [weak self] in
            guard let self else { return }
            await self.loadLibraryIfNeeded()
            self.activeLoadTask = nil
        }
    }

    public func loadLibraryIfNeeded() async {
        guard criteria.hasActivePrimaryFilter else {
            clearEvaluation()
            return
        }

        guard !isLoadingLibrary else { return }
        if hasLoadedLibrary { return }

        isLoadingLibrary = true
        libraryLoadError = nil
        defer { isLoadingLibrary = false }

        let currentStatus = service.authorizationStatus()
        if currentStatus == .notDetermined {
            authorizationStatus = await service.requestAuthorizationIfNeeded()
        } else {
            authorizationStatus = currentStatus
        }

        guard criteria.hasActivePrimaryFilter,
              authorizationStatus == .authorized || authorizationStatus == .limited else {
            clearEvaluation()
            return
        }
        await fetchMetadata()
    }

    public func requestPhotosAccessAndLoad() async {
        await loadLibraryIfNeeded()
    }

    public func refreshAuthorizationStatus() async {
        let updated = service.authorizationStatus()
        let changed = authorizationStatus != updated
        authorizationStatus = updated
        if changed {
            invalidateObservation()
            clearEvaluation()
            isQuickPreviewPresented = false
            allItems = []
            writableAlbums = []
            invalidateAlbumCache()
            hasLoadedLibrary = false
        }
        if criteria.hasActivePrimaryFilter, updated == .authorized || updated == .limited {
            if !hasLoadedLibrary {
                await loadLibraryIfNeeded()
            } else if evaluatedCalendar != Calendar.current {
                recomputeEvaluation()
            }
        }
    }

    public func reloadLibraryItems() async {
        guard criteria.hasActivePrimaryFilter else { return }
        guard !isLoadingLibrary else {
            reloadPending = true
            return
        }
        isLoadingLibrary = true
        defer { isLoadingLibrary = false }
        await fetchMetadata()
    }

    // Serialize refreshes. A burst of library changes needs at most one follow-up scan.
    private func fetchMetadata() async {
        repeat {
            reloadPending = false
            libraryLoadError = nil
            do {
                let fetched = try await service.fetchAllMetadataItems()
                guard authorizationStatus == .authorized || authorizationStatus == .limited else { return }
                if reloadPending && criteria.hasActivePrimaryFilter { continue }
                evaluatedCriteria = nil
                allItems = fetched
                hasLoadedLibrary = true
                recomputeEvaluation()
                registerLibraryObservationIfAllowed()
            } catch {
                libraryLoadError = error.localizedDescription
                if !hasLoadedLibrary { clearEvaluation() }
            }
        } while reloadPending && criteria.hasActivePrimaryFilter
    }

    private func registerLibraryObservationIfAllowed() {
        guard !service.isDemoMode else { return }
        guard authorizationStatus == .authorized || authorizationStatus == .limited else { return }
        guard !observationHolder.hasToken else { return }

        let token = service.observeLibraryChanges { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.invalidateAlbumCache()
                if self.criteria.hasActivePrimaryFilter {
                    await self.reloadLibraryItems()
                } else {
                    // Defer the rescan until a filter is enabled again.
                    self.hasLoadedLibrary = false
                }
                if self.activeSheet != nil {
                    await self.loadWritableAlbums()
                }
            }
        }
        observationHolder.store(token)
    }

    public func invalidateObservation() {
        observationHolder.invalidate()
    }

    private func clearEvaluation() {
        evaluationTask?.cancel()
        evaluationTask = nil
        isEvaluating = false
        evaluatedCriteria = nil
        evaluationResult = .empty
        layout = MasonryLayout(items: [], columnCount: columnCount)
        mapClusters = []
        focusedItemID = nil
    }

    private func updateClusters() {
        guard let evaluatedCriteria else { return }
        mapClusters = MapClusterer.cluster(
            items: prePlaceGeotaggedItems,
            placeFilter: evaluatedCriteria.isPlaceEnabled ? evaluatedCriteria.placeFilter : nil,
            spanDegrees: spanDegrees
        )
    }

    public func recomputeEvaluation() {
        guard criteria.hasActivePrimaryFilter else {
            clearEvaluation()
            return
        }
        evaluationTask?.cancel()
        let calendar = Calendar.current
        let previous = evaluatedCalendar == calendar ? evaluatedCriteria.map { ($0, evaluationResult) } : nil
        let evaluate = { @Sendable [allItems, criteria, columnCount, spanDegrees] in
            EvaluationSnapshot(
                items: allItems, criteria: criteria, calendar: calendar,
                previous: previous, columnCount: columnCount, spanDegrees: spanDegrees
            )
        }

        // Keep small libraries immediate. Larger snapshots publish together on the main actor.
        if allItems.count <= 2_000 {
            if let snapshot = evaluate() { publish(snapshot, calendar: calendar) }
        } else {
            isEvaluating = true
            evaluationTask = Task.detached(priority: .userInitiated) { [weak self] in
                guard let snapshot = evaluate(), !Task.isCancelled else { return }
                await self?.publish(snapshot, calendar: calendar)
            }
        }
    }

    private func publish(_ snapshot: EvaluationSnapshot, calendar: Calendar) {
        guard !Task.isCancelled else { return }
        let result = snapshot.result
        selectionRevision &+= 1
        evaluationResult = result
        evaluatedCriteria = criteria
        evaluatedCalendar = calendar
        layout = snapshot.layout.columns.count == columnCount ? snapshot.layout :
            MasonryLayout(items: result.matchedItems, columnCount: columnCount)
        if snapshot.spanDegrees == spanDegrees {
            mapClusters = snapshot.clusters
        } else {
            updateClusters()
        }
        if focusedItemID.flatMap({ layout.positions[$0] }) == nil {
            focusedItemID = result.matchedItems.first?.id
        }
        if result.matchedItems.isEmpty { isQuickPreviewPresented = false }
        isEvaluating = false
        evaluationTask = nil
    }

    // MARK: - Grid Exclusion, Focus & Quick Preview

    public func toggleExclusion(for itemID: String) {
        focusedItemID = itemID
        if excludedIDs.contains(itemID) {
            excludedIDs.remove(itemID)
        } else {
            excludedIDs.insert(itemID)
        }
    }

    public func clearExclusions() {
        excludedIDs.removeAll()
    }

    public func isExcluded(_ itemID: String) -> Bool {
        excludedIDs.contains(itemID)
    }

    public func moveFocus(_ direction: GridMoveDirection) {
        focusedItemID = layout.nextFocusedID(currentID: focusedItemID, direction: direction)
    }

    public func openQuickPreview(for itemID: String) {
        guard layout.positions[itemID] != nil else { return }
        focusedItemID = itemID
        isQuickPreviewPresented = true
    }

    public func openQuickPreviewForFocusedItem() {
        guard hasActivePrimaryFilter, !isMapExpanded else { return }
        if let focusedItemID, layout.positions[focusedItemID] != nil {
            isQuickPreviewPresented = true
        } else if let firstID = matchedItems.first?.id {
            focusedItemID = firstID
            isQuickPreviewPresented = true
        }
    }

    public func closeQuickPreview() {
        isQuickPreviewPresented = false
    }

    public func stepQuickPreview(offset: Int) {
        let items = matchedItems
        guard !items.isEmpty else { return }
        let currentIndex = focusedItemID.flatMap { layout.positions[$0]?.index } ?? 0
        let nextIndex = min(max(currentIndex + offset, 0), items.count - 1)
        focusedItemID = items[nextIndex].id
    }

    // MARK: - Thumbnails & Previews

    public func loadThumbnail(for itemID: String, targetSize: CGSize) async -> NSImage? {
        await service.loadThumbnail(for: itemID, targetSize: targetSize)
    }

    public func loadQuickPreview(for item: PhotoItem) async -> PhotoPreviewContent? {
        await service.loadQuickPreview(for: item)
    }

    // MARK: - Albums & Writes

    public func openConfirmNewAlbumSheet() {
        guard canWriteSelection else { return }
        sheetWriteError = nil
        activeSheet = .confirmNewAlbum
        Task {
            await loadWritableAlbums()
        }
    }

    public func openAddToExistingSheet() {
        guard canWriteSelection else { return }
        sheetWriteError = nil
        invalidateAlbumCache()
        activeSheet = .addToExisting
        Task {
            await loadWritableAlbums()
        }
    }

    public func dismissSheet() {
        activeSheet = nil
        sheetWriteError = nil
    }

    public func loadWritableAlbums() async {
        isLoadingAlbums = true
        defer { isLoadingAlbums = false }
        do {
            writableAlbums = try await service.fetchUserAlbums()
        } catch {
            sheetWriteError = error.localizedDescription
        }
    }

    public func exactNameCollisions(for title: String) -> [PhotoAlbumSummary] {
        AlbumWritePlanner.exactNameCollisions(title: title, in: writableAlbums)
    }

    private func invalidateAlbumCache() {
        albumRevision &+= 1
        selectionRevision &+= 1
        albumAssetIDCache.removeAll()
    }

    public func existingAssetIDs(in album: PhotoAlbumSummary) async -> Set<String>? {
        guard !Task.isCancelled else { return nil }
        let revision = albumRevision
        if let cached = albumAssetIDCache[album.id] {
            return cached
        }
        do {
            let ids = try await service.fetchAssetIDs(inAlbumID: album.id)
            guard !Task.isCancelled, revision == albumRevision else { return nil }
            albumAssetIDCache[album.id] = ids
            return ids
        } catch {
            guard !Task.isCancelled, revision == albumRevision else { return nil }
            sheetWriteError = error.localizedDescription
            return nil
        }
    }

    public func appendPlan(for album: PhotoAlbumSummary, existingIDs: Set<String>) -> AlbumWritePlanner.AppendPlan {
        AlbumWritePlanner.planAppend(
            selectedIDs: finalItems.map(\.id),
            to: album,
            existingAlbumAssetIDs: existingIDs
        )
    }

    @discardableResult
    public func createNewAlbum(title: String) async -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            sheetWriteError = PhotoLibraryError.emptyAlbumTitle.localizedDescription
            return false
        }

        guard selectionIsCurrent else { return false }
        let ids = finalItems.map(\.id)
        guard !ids.isEmpty else {
            sheetWriteError = L10n.text("Select at least one non-excluded photo or video.")
            return false
        }

        isWritingAlbum = true
        sheetWriteError = nil
        defer { isWritingAlbum = false }

        do {
            let outcome = try await service.createAlbum(title: trimmed, assetIDs: ids)
            activeSheet = nil
            invalidateAlbumCache()
            writableAlbums = []
            showToast(
                title: L10n.text("Created “\(outcome.albumTitle)”"),
                detail: L10n.added(outcome.addedCount)
            )
            return true
        } catch {
            sheetWriteError = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func appendSelectedItems(to album: PhotoAlbumSummary) async -> Bool {
        guard selectionIsCurrent else { return false }
        let ids = finalItems.map(\.id)
        guard !ids.isEmpty else {
            sheetWriteError = L10n.text("Select at least one non-excluded photo or video.")
            return false
        }

        isWritingAlbum = true
        sheetWriteError = nil
        defer { isWritingAlbum = false }

        do {
            let outcome = try await service.addAssets(assetIDs: ids, toAlbum: album)
            activeSheet = nil
            invalidateAlbumCache()
            writableAlbums = []

            let detail: String
            if outcome.addedCount == 0 && outcome.skippedDuplicateCount > 0 {
                detail = L10n.text("All \(outcome.skippedDuplicateCount) already in album (0 added)")
            } else if outcome.skippedDuplicateCount > 0 {
                detail = L10n.text("\(outcome.addedCount) added · \(outcome.skippedDuplicateCount) already in album skipped")
            } else {
                detail = L10n.added(outcome.addedCount)
            }

            showToast(
                title: outcome.addedCount == 0 ? L10n.text("No new items for “\(outcome.albumTitle)”") : L10n.text("Updated “\(outcome.albumTitle)”"),
                detail: detail
            )
            return true
        } catch {
            sheetWriteError = error.localizedDescription
            return false
        }
    }

    public func showToast(title: String, detail: String? = nil, isError: Bool = false) {
        toastDismissTask?.cancel()
        let toast = StatusToast(title: title, detail: detail, isError: isError)
        statusToast = toast
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4.5))
            guard !Task.isCancelled else { return }
            if self?.statusToast?.id == toast.id {
                self?.statusToast = nil
            }
        }
    }

    public func dismissToast() {
        toastDismissTask?.cancel()
        statusToast = nil
    }
}
