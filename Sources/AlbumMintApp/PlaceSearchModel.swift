import AlbumMintCore
import Foundation
import MapKit
import Observation

@Observable
@MainActor
public final class PlaceSearchModel {
    public var query: String = "" {
        didSet {
            guard !suppressNextQueryUpdate else {
                suppressNextQueryUpdate = false
                return
            }
            guard oldValue != query else { return }
            activeSearch?.cancel()
            activeSearch = nil
            isSearching = false
            clearSuggestions()
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                suggestions = []
                completer.queryFragment = ""
            } else {
                completer.queryFragment = trimmed
            }
        }
    }

    public private(set) var suggestions: [MKLocalSearchCompletion] = []
    public private(set) var isSearching: Bool = false
    public var searchError: String?

    @ObservationIgnored private let completer: MKLocalSearchCompleter
    @ObservationIgnored private let delegateShim: CompleterDelegateShim
    @ObservationIgnored private var activeSearch: MKLocalSearch?
    @ObservationIgnored private var suppressNextQueryUpdate = false

    public init() {
        let completer = MKLocalSearchCompleter()
        completer.resultTypes = [.address, .pointOfInterest, .query]
        self.completer = completer

        let shim = CompleterDelegateShim()
        self.delegateShim = shim
        completer.delegate = shim

        shim.onUpdate = { [weak self] results in
            Task { @MainActor [weak self] in
                guard let self, !self.completer.queryFragment.isEmpty, !self.isSearching else { return }
                self.suggestions = Array(results.prefix(6))
                self.searchError = nil
            }
        }
        shim.onFail = { [weak self] error in
            Task { @MainActor [weak self] in
                guard let self, !self.completer.queryFragment.isEmpty, !self.isSearching else { return }
                self.suggestions = []
                self.searchError = error.localizedDescription
            }
        }
    }

    public func clearSuggestions() {
        suggestions = []
        searchError = nil
    }

    public func selectCompletion(
        _ completion: MKLocalSearchCompletion,
        onResolve: @escaping @MainActor (GeoCoordinate, String) -> Void
    ) {
        let label = completion.subtitle.isEmpty
            ? completion.title
            : "\(completion.title), \(completion.subtitle)"
        suppressNextQueryUpdate = true
        query = completion.title
        suggestions = []

        let request = MKLocalSearch.Request(completion: completion)
        runSearch(request: request, fallbackLabel: label, onResolve: onResolve)
    }

    public func submitQuery(
        onResolve: @escaping @MainActor (GeoCoordinate, String) -> Void
    ) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if let first = suggestions.first {
            selectCompletion(first, onResolve: onResolve)
            return
        }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = trimmed
        runSearch(request: request, fallbackLabel: trimmed, onResolve: onResolve)
    }

    private func runSearch(
        request: MKLocalSearch.Request,
        fallbackLabel: String,
        onResolve: @escaping @MainActor (GeoCoordinate, String) -> Void
    ) {
        activeSearch?.cancel()
        completer.cancel()
        completer.queryFragment = ""
        isSearching = true
        searchError = nil

        let search = MKLocalSearch(request: request)
        activeSearch = search

        Task { [weak self] in
            defer {
                if self?.activeSearch === search {
                    self?.activeSearch = nil
                    self?.isSearching = false
                }
            }
            do {
                let response = try await search.start()
                guard let self, self.activeSearch === search else { return }
                guard let mapItem = response.mapItems.first else {
                    self.searchError = L10n.text("No matching place found.")
                    return
                }
                let location = mapItem.location.coordinate
                self.clearSuggestions()
                onResolve(GeoCoordinate(latitude: location.latitude, longitude: location.longitude),
                          mapItem.name ?? fallbackLabel)
            } catch {
                guard self?.activeSearch === search, (error as NSError).code != NSUserCancelledError else { return }
                self?.searchError = error.localizedDescription
            }
        }
    }
}

private final class CompleterDelegateShim: NSObject, MKLocalSearchCompleterDelegate, @unchecked Sendable {
    var onUpdate: (([MKLocalSearchCompletion]) -> Void)?
    var onFail: ((Error) -> Void)?

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        onUpdate?(completer.results)
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        onFail?(error)
    }
}
