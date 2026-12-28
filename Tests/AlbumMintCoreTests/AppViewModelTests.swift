@testable import AlbumMintApp
import AlbumMintCore
import AlbumMintPhotoKit
import AppKit
import MapKit
import XCTest

private final class SpyPhotoLibraryService: PhotoLibraryService, @unchecked Sendable {
    private let lock = NSLock()

    let isDemoMode: Bool

    private var _authorizationStatus: PhotoLibraryAuthorizationStatus
    private var _requestAuthorizationResult: PhotoLibraryAuthorizationStatus
    private var _items: [PhotoItem]
    private var _albums: [PhotoAlbumSummary]
    private var _albumAssetIDs: [String: Set<String>]

    private var _fetchMetadataError: Error?
    private var _fetchAlbumsError: Error?
    private var _createAlbumError: Error?
    private var _addAssetsError: Error?

    private var _callLog: [String] = []
    private var _authorizationStatusCallCount = 0
    private var _requestAuthorizationCallCount = 0
    private var _fetchAllMetadataCallCount = 0
    private var _fetchUserAlbumsCallCount = 0
    private var _fetchAssetIDsCallCount = 0
    private var _createAlbumCalls: [(title: String, assetIDs: [String])] = []
    private var _addAssetsCalls: [(assetIDs: [String], album: PhotoAlbumSummary)] = []
    private var _observeLibraryChangesCallCount = 0
    private var _invalidatedObserverCount = 0
    private var _storedHandler: (@Sendable () -> Void)?

    init(
        isDemoMode: Bool = false,
        authorizationStatus: PhotoLibraryAuthorizationStatus = .notDetermined,
        requestAuthorizationResult: PhotoLibraryAuthorizationStatus = .authorized,
        items: [PhotoItem] = [],
        albums: [PhotoAlbumSummary] = [],
        albumAssetIDs: [String: Set<String>] = [:]
    ) {
        self.isDemoMode = isDemoMode
        self._authorizationStatus = authorizationStatus
        self._requestAuthorizationResult = requestAuthorizationResult
        self._items = items
        self._albums = albums
        self._albumAssetIDs = albumAssetIDs
    }

    private func sync<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    // MARK: - Spy Configuration

    func setAuthorizationStatus(_ status: PhotoLibraryAuthorizationStatus) {
        sync { _authorizationStatus = status }
    }

    func setRequestAuthorizationResult(_ status: PhotoLibraryAuthorizationStatus) {
        sync { _requestAuthorizationResult = status }
    }

    func setItems(_ items: [PhotoItem]) {
        sync { _items = items }
    }

    func setAlbums(_ albums: [PhotoAlbumSummary], assetIDs: [String: Set<String>] = [:]) {
        sync {
            _albums = albums
            _albumAssetIDs = assetIDs
        }
    }

    func setCreateAlbumError(_ error: Error?) {
        sync { _createAlbumError = error }
    }

    func setAddAssetsError(_ error: Error?) {
        sync { _addAssetsError = error }
    }

    func setFetchMetadataError(_ error: Error?) {
        sync { _fetchMetadataError = error }
    }

    func setFetchAlbumsError(_ error: Error?) {
        sync { _fetchAlbumsError = error }
    }

    // MARK: - Spy Inspection

    var callLog: [String] {
        sync { _callLog }
    }

    var requestAuthorizationCallCount: Int {
        sync { _requestAuthorizationCallCount }
    }

    var fetchAllMetadataCallCount: Int {
        sync { _fetchAllMetadataCallCount }
    }

    var observeLibraryChangesCallCount: Int {
        sync { _observeLibraryChangesCallCount }
    }

    var invalidatedObserverCount: Int {
        sync { _invalidatedObserverCount }
    }

    var createAlbumCalls: [(title: String, assetIDs: [String])] {
        sync { _createAlbumCalls }
    }

    var addAssetsCalls: [(assetIDs: [String], album: PhotoAlbumSummary)] {
        sync { _addAssetsCalls }
    }

    func triggerLibraryChange() {
        let handler = sync { _storedHandler }
        handler?()
    }

    // MARK: - PhotoLibraryService Conformance

    func authorizationStatus() -> PhotoLibraryAuthorizationStatus {
        sync {
            _authorizationStatusCallCount += 1
            return _authorizationStatus
        }
    }

    func requestAuthorizationIfNeeded() async -> PhotoLibraryAuthorizationStatus {
        sync {
            _requestAuthorizationCallCount += 1
            _callLog.append("requestAuthorizationIfNeeded")
            let next = _requestAuthorizationResult
            _authorizationStatus = next
            return next
        }
    }

    func fetchAllMetadataItems() async throws -> [PhotoItem] {
        let (error, snapshot): (Error?, [PhotoItem]) = sync {
            _fetchAllMetadataCallCount += 1
            _callLog.append("fetchAllMetadataItems")
            return (_fetchMetadataError, _items)
        }

        if let error {
            throw error
        }
        return snapshot
    }

    func fetchUserAlbums() async throws -> [PhotoAlbumSummary] {
        let (error, snapshot): (Error?, [PhotoAlbumSummary]) = sync {
            _fetchUserAlbumsCallCount += 1
            _callLog.append("fetchUserAlbums")
            return (_fetchAlbumsError, _albums)
        }

        if let error {
            throw error
        }
        return snapshot
    }

    func fetchAssetIDs(inAlbumID albumID: String) async throws -> Set<String> {
        let ids: Set<String>? = sync {
            _fetchAssetIDsCallCount += 1
            return _albumAssetIDs[albumID]
        }

        guard let ids else {
            throw PhotoLibraryError.albumNotFound(albumID)
        }
        return ids
    }

    func loadThumbnail(for itemID: String, targetSize: CGSize) async -> NSImage? {
        nil
    }

    func loadQuickPreview(for item: PhotoItem) async -> PhotoPreviewContent? {
        nil
    }

    func createAlbum(title: String, assetIDs: [String]) async throws -> AlbumWriteOutcome {
        let error: Error? = sync {
            _createAlbumCalls.append((title: title, assetIDs: assetIDs))
            _callLog.append("createAlbum")
            return _createAlbumError
        }

        if let error {
            throw error
        }

        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw PhotoLibraryError.emptyAlbumTitle
        }

        let uniqueIDs = Array(Set(assetIDs))
        let newAlbum = PhotoAlbumSummary(
            id: "spy-album-\(UUID().uuidString)",
            title: trimmed,
            assetCount: uniqueIDs.count
        )
        sync {
            _albums.append(newAlbum)
            _albumAssetIDs[newAlbum.id] = Set(uniqueIDs)
        }

        return AlbumWriteOutcome(
            albumTitle: trimmed,
            addedCount: uniqueIDs.count,
            skippedDuplicateCount: 0,
            createdNewAlbum: true
        )
    }

    func addAssets(assetIDs: [String], toAlbum album: PhotoAlbumSummary) async throws -> AlbumWriteOutcome {
        let error: Error? = sync {
            _addAssetsCalls.append((assetIDs: assetIDs, album: album))
            _callLog.append("addAssets")
            return _addAssetsError
        }

        if let error {
            throw error
        }

        return try sync {
            guard let idx = _albums.firstIndex(where: { $0.id == album.id }) else {
                throw PhotoLibraryError.albumNotFound(album.title)
            }

            let existing = _albumAssetIDs[album.id] ?? []
            let plan = AlbumWritePlanner.planAppend(
                selectedIDs: assetIDs,
                to: album,
                existingAlbumAssetIDs: existing
            )
            let updatedSet = existing.union(plan.assetIDsToAdd)
            _albumAssetIDs[album.id] = updatedSet
            _albums[idx] = PhotoAlbumSummary(
                id: album.id,
                title: album.title,
                assetCount: updatedSet.count
            )

            return AlbumWriteOutcome(
                albumTitle: album.title,
                addedCount: plan.assetIDsToAdd.count,
                skippedDuplicateCount: plan.skippedDuplicateCount,
                createdNewAlbum: false
            )
        }
    }

    func observeLibraryChanges(_ handler: @escaping @Sendable () -> Void) -> LibraryObservationToken? {
        sync {
            _observeLibraryChangesCallCount += 1
            _callLog.append("observeLibraryChanges")
            _storedHandler = handler
        }

        return LibraryObservationToken { [weak self] in
            self?.sync {
                self?._invalidatedObserverCount += 1
                self?._storedHandler = nil
            }
        }
    }
}

@MainActor
final class AppViewModelTests: XCTestCase {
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
        minute: Int = 0
    ) -> Date {
        var components = DateComponents()
        components.calendar = fixedCalendar
        components.timeZone = fixedCalendar.timeZone
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = 0
        return fixedCalendar.date(from: components)!
    }

    private func makeItem(
        id: String,
        date: Date? = nil,
        coordinate: GeoCoordinate? = GeoCoordinate(latitude: 45.5048, longitude: -73.5535),
        mediaKind: MediaKind = .photo,
        isScreenshot: Bool = false,
        width: Int = 1600,
        height: Int = 1200
    ) -> PhotoItem {
        PhotoItem(
            id: id,
            creationDate: date,
            coordinate: coordinate,
            mediaKind: mediaKind,
            isScreenshot: isScreenshot,
            pixelWidth: width,
            pixelHeight: height,
            durationSeconds: mediaKind == .video ? 12 : 0
        )
    }

    private func waitUntilLoaded(_ viewModel: AppViewModel) async {
        for _ in 0..<50 {
            if !viewModel.isLoadingLibrary && viewModel.hasLoadedLibrary {
                return
            }
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    // MARK: - 1. Initial State & Zero-Active-Filter Guard

    func testInitialStateAndZeroActiveFilterGuardWithRealSpyAndDemoMode() async {
        let now = Date()
        let sampleItems = [
            makeItem(id: "p1", date: now),
            makeItem(id: "p2", date: now, mediaKind: .video)
        ]
        let spy = SpyPhotoLibraryService(
            isDemoMode: false,
            authorizationStatus: .notDetermined,
            requestAuthorizationResult: .authorized,
            items: sampleItems
        )

        let spyVM = AppViewModel(service: spy)
        XCTAssertFalse(spyVM.isDemoMode)
        XCTAssertFalse(spyVM.isDateEnabled)
        XCTAssertFalse(spyVM.isPlaceEnabled)
        XCTAssertFalse(spyVM.isTimeEnabled)
        XCTAssertFalse(spyVM.hasActivePrimaryFilter)
        XCTAssertFalse(spyVM.hasLoadedLibrary)
        XCTAssertTrue(spyVM.matchedItems.isEmpty)
        XCTAssertEqual(spyVM.finalCount, 0)

        await spyVM.loadLibraryIfNeeded()

        XCTAssertEqual(spy.fetchAllMetadataCallCount, 0)
        XCTAssertEqual(spy.requestAuthorizationCallCount, 0)
        XCTAssertEqual(spy.observeLibraryChangesCallCount, 0)
        XCTAssertFalse(spyVM.hasLoadedLibrary)
        XCTAssertTrue(spyVM.matchedItems.isEmpty)

        // `--demo` argument launcher also starts with all 3 toggles false and loads nothing on launch.
        let demoVM = AppViewModel(arguments: ["AlbumMint", "--demo"])
        XCTAssertTrue(demoVM.isDemoMode)
        XCTAssertFalse(demoVM.isDateEnabled)
        XCTAssertFalse(demoVM.isPlaceEnabled)
        XCTAssertFalse(demoVM.isTimeEnabled)
        XCTAssertFalse(demoVM.hasActivePrimaryFilter)
        XCTAssertFalse(demoVM.hasLoadedLibrary)
        XCTAssertTrue(demoVM.allItems.isEmpty)
        XCTAssertTrue(demoVM.matchedItems.isEmpty)

        await demoVM.loadLibraryIfNeeded()
        XCTAssertFalse(demoVM.hasLoadedLibrary)
        XCTAssertTrue(demoVM.allItems.isEmpty)
        XCTAssertTrue(demoVM.matchedItems.isEmpty)
    }

    // MARK: - 2. TCC Prompt Guard (`observeLibraryChanges`)

    func testTCCPromptGuardAndObserverRegistrationOrder() async {
        let now = Date()
        let items = [
            makeItem(id: "p1", date: now),
            makeItem(id: "p2", date: now.addingTimeInterval(-3600))
        ]
        let spy = SpyPhotoLibraryService(
            isDemoMode: false,
            authorizationStatus: .notDetermined,
            requestAuthorizationResult: .authorized,
            items: items
        )
        let viewModel = AppViewModel(service: spy)

        // Zero active filters -> never requests TCC or registers observer.
        await viewModel.loadLibraryIfNeeded()
        XCTAssertEqual(spy.callLog, [])
        XCTAssertEqual(spy.observeLibraryChangesCallCount, 0)

        // Activating a filter triggers requestAuthorizationIfNeeded -> fetchAllMetadataItems -> observeLibraryChanges.
        viewModel.applyDatePreset(.last30Days, now: now)
        await waitUntilLoaded(viewModel)

        XCTAssertEqual(viewModel.authorizationStatus, .authorized)
        XCTAssertTrue(viewModel.hasLoadedLibrary)
        XCTAssertEqual(viewModel.matchedItems.count, 2)
        XCTAssertEqual(
            spy.callLog,
            ["requestAuthorizationIfNeeded", "fetchAllMetadataItems", "observeLibraryChanges"]
        )

        // Toggling more filters does not re-fetch or register duplicate observers.
        viewModel.isTimeEnabled = true
        viewModel.isPlaceEnabled = true
        await viewModel.loadLibraryIfNeeded()
        XCTAssertEqual(spy.requestAuthorizationCallCount, 1)
        XCTAssertEqual(spy.fetchAllMetadataCallCount, 1)
        XCTAssertEqual(spy.observeLibraryChangesCallCount, 1)

        viewModel.invalidateObservation()
        XCTAssertEqual(spy.invalidatedObserverCount, 1)
    }

    func testTCCDeniedDoesNotFetchMetadataOrRegisterObserver() async {
        let spy = SpyPhotoLibraryService(
            isDemoMode: false,
            authorizationStatus: .notDetermined,
            requestAuthorizationResult: .denied,
            items: [makeItem(id: "p1", date: Date())]
        )
        let viewModel = AppViewModel(service: spy)
        viewModel.isDateEnabled = true

        for _ in 0..<30 {
            if !viewModel.isLoadingLibrary && spy.requestAuthorizationCallCount == 1 {
                break
            }
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(5))
        }

        XCTAssertEqual(viewModel.authorizationStatus, .denied)
        XCTAssertTrue(viewModel.needsPhotosPermissionPrompt)
        XCTAssertFalse(viewModel.hasLoadedLibrary)
        XCTAssertEqual(spy.requestAuthorizationCallCount, 1)
        XCTAssertEqual(spy.fetchAllMetadataCallCount, 0)
        XCTAssertEqual(spy.observeLibraryChangesCallCount, 0)
    }

    func testDemoModeLoadsAll72ItemsWithoutRequestingTCCOrObserver() async {
        let demoVM = AppViewModel(arguments: ["AlbumMint", "--demo"])
        demoVM.applyDatePreset(.lastYear)
        await waitUntilLoaded(demoVM)

        XCTAssertTrue(demoVM.hasLoadedLibrary)
        XCTAssertEqual(demoVM.allItems.count, 72)
        XCTAssertFalse(demoVM.matchedItems.isEmpty)
        XCTAssertFalse(demoVM.needsPhotosPermissionPrompt)

        // Also confirm with a demo-flagged spy that neither requestAuthorization nor observeLibraryChanges is invoked.
        let demoSpy = SpyPhotoLibraryService(
            isDemoMode: true,
            authorizationStatus: .authorized,
            items: [makeItem(id: "d1", date: Date())]
        )
        let demoSpyVM = AppViewModel(service: demoSpy)
        demoSpyVM.isDateEnabled = true
        await waitUntilLoaded(demoSpyVM)

        XCTAssertEqual(demoSpy.requestAuthorizationCallCount, 0)
        XCTAssertEqual(demoSpy.fetchAllMetadataCallCount, 1)
        XCTAssertEqual(demoSpy.observeLibraryChangesCallCount, 0)
    }

    // MARK: - 3. Filter Interactions, Place Auto-Enable & Zoom vs Pin Drag

    func testPlaceAutoEnableAndZoomTriggerVsPinDrag() async {
        let oldPort = GeoCoordinate(latitude: 45.5048, longitude: -73.5535)
        let mileEnd = GeoCoordinate(latitude: 45.5249, longitude: -73.5993)
        let spy = SpyPhotoLibraryService(
            isDemoMode: false,
            authorizationStatus: .authorized,
            items: [
                makeItem(id: "oldport", date: Date(), coordinate: oldPort),
                makeItem(id: "mileend", date: Date(), coordinate: mileEnd)
            ]
        )
        let viewModel = AppViewModel(service: spy)
        XCTAssertFalse(viewModel.isPlaceEnabled)
        XCTAssertEqual(viewModel.mapCameraZoomTrigger, 0)

        // Searching a place auto-enables Place and increments mapCameraZoomTrigger.
        viewModel.selectSearchedPlace(coordinate: mileEnd, label: "Mile End, Montreal")
        await waitUntilLoaded(viewModel)
        XCTAssertTrue(viewModel.isPlaceEnabled)
        XCTAssertEqual(viewModel.placeCenter, mileEnd)
        XCTAssertEqual(viewModel.selectedPlaceLabel, "Mile End, Montreal")
        let triggerAfterSearch = viewModel.mapCameraZoomTrigger
        XCTAssertGreaterThan(triggerAfterSearch, 0)

        // Searching another place while already enabled increments zoom trigger by 1.
        viewModel.selectSearchedPlace(coordinate: oldPort, label: nil)
        XCTAssertEqual(viewModel.placeCenter, oldPort)
        XCTAssertEqual(viewModel.selectedPlaceLabel, MintTheme.formattedCoordinate(oldPort))
        XCTAssertEqual(viewModel.mapCameraZoomTrigger, triggerAfterSearch + 1)

        // Applying a radius preset increments zoom trigger by 1.
        let triggerBeforePreset = viewModel.mapCameraZoomTrigger
        viewModel.applyPlaceRadiusPreset(250)
        XCTAssertEqual(viewModel.placeRadiusMeters, 250)
        XCTAssertEqual(viewModel.mapCameraZoomTrigger, triggerBeforePreset + 1)

        // Dragging the pin via movePlacePin(to:) while Place is enabled MUST NOT increment mapCameraZoomTrigger.
        let triggerBeforeDrag = viewModel.mapCameraZoomTrigger
        let dragPoint1 = GeoCoordinate(latitude: 45.5100, longitude: -73.5600)
        let dragPoint2 = GeoCoordinate(latitude: 45.5150, longitude: -73.5700)
        viewModel.movePlacePin(to: dragPoint1)
        viewModel.movePlacePin(to: dragPoint2)

        XCTAssertEqual(viewModel.placeCenter, dragPoint2)
        XCTAssertEqual(viewModel.mapCameraZoomTrigger, triggerBeforeDrag)

        // Also test auto-enabling Place via preset and via initial pin drop from a disabled state.
        let freshVM = AppViewModel(service: spy)
        freshVM.applyPlaceRadiusPreset(100)
        XCTAssertTrue(freshVM.isPlaceEnabled)
        XCTAssertEqual(freshVM.placeRadiusMeters, 100)
        XCTAssertGreaterThan(freshVM.mapCameraZoomTrigger, 0)

        let dragInitVM = AppViewModel(service: spy)
        dragInitVM.movePlacePin(to: mileEnd)
        XCTAssertTrue(dragInitVM.isPlaceEnabled)
        XCTAssertEqual(dragInitVM.placeCenter, mileEnd)
        let triggerAfterInitialDrop = dragInitVM.mapCameraZoomTrigger
        dragInitVM.movePlacePin(to: oldPort)
        XCTAssertEqual(dragInitVM.mapCameraZoomTrigger, triggerAfterInitialDrop)
    }

    func testDatePresetAndPlaceTimeTogglesUpdateMatchedMissingGPSAndClusters() async {
        let now = Date()
        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: now)
        let oldPort = GeoCoordinate(latitude: 45.5048, longitude: -73.5535)
        let kyoto = GeoCoordinate(latitude: 35.0116, longitude: 135.7681)

        let dayRecent = calendar.date(bySettingHour: 14, minute: 0, second: 0, of: todayStart)!
        let nightRecent = calendar.date(bySettingHour: 22, minute: 30, second: 0, of: todayStart)!
        let lastYearDate = calendar.date(byAdding: .year, value: -1, to: dayRecent)!

        let items = [
            makeItem(id: "oldport-day", date: dayRecent, coordinate: oldPort),
            makeItem(id: "oldport-night", date: nightRecent, coordinate: oldPort),
            makeItem(id: "kyoto-day", date: dayRecent, coordinate: kyoto),
            makeItem(id: "nogps-recent", date: dayRecent, coordinate: nil),
            makeItem(id: "oldport-lastyear", date: lastYearDate, coordinate: oldPort)
        ]

        let spy = SpyPhotoLibraryService(
            isDemoMode: false,
            authorizationStatus: .authorized,
            items: items
        )
        let viewModel = AppViewModel(service: spy)

        viewModel.applyDatePreset(.last30Days, now: now, calendar: calendar)
        await waitUntilLoaded(viewModel)

        XCTAssertTrue(viewModel.isDateEnabled)
        XCTAssertEqual(viewModel.matchedItems.map(\.id), ["oldport-day", "oldport-night", "kyoto-day", "nogps-recent"])
        XCTAssertEqual(viewModel.missingGPSCount, 1 - 1) // Place is disabled -> missingGPSCount is 0
        XCTAssertEqual(viewModel.mapClusters.reduce(0) { $0 + $1.count }, 3)

        // Enable Place (Old Port 1 km) -> filters out Kyoto + no-GPS, reports missingGPSCount = 1, clusters keep pre-Place GPS dots.
        viewModel.selectSearchedPlace(coordinate: oldPort, label: "Old Port")
        XCTAssertEqual(viewModel.matchedItems.map(\.id), ["oldport-day", "oldport-night"])
        XCTAssertEqual(viewModel.missingGPSCount, 1)
        XCTAssertEqual(viewModel.mapClusters.count, 2)
        XCTAssertEqual(viewModel.mapClusters.filter(\.isInsideRadius).map(\.count), [2])
        XCTAssertEqual(viewModel.mapClusters.filter { !$0.isInsideRadius }.map(\.count), [1])

        // Enable overnight Time filter (21:00 -> 03:00) -> narrows to nightRecent.
        viewModel.timeFromMinutes = 21 * 60
        viewModel.timeThroughMinutes = 3 * 60
        viewModel.isTimeEnabled = true
        XCTAssertEqual(viewModel.matchedItems.map(\.id), ["oldport-night"])
        XCTAssertEqual(viewModel.missingGPSCount, 0) // nogps-recent is at 14:00, outside overnight window

        // Switch Date preset to Last Year and disable Time/Place -> matches lastYear item.
        viewModel.isTimeEnabled = false
        viewModel.isPlaceEnabled = false
        viewModel.applyDatePreset(.lastYear, now: now, calendar: calendar)
        XCTAssertEqual(viewModel.matchedItems.map(\.id), ["oldport-lastyear"])

        // Disabling Date (now all 3 off) resets evaluation, focus, and preview/map expansion.
        viewModel.isMapExpanded = true
        viewModel.isQuickPreviewPresented = true
        viewModel.isDateEnabled = false
        XCTAssertTrue(viewModel.matchedItems.isEmpty)
        XCTAssertNil(viewModel.focusedItemID)
        XCTAssertFalse(viewModel.isQuickPreviewPresented)
        XCTAssertFalse(viewModel.isMapExpanded)
    }

    // MARK: - 4. Exclusion, Focus, Arrow Navigation & Quick Preview

    func testExclusionFocusArrowNavigationAndQuickPreview() async {
        let now = Date()
        let items = [
            makeItem(id: "i1", date: now, width: 1600, height: 1200),
            makeItem(id: "i2", date: now, width: 1200, height: 1600),
            makeItem(id: "i3", date: now, width: 1600, height: 1200),
            makeItem(id: "i4", date: now, width: 1600, height: 1200)
        ]
        let spy = SpyPhotoLibraryService(
            isDemoMode: false,
            authorizationStatus: .authorized,
            items: items
        )
        let viewModel = AppViewModel(service: spy)
        viewModel.columnCount = 2
        viewModel.isDateEnabled = true
        await waitUntilLoaded(viewModel)

        XCTAssertEqual(viewModel.matchedItems.map(\.id), ["i1", "i2", "i3", "i4"])
        XCTAssertEqual(viewModel.focusedItemID, "i1")
        XCTAssertEqual(viewModel.finalCount, 4)

        // Toggle exclusion updates finalCount/finalItems; second click restores.
        viewModel.toggleExclusion(for: "i2")
        XCTAssertTrue(viewModel.isExcluded("i2"))
        XCTAssertEqual(viewModel.focusedItemID, "i2")
        XCTAssertEqual(viewModel.finalItems.map(\.id), ["i1", "i3", "i4"])
        XCTAssertEqual(viewModel.finalCount, 3)
        XCTAssertEqual(viewModel.excludedMatchedCount, 1)

        viewModel.toggleExclusion(for: "i3")
        XCTAssertEqual(viewModel.finalItems.map(\.id), ["i1", "i4"])
        viewModel.toggleExclusion(for: "i2")
        XCTAssertFalse(viewModel.isExcluded("i2"))
        XCTAssertEqual(viewModel.finalItems.map(\.id), ["i1", "i2", "i4"])

        viewModel.clearExclusions()
        XCTAssertTrue(viewModel.excludedIDs.isEmpty)
        XCTAssertEqual(viewModel.finalCount, 4)

        // Re-exclude i2 so we can verify arrow navigation & quick preview preserve exclusions.
        viewModel.toggleExclusion(for: "i2")
        let expectedColumns = MasonryLayout.distribute(items: viewModel.matchedItems, columnCount: 2)
        // With 2 columns and heights [0.81, 1.39, 0.81, 0.81]:
        // Col 0: i1 (h=0.81), i3 (h=1.62)
        // Col 1: i2 (h=1.39), i4 (h=2.20)
        XCTAssertEqual(expectedColumns[0].map(\.id), ["i1", "i3"])
        XCTAssertEqual(expectedColumns[1].map(\.id), ["i2", "i4"])

        // Focus starts on i2 (col 1, row 0) -> down -> i4 -> left -> i3 -> up -> i1 -> right -> i2
        viewModel.moveFocus(.down)
        XCTAssertEqual(viewModel.focusedItemID, "i4")
        viewModel.moveFocus(.left)
        XCTAssertEqual(viewModel.focusedItemID, "i3")
        viewModel.moveFocus(.up)
        XCTAssertEqual(viewModel.focusedItemID, "i1")
        viewModel.moveFocus(.right)
        XCTAssertEqual(viewModel.focusedItemID, "i2")
        XCTAssertEqual(viewModel.excludedIDs, ["i2"]) // Navigation never mutates exclusions.

        // Quick preview open, step, and close preserve exclusions.
        viewModel.moveFocus(.left) // focus on i1
        viewModel.openQuickPreviewForFocusedItem()
        XCTAssertTrue(viewModel.isQuickPreviewPresented)
        XCTAssertEqual(viewModel.quickPreviewItem?.id, "i1")

        viewModel.stepQuickPreview(offset: 1)
        XCTAssertEqual(viewModel.quickPreviewItem?.id, "i2")
        viewModel.stepQuickPreview(offset: 10)
        XCTAssertEqual(viewModel.quickPreviewItem?.id, "i4")
        viewModel.stepQuickPreview(offset: -2)
        XCTAssertEqual(viewModel.quickPreviewItem?.id, "i2")
        viewModel.stepQuickPreview(offset: -10)
        XCTAssertEqual(viewModel.quickPreviewItem?.id, "i1")

        viewModel.closeQuickPreview()
        XCTAssertFalse(viewModel.isQuickPreviewPresented)
        XCTAssertNil(viewModel.quickPreviewItem)
        XCTAssertEqual(viewModel.excludedIDs, ["i2"])
    }

    // MARK: - 5. Confirm New Album & Add to Existing

    func testCreateNewAlbumValidationCollisionAndInlineErrorPreservesSheetAndExclusions() async {
        let now = Date()
        let items = [
            makeItem(id: "a1", date: now),
            makeItem(id: "a2", date: now),
            makeItem(id: "a3", date: now)
        ]
        let existingAlbum = PhotoAlbumSummary(id: "alb-1", title: "Montreal Weekend", assetCount: 2)
        let spy = SpyPhotoLibraryService(
            isDemoMode: false,
            authorizationStatus: .authorized,
            items: items,
            albums: [existingAlbum],
            albumAssetIDs: ["alb-1": ["a1", "other"]]
        )

        let viewModel = AppViewModel(service: spy)
        viewModel.isDateEnabled = true
        await waitUntilLoaded(viewModel)
        viewModel.toggleExclusion(for: "a2")

        viewModel.openConfirmNewAlbumSheet()
        await viewModel.loadWritableAlbums()
        XCTAssertEqual(viewModel.activeSheet, .confirmNewAlbum)

        // Exact name collision check (trimmed).
        XCTAssertEqual(viewModel.exactNameCollisions(for: "  Montreal Weekend ").map(\.id), ["alb-1"])
        XCTAssertTrue(viewModel.exactNameCollisions(for: "Brand New Trip").isEmpty)

        // Whitespace-only title fails inline without calling service.createAlbum.
        let whitespaceResult = await viewModel.createNewAlbum(title: "   \n\t ")
        XCTAssertFalse(whitespaceResult)
        XCTAssertEqual(viewModel.sheetWriteError, PhotoLibraryError.emptyAlbumTitle.localizedDescription)
        XCTAssertTrue(spy.createAlbumCalls.isEmpty)
        XCTAssertEqual(viewModel.activeSheet, .confirmNewAlbum)
        XCTAssertEqual(viewModel.excludedIDs, ["a2"])

        // When service.createAlbum throws, error stays inline, sheet stays open, and excludedIDs are preserved.
        spy.setCreateAlbumError(PhotoLibraryError.writeFailed("PhotoKit write rejected"))
        let failedResult = await viewModel.createNewAlbum(title: "Summer Mint")
        XCTAssertFalse(failedResult)
        XCTAssertEqual(spy.createAlbumCalls.count, 1)
        XCTAssertEqual(spy.createAlbumCalls[0].assetIDs, ["a1", "a3"])
        XCTAssertEqual(viewModel.sheetWriteError, "PhotoKit write rejected")
        XCTAssertEqual(viewModel.activeSheet, .confirmNewAlbum)
        XCTAssertEqual(viewModel.excludedIDs, ["a2"])

        // Clearing error and succeeding closes the sheet and displays toast.
        spy.setCreateAlbumError(nil)
        let successResult = await viewModel.createNewAlbum(title: "  Summer Mint  ")
        XCTAssertTrue(successResult)
        XCTAssertNil(viewModel.activeSheet)
        XCTAssertNil(viewModel.sheetWriteError)
        let title = "Summer Mint"
        XCTAssertEqual(viewModel.statusToast?.title, L10n.text("Created “\(title)”"))
        XCTAssertEqual(viewModel.statusToast?.detail, L10n.added(2))
    }

    func testAppendSelectedItemsDuplicateSkipInlineErrorAndToast() async {
        let now = Date()
        let items = [
            makeItem(id: "a1", date: now),
            makeItem(id: "a2", date: now),
            makeItem(id: "a3", date: now)
        ]
        let targetAlbum = PhotoAlbumSummary(id: "alb-1", title: "Montreal Weekend", assetCount: 1)
        let spy = SpyPhotoLibraryService(
            isDemoMode: false,
            authorizationStatus: .authorized,
            items: items,
            albums: [targetAlbum],
            albumAssetIDs: ["alb-1": ["a1"]]
        )

        let viewModel = AppViewModel(service: spy)
        viewModel.isDateEnabled = true
        await waitUntilLoaded(viewModel)

        // Exclude a2 -> finalItems are [a1, a3]. a1 is already in targetAlbum, a3 is new.
        viewModel.toggleExclusion(for: "a2")
        viewModel.openAddToExistingSheet()
        await viewModel.loadWritableAlbums()
        XCTAssertEqual(viewModel.activeSheet, .addToExisting)

        // Error during addAssets preserves sheet and exclusions and sets sheetWriteError.
        spy.setAddAssetsError(PhotoLibraryError.writeFailed("Permission revoked"))
        let failAppend = await viewModel.appendSelectedItems(to: targetAlbum)
        XCTAssertFalse(failAppend)
        XCTAssertEqual(viewModel.sheetWriteError, "Permission revoked")
        XCTAssertEqual(viewModel.activeSheet, .addToExisting)
        XCTAssertEqual(viewModel.excludedIDs, ["a2"])

        // Succeeding append skips duplicate a1, adds a3, closes sheet, and shows toast.
        spy.setAddAssetsError(nil)
        let okAppend = await viewModel.appendSelectedItems(to: targetAlbum)
        XCTAssertTrue(okAppend)
        XCTAssertNil(viewModel.activeSheet)
        XCTAssertNil(viewModel.sheetWriteError)
        XCTAssertEqual(spy.addAssetsCalls.last?.assetIDs, ["a1", "a3"])
        XCTAssertEqual(viewModel.statusToast?.title, L10n.text("Updated “\(targetAlbum.title)”"))
        XCTAssertEqual(viewModel.statusToast?.detail, L10n.text("\(1) added · \(1) already in album skipped"))

        let storedAfterFirst = try? await spy.fetchAssetIDs(inAlbumID: targetAlbum.id)
        XCTAssertEqual(storedAfterFirst, ["a1", "a3"])

        // Second append with 100% duplicates reports clean no-op toast.
        viewModel.openAddToExistingSheet()
        let noOpAppend = await viewModel.appendSelectedItems(to: targetAlbum)
        XCTAssertTrue(noOpAppend)
        XCTAssertEqual(viewModel.statusToast?.title, L10n.text("No new items for “\(targetAlbum.title)”"))
        XCTAssertEqual(viewModel.statusToast?.detail, L10n.text("All \(2) already in album (0 added)"))
    }
}

extension AppViewModelTests {
    func testLargeLibraryLatestEvaluationWinsAndStaleSelectionCannotBeWritten() async throws {
        let now = Date()
        let items = (0..<6_000).map {
            makeItem(id: String($0), date: now, mediaKind: $0.isMultiple(of: 3) ? .video : .photo)
        }
        let spy = SpyPhotoLibraryService(authorizationStatus: .authorized, items: items)
        let model = AppViewModel(service: spy)
        model.isDateEnabled = true
        await waitUntilLoaded(model)
        try await waitForEvaluation(model)
        XCTAssertEqual(model.finalCount, items.count)
        model.toggleExclusion(for: "1")
        model.toggleExclusion(for: "3")
        model.mediaMode = .photos
        model.mediaMode = .all
        model.mediaMode = .videos
        model.columnCount = 6
        XCTAssertTrue(model.isEvaluating)
        XCTAssertFalse(model.canWriteSelection)
        let didWrite = await model.createNewAlbum(title: "Stale")
        XCTAssertFalse(didWrite)
        XCTAssertTrue(spy.createAlbumCalls.isEmpty)
        try await waitForEvaluation(model)
        XCTAssertEqual(model.matchedItems, items.filter { $0.mediaKind == .video })
        XCTAssertEqual(model.layout.columns.count, 6)
        XCTAssertEqual(model.excludedMatchedCount, 1)
        XCTAssertEqual(model.finalCount, 1_999)
        XCTAssertEqual(model.finalItems.count, model.finalCount)
        model.mediaMode = .all
        model.isDateEnabled = false
        XCTAssertFalse(model.isEvaluating)
        XCTAssertTrue(model.matchedItems.isEmpty)
        XCTAssertTrue(model.mapClusters.isEmpty)
        XCTAssertNil(model.focusedItemID)
    }

    private func waitForEvaluation(_ model: AppViewModel) async throws {
        for _ in 0..<200 where model.isEvaluating {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertFalse(model.isEvaluating)
    }

    func testCancelledMembershipCheckDoesNotPublishAnErrorOrCacheStaleIDs() async {
        let album = PhotoAlbumSummary(id: "target", title: "A", assetCount: 1)
        let spy = SpyPhotoLibraryService(authorizationStatus: .authorized, albums: [album],
                                         albumAssetIDs: [album.id: ["old"]])
        let model = AppViewModel(service: spy)
        let obsolete = Task { await model.existingAssetIDs(in: album) }
        obsolete.cancel()
        let old = await obsolete.value
        XCTAssertNil(old)
        XCTAssertNil(model.sheetWriteError)
        spy.setAlbums([album], assetIDs: [album.id: ["new"]])
        let fresh = await model.existingAssetIDs(in: album)
        XCTAssertEqual(fresh, ["new"])
    }

    func testChangesWhileFiltersOffAreDeferredAndRevokedAccessClearsResults() async throws {
        let spy = SpyPhotoLibraryService(authorizationStatus: .authorized,
                                         items: [makeItem(id: "initial", date: Date())])
        let model = AppViewModel(service: spy)
        model.isDateEnabled = true
        await waitUntilLoaded(model)
        model.isDateEnabled = false
        spy.setItems([makeItem(id: "latest", date: Date())])
        spy.triggerLibraryChange()
        for _ in 0..<100 where model.hasLoadedLibrary { await Task.yield() }
        XCTAssertEqual(spy.fetchAllMetadataCallCount, 1)
        model.isDateEnabled = true
        await waitUntilLoaded(model)
        XCTAssertEqual(model.matchedItems.map(\.id), ["latest"])
        XCTAssertEqual(spy.fetchAllMetadataCallCount, 2)
        spy.setAuthorizationStatus(.denied)
        await model.refreshAuthorizationStatus()
        XCTAssertTrue(model.allItems.isEmpty)
        XCTAssertTrue(model.matchedItems.isEmpty)
        XCTAssertFalse(model.canWriteSelection)
        XCTAssertEqual(spy.invalidatedObserverCount, 1)
    }

    func testDebouncedPinAndRadiusEditsDeferScanAndCoalesceForHalfSecond() async throws {
        let oldPort = GeoCoordinate(latitude: 45.5048, longitude: -73.5535)
        let mileEnd = GeoCoordinate(latitude: 45.5249, longitude: -73.5993)
        let kyoto = GeoCoordinate(latitude: 35.0116, longitude: 135.7681)
        let now = Date()

        let spy = SpyPhotoLibraryService(
            authorizationStatus: .authorized,
            items: [
                makeItem(id: "oldport", date: now, coordinate: oldPort),
                makeItem(id: "mileend", date: now, coordinate: mileEnd),
                makeItem(id: "kyoto", date: now, coordinate: kyoto)
            ]
        )

        let model = AppViewModel(service: spy)
        model.selectSearchedPlace(coordinate: oldPort, label: "Old Port")
        await waitUntilLoaded(model)
        XCTAssertEqual(model.matchedItems.map(\.id), ["oldport"])
        let zoomBefore = model.mapCameraZoomTrigger

        // Continuous preview while dragging/growing must update pin & radius immediately
        // without changing criteria or rescanning matchedItems.
        model.previewPlacePin(at: mileEnd)
        model.previewRadius(350)
        XCTAssertTrue(model.isAdjustingPlace)
        XCTAssertFalse(model.canWriteSelection)
        XCTAssertEqual(model.placeCenter, mileEnd)
        XCTAssertEqual(model.placeRadiusMeters, 350, accuracy: 0.01)
        XCTAssertEqual(model.criteria.placeFilter.center, oldPort)
        XCTAssertEqual(model.matchedItems.map(\.id), ["oldport"])

        // Release schedules a 0.5s commit; a new move within that window coalesces and resets the timer.
        model.finishMapEdit()
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertTrue(model.isAdjustingPlace)
        XCTAssertEqual(model.matchedItems.map(\.id), ["oldport"])

        model.movePlacePin(to: kyoto)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertTrue(model.isAdjustingPlace)
        XCTAssertEqual(model.matchedItems.map(\.id), ["oldport"])

        // After 0.5s of quiet from the latest edit, criteria commits without changing camera zoom.
        for _ in 0..<80 where model.isAdjustingPlace {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertFalse(model.isAdjustingPlace)
        XCTAssertEqual(model.criteria.placeFilter.center, kyoto)
        XCTAssertEqual(model.criteria.placeFilter.radiusMeters, 350, accuracy: 0.01)
        XCTAssertEqual(model.matchedItems.map(\.id), ["kyoto"])
        XCTAssertTrue(model.canWriteSelection)
        XCTAssertEqual(model.mapCameraZoomTrigger, zoomBefore)
    }

    func testMapViewportCullingAndAntimeridianWrap() {
        let montreal = GeoCoordinate(latitude: 45.5048, longitude: -73.5535)
        let nearby = GeoCoordinate(latitude: 45.5080, longitude: -73.5580)
        let kyoto = GeoCoordinate(latitude: 35.0116, longitude: 135.7681)

        let viewport = MapViewport(
            MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: montreal.latitude, longitude: montreal.longitude),
                span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
            )
        )
        XCTAssertTrue(viewport.contains(montreal))
        XCTAssertTrue(viewport.contains(nearby))
        XCTAssertFalse(viewport.contains(kyoto))

        let tinyShift = MapViewport(
            MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: montreal.latitude + 0.001, longitude: montreal.longitude),
                span: MKCoordinateSpan(latitudeDelta: 0.02, longitudeDelta: 0.02)
            )
        )
        XCTAssertFalse(viewport.needsUpdate(for: tinyShift))

        let zoomed = MapViewport(
            MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: montreal.latitude, longitude: montreal.longitude),
                span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
            )
        )
        XCTAssertTrue(viewport.needsUpdate(for: zoomed))

        // Antimeridian longitude wrap check (+179.9 and -179.9 are 0.2 deg apart).
        let dateline = MapViewport(
            MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 0, longitude: 179.9),
                span: MKCoordinateSpan(latitudeDelta: 1.0, longitudeDelta: 1.0)
            )
        )
        XCTAssertTrue(dateline.contains(GeoCoordinate(latitude: 0, longitude: -179.9)))
        XCTAssertFalse(dateline.contains(GeoCoordinate(latitude: 0, longitude: 0)))
    }

    func testDefaultsUseLast30DaysAnd250MeterRadius() {
        let now = Date()
        let calendar = Calendar.current
        let expectedRange = DateFilter.preset(.last30Days, now: now, calendar: calendar)

        let freshCriteria = FilterCriteria()
        XCTAssertEqual(freshCriteria.placeFilter.radiusMeters, 250.0, accuracy: 0.001)
        XCTAssertEqual(
            calendar.startOfDay(for: freshCriteria.dateFilter.from),
            calendar.startOfDay(for: expectedRange.from)
        )
        XCTAssertEqual(
            calendar.startOfDay(for: freshCriteria.dateFilter.through),
            calendar.startOfDay(for: expectedRange.through)
        )

        let spy = SpyPhotoLibraryService(authorizationStatus: .notDetermined)
        let model = AppViewModel(service: spy)
        XCTAssertEqual(model.placeRadiusMeters, 250.0, accuracy: 0.001)
        XCTAssertEqual(
            calendar.startOfDay(for: model.dateFrom),
            calendar.startOfDay(for: expectedRange.from)
        )
        XCTAssertEqual(
            calendar.startOfDay(for: model.dateThrough),
            calendar.startOfDay(for: expectedRange.through)
        )
        XCTAssertFalse(model.hasActivePrimaryFilter)
    }

    func testCrossSessionPersistenceRestoresDatePlaceTimeAndFlushesPendingDraft() async throws {
        let suiteName = "com.balzana.AlbumMint.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = UserDefaultsAppStateStore(defaults: defaults)

        let calendar = Calendar.current
        let customFrom = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 2, day: 10)))
        let customThrough = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 8, day: 20)))
        let gym = GeoCoordinate(latitude: 45.5318, longitude: -73.5966)
        let nudgedGym = GeoCoordinate(latitude: 45.5325, longitude: -73.5950)

        let spy1 = SpyPhotoLibraryService(
            authorizationStatus: .authorized,
            items: [makeItem(id: "gym1", date: customFrom, coordinate: nudgedGym)]
        )
        let session1 = AppViewModel(service: spy1, stateStore: store, appVersion: "1.0.0")
        session1.isDateEnabled = true
        session1.dateFrom = customFrom
        session1.dateThrough = customThrough
        session1.selectSearchedPlace(coordinate: gym, label: "My Gym")
        session1.applyPlaceRadiusPreset(100)
        session1.isTimeEnabled = true
        session1.timeFromMinutes = 6 * 60 + 30
        session1.timeThroughMinutes = 9 * 60
        session1.hideScreenshots = true
        session1.mediaMode = .photos
        session1.columnCount = 3

        // Simulate quitting during a 0.5s pin-drag debounce window.
        session1.previewPlacePin(at: nudgedGym)
        session1.previewRadius(180)
        session1.flushPendingState()

        // Session 2: authorized returning user restores exact configuration and auto-loads.
        let spy2 = SpyPhotoLibraryService(
            authorizationStatus: .authorized,
            items: [makeItem(id: "gym1", date: customFrom, coordinate: nudgedGym)]
        )
        let session2 = AppViewModel(service: spy2, stateStore: store, appVersion: "1.0.0")
        XCTAssertTrue(session2.isDateEnabled)
        XCTAssertEqual(session2.dateFrom, customFrom)
        XCTAssertEqual(session2.dateThrough, customThrough)
        XCTAssertTrue(session2.isPlaceEnabled)
        XCTAssertEqual(session2.placeCenter, nudgedGym)
        XCTAssertEqual(session2.placeRadiusMeters, 180, accuracy: 0.01)
        XCTAssertEqual(session2.selectedPlaceLabel, L10n.text("Dropped pin"))
        XCTAssertTrue(session2.isTimeEnabled)
        XCTAssertEqual(session2.timeFromMinutes, 6 * 60 + 30)
        XCTAssertEqual(session2.timeThroughMinutes, 9 * 60)
        XCTAssertTrue(session2.hideScreenshots)
        XCTAssertEqual(session2.mediaMode, .photos)
        XCTAssertEqual(session2.columnCount, 3)

        await waitUntilLoaded(session2)
        XCTAssertEqual(spy2.fetchAllMetadataCallCount, 1)

        // Restoring with .notDetermined must NOT fire an automatic TCC prompt on launch.
        let spyNotDetermined = SpyPhotoLibraryService(authorizationStatus: .notDetermined)
        let session3 = AppViewModel(service: spyNotDetermined, stateStore: store, appVersion: "1.0.0")
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertTrue(session3.hasActivePrimaryFilter)
        XCTAssertTrue(session3.needsPhotosPermissionPrompt)
        XCTAssertEqual(spyNotDetermined.requestAuthorizationCallCount, 0)
        XCTAssertEqual(spyNotDetermined.fetchAllMetadataCallCount, 0)
    }

    func testWelcomeModalShowsUntilDismissedForCurrentVersionAndReturnsOnNextVersion() {
        let store = InMemoryAppStateStore()
        let spy = SpyPhotoLibraryService(authorizationStatus: .notDetermined)

        // Launch 1 on 1.0.0: Welcome sheet is shown automatically.
        let launch1 = AppViewModel(service: spy, stateStore: store, appVersion: "1.0.0")
        XCTAssertEqual(launch1.activeSheet, .welcome)
        XCTAssertFalse(launch1.isWelcomeDismissedForCurrentVersion)

        // Dismiss WITHOUT checking "don't show again": closes sheet, but returns next launch.
        launch1.dismissWelcome(dontShowAgainForVersion: false)
        XCTAssertNil(launch1.activeSheet)
        XCTAssertNil(store.dismissedWelcomeVersion())

        // Launch 2 on 1.0.0: Welcome sheet appears again.
        let launch2 = AppViewModel(service: spy, stateStore: store, appVersion: "1.0.0")
        XCTAssertEqual(launch2.activeSheet, .welcome)

        // Dismiss WITH "don't show again for this version": persists "1.0.0".
        launch2.dismissWelcome(dontShowAgainForVersion: true)
        XCTAssertNil(launch2.activeSheet)
        XCTAssertEqual(store.dismissedWelcomeVersion(), "1.0.0")
        XCTAssertTrue(launch2.isWelcomeDismissedForCurrentVersion)

        // Launch 3 on 1.0.0: Welcome sheet stays suppressed.
        let launch3 = AppViewModel(service: spy, stateStore: store, appVersion: "1.0.0")
        XCTAssertNil(launch3.activeSheet)

        // Reopening from Help and unchecking re-enables it for 1.0.0.
        launch3.openWelcomeSheet()
        XCTAssertEqual(launch3.activeSheet, .welcome)
        launch3.dismissWelcome(dontShowAgainForVersion: false)
        XCTAssertNil(store.dismissedWelcomeVersion())

        // Re-dismiss for 1.0.0, then upgrade to 1.1.0: Welcome sheet returns automatically.
        launch3.dismissWelcome(dontShowAgainForVersion: true)
        let upgraded = AppViewModel(service: spy, stateStore: store, appVersion: "1.1.0")
        XCTAssertEqual(upgraded.activeSheet, .welcome)
        XCTAssertFalse(upgraded.isWelcomeDismissedForCurrentVersion)
    }

    func testPersistedAppStateSanitizesInvalidValuesOnRestore() {
        let later = Date(timeIntervalSince1970: 2_000_000)
        let earlier = Date(timeIntervalSince1970: 1_000_000)
        let corrupt = PersistedAppState(
            isDateEnabled: true,
            dateFrom: later,
            dateThrough: earlier,
            isPlaceEnabled: true,
            placeCenter: GeoCoordinate(latitude: 999, longitude: .nan),
            placeRadiusMeters: .infinity,
            selectedPlaceLabel: "Corrupt",
            isTimeEnabled: true,
            timeFromMinutes: -40,
            timeThroughMinutes: 5000,
            hideScreenshots: false,
            mediaModeRawValue: "InvalidMode",
            columnCount: 99
        )

        let restored = corrupt.restoredCriteria()
        XCTAssertEqual(restored.dateFilter.from, earlier)
        XCTAssertEqual(restored.dateFilter.through, later)
        XCTAssertEqual(restored.placeFilter.center, PlaceFilter.defaultCenter)
        XCTAssertEqual(restored.placeFilter.radiusMeters, PlaceFilter.defaultRadiusMeters, accuracy: 0.001)
        XCTAssertEqual(restored.timeFilter.fromMinutes, 0)
        XCTAssertEqual(restored.timeFilter.throughMinutes, 1439)
        XCTAssertEqual(restored.mediaMode, .all)
        XCTAssertEqual(corrupt.clampedColumnCount, 6)
    }

    func testHelpSheetAndAboutCreditsContent() {
        let spy = SpyPhotoLibraryService(authorizationStatus: .notDetermined)
        let model = AppViewModel(service: spy)
        XCTAssertNil(model.activeSheet)

        model.openHelpSheet()
        XCTAssertEqual(model.activeSheet, .help)

        model.openWelcomeSheet()
        XCTAssertEqual(model.activeSheet, .welcome)

        model.dismissSheet()
        XCTAssertNil(model.activeSheet)

        let credits = AlbumMintAbout.makeCredits().string
        XCTAssertTrue(credits.contains("Designed by Bruno Dala Rosa"))
        XCTAssertTrue(credits.contains("Proudly OpenSource"))
    }

    func testDemoPreviewLaunchFlagsConfigureExpectedScreens() async {
        let gridModel = AppViewModel(arguments: ["AlbumMint", "--demo", "--demo-grid"])
        await waitUntilLoaded(gridModel)
        // Allow post-load exclusion task to settle.
        for _ in 0..<20 where gridModel.excludedIDs.isEmpty {
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(gridModel.criteria.isDateEnabled)
        XCTAssertTrue(gridModel.criteria.isPlaceEnabled)
        XCTAssertFalse(gridModel.isMapExpanded)
        XCTAssertNil(gridModel.activeSheet)
        XCTAssertGreaterThan(gridModel.matchedItems.count, 5)
        XCTAssertEqual(gridModel.excludedIDs.count, 1)

        let mapModel = AppViewModel(arguments: ["AlbumMint", "--demo", "--demo-map"])
        await waitUntilLoaded(mapModel)
        XCTAssertTrue(mapModel.isMapExpanded)
        XCTAssertNil(mapModel.activeSheet)
        XCTAssertEqual(mapModel.criteria.placeFilter.radiusMeters, 1000, accuracy: 0.001)

        let confirmModel = AppViewModel(arguments: ["AlbumMint", "--demo", "--demo-confirm"])
        await waitUntilLoaded(confirmModel)
        for _ in 0..<20 where confirmModel.activeSheet != .confirmNewAlbum {
            try? await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(confirmModel.activeSheet, .confirmNewAlbum)
        XCTAssertFalse(confirmModel.isMapExpanded)
    }
}
