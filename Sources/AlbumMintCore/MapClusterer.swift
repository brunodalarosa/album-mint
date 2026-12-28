import Foundation

public struct MapCluster: Identifiable, Equatable, Sendable {
    public let id: String
    public let coordinate: GeoCoordinate
    public let count: Int
    public let isInsideRadius: Bool

    public init(id: String, coordinate: GeoCoordinate, count: Int, isInsideRadius: Bool) {
        self.id = id
        self.coordinate = coordinate
        self.count = count
        self.isInsideRadius = isInsideRadius
    }
}

public enum MapClusterer {
    private struct BucketKey: Hashable {
        let latIndex: Int
        let lonIndex: Int
    }

    public static func cluster(
        items: [PhotoItem],
        placeFilter: PlaceFilter?,
        spanDegrees: Double
    ) -> [MapCluster] {
        let cellSize = max(spanDegrees / 22.0, 0.0005)
        var buckets: [BucketKey: [GeoCoordinate]] = [:]

        for item in items {
            guard let coord = item.coordinate else { continue }
            let latIndex = Int(floor(coord.latitude / cellSize))
            let lonIndex = Int(floor(coord.longitude / cellSize))
            buckets[BucketKey(latIndex: latIndex, lonIndex: lonIndex), default: []].append(coord)
        }

        var clusters: [MapCluster] = []
        clusters.reserveCapacity(buckets.count)

        for (key, coords) in buckets {
            let count = coords.count
            let sumLat = coords.reduce(0.0) { $0 + $1.latitude }
            let sumLon = coords.reduce(0.0) { $0 + $1.longitude }
            let centroid = GeoCoordinate(
                latitude: sumLat / Double(count),
                longitude: sumLon / Double(count)
            )
            let inside = placeFilter.map { filter in
                coords.contains(where: { filter.matches($0) })
            } ?? true

            let id = "\(key.latIndex):\(key.lonIndex)"
            clusters.append(
                MapCluster(
                    id: id,
                    coordinate: centroid,
                    count: count,
                    isInsideRadius: inside
                )
            )
        }

        clusters.sort { $0.id < $1.id }
        return clusters
    }
}
