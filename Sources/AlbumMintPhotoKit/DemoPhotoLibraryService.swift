import AlbumMintCore
import AppKit
import Foundation

public final class DemoPhotoLibraryService: PhotoLibraryService, @unchecked Sendable {
    private struct DemoRecord: Sendable {
        let item: PhotoItem
        let theme: DemoMediaGenerator.SceneTheme
    }

    private struct DemoAlbumRecord: Sendable {
        let id: String
        var title: String
        var assetIDs: [String]
    }

    private actor AlbumStore {
        private var albums: [DemoAlbumRecord]

        init(initialAlbums: [DemoAlbumRecord]) {
            self.albums = initialAlbums
        }

        func summaries() -> [PhotoAlbumSummary] {
            albums.map {
                PhotoAlbumSummary(id: $0.id, title: $0.title, assetCount: $0.assetIDs.count)
            }
            .sorted {
                $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        }

        func assetIDs(inAlbumID albumID: String) throws -> Set<String> {
            guard let record = albums.first(where: { $0.id == albumID }) else {
                throw PhotoLibraryError.albumNotFound(albumID)
            }
            return Set(record.assetIDs)
        }

        func createAlbum(title: String, validIDs: [String]) -> AlbumWriteOutcome {
            let newRecord = DemoAlbumRecord(
                id: "demo-album-\(UUID().uuidString)",
                title: title,
                assetIDs: validIDs
            )
            albums.append(newRecord)
            return AlbumWriteOutcome(
                albumTitle: title,
                addedCount: validIDs.count,
                skippedDuplicateCount: 0,
                createdNewAlbum: true
            )
        }

        func addAssets(
            assetIDs: [String],
            toAlbum album: PhotoAlbumSummary,
            validRecordIDs: Set<String>
        ) throws -> AlbumWriteOutcome {
            guard let index = albums.firstIndex(where: { $0.id == album.id }) else {
                throw PhotoLibraryError.albumNotFound(album.title)
            }

            let existing = Set(albums[index].assetIDs)
            let plan = AlbumWritePlanner.planAppend(
                selectedIDs: assetIDs,
                to: album,
                existingAlbumAssetIDs: existing
            )

            let title = albums[index].title
            if plan.assetIDsToAdd.isEmpty {
                return AlbumWriteOutcome(
                    albumTitle: title,
                    addedCount: 0,
                    skippedDuplicateCount: plan.skippedDuplicateCount,
                    createdNewAlbum: false
                )
            }

            let validAdditions = plan.assetIDsToAdd.filter { validRecordIDs.contains($0) }
            albums[index].assetIDs.append(contentsOf: validAdditions)

            return AlbumWriteOutcome(
                albumTitle: title,
                addedCount: validAdditions.count,
                skippedDuplicateCount: plan.skippedDuplicateCount,
                createdNewAlbum: false
            )
        }
    }

    public let isDemoMode: Bool = true

    private let records: [DemoRecord]
    private let recordsByID: [String: DemoRecord]
    private let orientationIndexByID: [String: Int]
    private let validIDs: Set<String>
    private let albumStore: AlbumStore
    private let customPortraitURLs: [URL]
    private let customLandscapeURLs: [URL]

    public init(
        now: Date = Date(),
        calendar: Calendar = .current,
        customPhotosDirectory: URL? = nil
    ) {
        let built = Self.buildSyntheticLibrary(now: now, calendar: calendar)
        self.records = built
        self.recordsByID = Dictionary(uniqueKeysWithValues: built.map { ($0.item.id, $0) })
        var portraitCounter = 0
        var landscapeCounter = 0
        var orientMap: [String: Int] = [:]
        for record in built where !record.item.isScreenshot {
            if record.item.pixelHeight >= record.item.pixelWidth {
                orientMap[record.item.id] = portraitCounter
                portraitCounter += 1
            } else {
                orientMap[record.item.id] = landscapeCounter
                landscapeCounter += 1
            }
        }
        self.orientationIndexByID = orientMap
        self.validIDs = Set(built.map(\.item.id))

        let custom = Self.loadCustomPhotoURLs(from: customPhotosDirectory)
        self.customPortraitURLs = custom.portrait
        self.customLandscapeURLs = custom.landscape

        let firstOldPortIDs = built.prefix(6).map(\.item.id)
        let summerOverlapIDs = Array(built.dropFirst(3).prefix(3).map(\.item.id))
            + built.filter { $0.theme == .mountRoyal || $0.theme == .kyoto }.prefix(3).map(\.item.id)

        self.albumStore = AlbumStore(initialAlbums: [
            DemoAlbumRecord(
                id: "demo-album-montreal-weekend",
                title: L10n.text("Montreal Weekend"),
                assetIDs: firstOldPortIDs
            ),
            DemoAlbumRecord(
                id: "demo-album-best-of-summer",
                title: L10n.text("Best of Summer"),
                assetIDs: summerOverlapIDs
            )
        ])
    }

    public func authorizationStatus() -> PhotoLibraryAuthorizationStatus {
        .authorized
    }

    public func requestAuthorizationIfNeeded() async -> PhotoLibraryAuthorizationStatus {
        .authorized
    }

    public func fetchAllMetadataItems() async throws -> [PhotoItem] {
        records.map(\.item)
    }

    public func fetchUserAlbums() async throws -> [PhotoAlbumSummary] {
        await albumStore.summaries()
    }

    public func fetchAssetIDs(inAlbumID albumID: String) async throws -> Set<String> {
        try await albumStore.assetIDs(inAlbumID: albumID)
    }

    public func loadThumbnail(for itemID: String, targetSize: CGSize) async -> NSImage? {
        guard let record = recordsByID[itemID] else { return nil }
        if !record.item.isScreenshot, let customURL = customPhotoURL(for: record.item) {
            return await Task.detached(priority: .userInitiated) {
                NSImage(contentsOf: customURL)
            }.value
        }
        let clampedSize = CGSize(
            width: min(max(targetSize.width, 140), 520),
            height: min(max(targetSize.height, 140), 520)
        )
        return await Task.detached(priority: .userInitiated) {
            DemoMediaGenerator.renderImage(
                item: record.item,
                theme: record.theme,
                targetSize: clampedSize
            )
        }.value
    }

    private func customPhotoURL(for item: PhotoItem) -> URL? {
        let index = orientationIndexByID[item.id] ?? 0
        let isPortrait = item.pixelHeight >= item.pixelWidth
        let pool = isPortrait
            ? (customPortraitURLs.isEmpty ? customLandscapeURLs : customPortraitURLs)
            : (customLandscapeURLs.isEmpty ? customPortraitURLs : customLandscapeURLs)
        guard !pool.isEmpty else { return nil }
        return pool[index % pool.count]
    }

    private static func loadCustomPhotoURLs(from directory: URL?) -> (portrait: [URL], landscape: [URL]) {
        guard let directory else { return ([], []) }
        let allowed = Set(["jpg", "jpeg", "png", "heic", "webp"])
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return ([], [])
        }
        var portrait: [URL] = []
        var landscape: [URL] = []
        for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard allowed.contains(url.pathExtension.lowercased()),
                  let image = NSImage(contentsOf: url) else { continue }
            let size = image.size
            if size.height >= size.width {
                portrait.append(url)
            } else {
                landscape.append(url)
            }
        }
        return (portrait, landscape)
    }

    public func loadQuickPreview(for item: PhotoItem) async -> PhotoPreviewContent? {
        let theme = recordsByID[item.id]?.theme ?? .studio
        if item.mediaKind == .video {
            guard let playerItem = await DemoMediaGenerator.loadVideoPlayerItem(item: item, theme: theme) else {
                return nil
            }
            return .playerItem(playerItem)
        } else {
            let previewSize = CGSize(
                width: min(max(CGFloat(item.pixelWidth), 900), 1400),
                height: min(max(CGFloat(item.pixelHeight), 900), 1400)
            )
            let image = await Task.detached(priority: .userInitiated) {
                DemoMediaGenerator.renderImage(
                    item: item,
                    theme: theme,
                    targetSize: previewSize
                )
            }.value
            return .image(image)
        }
    }

    public func createAlbum(title: String, assetIDs: [String]) async throws -> AlbumWriteOutcome {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw PhotoLibraryError.emptyAlbumTitle
        }

        var seen: Set<String> = []
        var uniqueIDs: [String] = []
        for id in assetIDs where !seen.contains(id) {
            if recordsByID[id] != nil {
                seen.insert(id)
                uniqueIDs.append(id)
            }
        }

        return await albumStore.createAlbum(title: trimmed, validIDs: uniqueIDs)
    }

    public func addAssets(assetIDs: [String], toAlbum album: PhotoAlbumSummary) async throws -> AlbumWriteOutcome {
        try await albumStore.addAssets(assetIDs: assetIDs, toAlbum: album, validRecordIDs: validIDs)
    }

    public func observeLibraryChanges(_ handler: @escaping @Sendable () -> Void) -> LibraryObservationToken? {
        nil
    }

    // MARK: - Synthetic Library Builder (~72 deterministic items)

    private enum DateBucket {
        case last30Days(daysAgo: Int)
        case thisYearEarlier(fraction: Double)
        case lastYear(month: Int, day: Int)
    }

    private static func buildSyntheticLibrary(now: Date, calendar: Calendar) -> [DemoRecord] {
        let currentYear = calendar.component(.year, from: now)
        let todayStart = calendar.startOfDay(for: now)
        let jan1ThisYear = calendar.date(from: DateComponents(year: currentYear, month: 1, day: 1)) ?? todayStart
        let thirtyDaysAgo = calendar.date(byAdding: .day, value: -29, to: todayStart) ?? todayStart
        let earlierWindowEnd = max(jan1ThisYear, calendar.date(byAdding: .day, value: -1, to: thirtyDaysAgo) ?? jan1ThisYear)
        let earlierWindowSeconds = max(earlierWindowEnd.timeIntervalSince(jan1ThisYear), 0)

        func makeDate(_ bucket: DateBucket, hour: Int, minute: Int) -> Date {
            let baseDay: Date
            switch bucket {
            case .last30Days(let daysAgo):
                baseDay = calendar.date(byAdding: .day, value: -daysAgo, to: todayStart) ?? todayStart
            case .thisYearEarlier(let fraction):
                let clamped = min(max(fraction, 0.0), 1.0)
                let raw = jan1ThisYear.addingTimeInterval(earlierWindowSeconds * clamped)
                baseDay = calendar.startOfDay(for: raw)
            case .lastYear(let month, let day):
                baseDay = calendar.date(from: DateComponents(year: currentYear - 1, month: month, day: day)) ?? todayStart
            }
            var comps = calendar.dateComponents([.year, .month, .day], from: baseDay)
            comps.hour = hour
            comps.minute = minute
            comps.second = 0
            return calendar.date(from: comps) ?? baseDay
        }

        let oldPortCenter = GeoCoordinate(latitude: 45.5048, longitude: -73.5535)
        let mountRoyalCenter = GeoCoordinate(latitude: 45.5042, longitude: -73.5874)
        let mileEndCenter = GeoCoordinate(latitude: 45.5249, longitude: -73.5993)
        let kyotoCenter = GeoCoordinate(latitude: 35.0116, longitude: 135.7681)

        func offsetCoordinate(_ base: GeoCoordinate, latMeters: Double, lonMeters: Double) -> GeoCoordinate {
            let dLat = latMeters / 111_320.0
            let dLon = lonMeters / (111_320.0 * max(cos(base.latitude * .pi / 180.0), 0.2))
            return GeoCoordinate(latitude: base.latitude + dLat, longitude: base.longitude + dLon)
        }

        let daytimeSlots: [(Int, Int)] = [
            (9, 15), (10, 45), (12, 20), (14, 10), (16, 35), (18, 5)
        ]
        let overnightSlots: [(Int, Int)] = [
            (21, 30), (23, 45), (1, 15), (2, 40)
        ]
        let aspectVariants: [(Int, Int)] = [
            (4032, 3024), // 4:3 landscape
            (3024, 4032), // 3:4 portrait
            (1920, 1080), // 16:9 landscape
            (1080, 1920), // 9:16 portrait
            (2400, 2400), // 1:1 square
            (2560, 1280)  // 2:1 wide
        ]

        var specs: [(
            id: String,
            theme: DemoMediaGenerator.SceneTheme,
            center: GeoCoordinate?,
            latM: Double,
            lonM: Double,
            bucket: DateBucket,
            hour: Int,
            minute: Int,
            kind: MediaKind,
            isScreenshot: Bool,
            size: (Int, Int),
            duration: TimeInterval
        )] = []

        // 1. Montreal Old Port — 24 items (includes 2 videos, 2 screenshots, overnight + daytime)
        for i in 0..<24 {
            let bucket: DateBucket
            if i < 10 {
                bucket = .last30Days(daysAgo: (i * 2) + 1)
            } else if i < 17 {
                bucket = .thisYearEarlier(fraction: Double(i - 9) / 8.0)
            } else {
                bucket = .lastYear(month: ((i - 17) * 2) % 12 + 1, day: 10 + (i % 15))
            }

            let isNight = (i % 4 == 3)
            let time = isNight ? overnightSlots[i % overnightSlots.count] : daytimeSlots[i % daytimeSlots.count]
            let isVideo = (i == 4 || i == 19)
            let isScreenshot = (!isVideo && (i == 7 || i == 14))
            let size = isScreenshot ? (1179, 2556) : (isVideo ? (1920, 1080) : aspectVariants[i % aspectVariants.count])
            let duration: TimeInterval = isVideo ? (i == 4 ? 7.0 : 14.0) : 0
            let angle = Double(i) * 0.65
            let distance = 45.0 + Double((i * 37) % 780)

            specs.append((
                id: String(format: "demo-%03d-oldport", specs.count + 1),
                theme: .oldPort,
                center: oldPortCenter,
                latM: cos(angle) * distance,
                lonM: sin(angle) * distance,
                bucket: bucket,
                hour: time.0,
                minute: time.1,
                kind: isVideo ? .video : .photo,
                isScreenshot: isScreenshot,
                size: size,
                duration: duration
            ))
        }

        // 2. Montreal Mount Royal — 16 items (includes 2 videos, 2 screenshots, overnight + daytime)
        for i in 0..<16 {
            let bucket: DateBucket
            if i < 6 {
                bucket = .last30Days(daysAgo: (i * 4) + 2)
            } else if i < 11 {
                bucket = .thisYearEarlier(fraction: Double(i - 5) / 6.0)
            } else {
                bucket = .lastYear(month: 4 + (i - 11), day: 6 + i)
            }

            let isNight = (i % 4 == 2)
            let time = isNight ? overnightSlots[i % overnightSlots.count] : daytimeSlots[(i + 1) % daytimeSlots.count]
            let isVideo = (i == 3 || i == 12)
            let isScreenshot = (!isVideo && (i == 5 || i == 10))
            let size = isScreenshot ? (1440, 900) : (isVideo ? (1080, 1920) : aspectVariants[(i + 1) % aspectVariants.count])
            let duration: TimeInterval = isVideo ? (i == 3 ? 5.0 : 11.0) : 0
            let angle = Double(i) * 0.85
            let distance = 55.0 + Double((i * 49) % 700)

            specs.append((
                id: String(format: "demo-%03d-mountroyal", specs.count + 1),
                theme: .mountRoyal,
                center: mountRoyalCenter,
                latM: cos(angle) * distance,
                lonM: sin(angle) * distance,
                bucket: bucket,
                hour: time.0,
                minute: time.1,
                kind: isVideo ? .video : .photo,
                isScreenshot: isScreenshot,
                size: size,
                duration: duration
            ))
        }

        // 3. Montreal Mile End — 12 items (includes 1 video, 2 screenshots, overnight + daytime)
        for i in 0..<12 {
            let bucket: DateBucket
            if i < 4 {
                bucket = .last30Days(daysAgo: (i * 6) + 3)
            } else if i < 8 {
                bucket = .thisYearEarlier(fraction: Double(i - 3) / 5.0)
            } else {
                bucket = .lastYear(month: 2 + (i - 8) * 2, day: 14)
            }

            let isNight = (i % 3 == 2)
            let time = isNight ? overnightSlots[(i + 1) % overnightSlots.count] : daytimeSlots[(i + 2) % daytimeSlots.count]
            let isVideo = (i == 6)
            let isScreenshot = (!isVideo && (i == 2 || i == 9))
            let size = isScreenshot ? (1179, 2556) : (isVideo ? (1920, 1080) : aspectVariants[(i + 2) % aspectVariants.count])
            let duration: TimeInterval = isVideo ? 9.0 : 0
            let angle = Double(i) * 1.1
            let distance = 40.0 + Double((i * 61) % 660)

            specs.append((
                id: String(format: "demo-%03d-mileend", specs.count + 1),
                theme: .mileEnd,
                center: mileEndCenter,
                latM: cos(angle) * distance,
                lonM: sin(angle) * distance,
                bucket: bucket,
                hour: time.0,
                minute: time.1,
                kind: isVideo ? .video : .photo,
                isScreenshot: isScreenshot,
                size: size,
                duration: duration
            ))
        }

        // 4. Kyoto — 12 items (includes 1 video, 1 screenshot, overnight + daytime)
        for i in 0..<12 {
            let bucket: DateBucket
            if i < 3 {
                bucket = .last30Days(daysAgo: (i * 7) + 5)
            } else if i < 7 {
                bucket = .thisYearEarlier(fraction: Double(i - 2) / 5.0)
            } else {
                bucket = .lastYear(month: 3 + (i - 7) * 2, day: 19)
            }

            let isNight = (i % 3 == 1)
            let time = isNight ? overnightSlots[(i + 2) % overnightSlots.count] : daytimeSlots[(i + 3) % daytimeSlots.count]
            let isVideo = (i == 8)
            let isScreenshot = (!isVideo && i == 4)
            let size = isScreenshot ? (1440, 900) : (isVideo ? (1920, 1080) : aspectVariants[(i + 3) % aspectVariants.count])
            let duration: TimeInterval = isVideo ? 18.0 : 0
            let angle = Double(i) * 0.95
            let distance = 60.0 + Double((i * 71) % 850)

            specs.append((
                id: String(format: "demo-%03d-kyoto", specs.count + 1),
                theme: .kyoto,
                center: kyotoCenter,
                latM: cos(angle) * distance,
                lonM: sin(angle) * distance,
                bucket: bucket,
                hour: time.0,
                minute: time.1,
                kind: isVideo ? .video : .photo,
                isScreenshot: isScreenshot,
                size: size,
                duration: duration
            ))
        }

        // 5. Missing GPS (`coordinate == nil`) — 8 items (includes 1 screenshot, overnight + daytime)
        for i in 0..<8 {
            let bucket: DateBucket
            if i < 4 {
                bucket = .last30Days(daysAgo: (i * 5) + 4)
            } else if i < 6 {
                bucket = .thisYearEarlier(fraction: Double(i - 3) / 3.0)
            } else {
                bucket = .lastYear(month: 7 + (i - 6) * 3, day: 22)
            }

            let isNight = (i % 2 == 1)
            let time = isNight ? overnightSlots[i % overnightSlots.count] : daytimeSlots[i % daytimeSlots.count]
            let isScreenshot = (i == 1)
            let size = isScreenshot ? (1179, 2556) : aspectVariants[(i + 4) % aspectVariants.count]

            specs.append((
                id: String(format: "demo-%03d-nogps", specs.count + 1),
                theme: .studio,
                center: nil,
                latM: 0,
                lonM: 0,
                bucket: bucket,
                hour: time.0,
                minute: time.1,
                kind: .photo,
                isScreenshot: isScreenshot,
                size: size,
                duration: 0
            ))
        }

        return specs.map { spec in
            let date = makeDate(spec.bucket, hour: spec.hour, minute: spec.minute)
            let coord = spec.center.map { offsetCoordinate($0, latMeters: spec.latM, lonMeters: spec.lonM) }
            let item = PhotoItem(
                id: spec.id,
                creationDate: date,
                coordinate: coord,
                mediaKind: spec.kind,
                isScreenshot: spec.isScreenshot,
                pixelWidth: spec.size.0,
                pixelHeight: spec.size.1,
                durationSeconds: spec.duration
            )
            return DemoRecord(item: item, theme: spec.theme)
        }
    }
}
