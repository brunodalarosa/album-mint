// Run with scripts/benchmark.zsh. No PhotoKit access or app launch.
import Foundation

@main
enum Benchmark {
    static func main() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto")!
        let now = Date(timeIntervalSince1970: 1_766_966_400)
        let items = (0..<100_000).map { index -> PhotoItem in
            let coord = GeoCoordinate(latitude: 45.5 + Double(index % 311) / 10_000,
                                      longitude: -73.55 - Double(index % 503) / 10_000)
            return PhotoItem(id: "photo-\(index)", creationDate: now.addingTimeInterval(-Double(index * 300)),
                             coordinate: index.isMultiple(of: 10) ? nil : coord,
                             mediaKind: index.isMultiple(of: 7) ? .video : .photo)
        }
        var criteria = FilterCriteria(isDateEnabled: true,
            dateFilter: .preset(.thisYear, now: now, calendar: calendar))
        measure("Date") {
            FilterEngine.evaluate(items: items, criteria: criteria, calendar: calendar).matchedItems.count
        }
        criteria.isTimeEnabled = true
        criteria.isPlaceEnabled = true
        measure("Date + time + place") {
            FilterEngine.evaluate(items: items, criteria: criteria, calendar: calendar).matchedItems.count
        }
        measure("Map clusters") {
            MapClusterer.cluster(items: items, placeFilter: criteria.placeFilter, spanDegrees: 0.08).count
        }
    }

    static func measure(_ label: String, _ operation: () -> Int) {
        let expected = operation()
        var samples: [Double] = []
        for _ in 0..<7 {
            let start = DispatchTime.now().uptimeNanoseconds
            let result = operation()
            samples.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
            precondition(result == expected)
        }
        print("\(label), 100k items, median of 7: \(samples.sorted()[3].formatted()) ms (\(expected) results)")
    }
}
