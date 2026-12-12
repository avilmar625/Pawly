import MapKit
import OSLog

@MainActor final class PawlyPlaceSearch: ObservableObject {
    @Published private(set) var searching = false
    private var active: MKLocalSearch?
    private let log = Logger(subsystem: "com.alexvilarrubla.pawly", category: "MapSearch")

    func cancel() {
        active?.cancel()
        active = nil
        searching = false
    }

    func results(for request: MKLocalSearch.Request) async throws -> [MKMapItem] {
        cancel()
        let search = MKLocalSearch(request: request)
        active = search
        searching = true
        defer {
            if active === search { active = nil
                searching = false
            }
        }
        do {
            let response = try await search.start()
            guard active === search, !Task.isCancelled else { throw CancellationError() }
            return response.mapItems
        } catch {
            guard active === search, !Task.isCancelled else { throw CancellationError() }
            let cause = error as NSError
            log
                .notice(
                    "Map search failed: domain \\(cause.domain, privacy: .public), code \\(cause.code, privacy: .public)"
                )
            throw error
        }
    }
}

struct PawlyTrail: Decodable, Identifiable {
    let id: Int64
    let type: String
    let name: String?
    let ref: String?
}

actor PawlyTrailDirectory {
    static let shared = PawlyTrailDirectory()
    private struct Response: Decodable { let results: [PawlyTrail] }
    private var cache: [String: (Date, [PawlyTrail])] = [:]

    func routes(near point: CLLocationCoordinate2D, language: String) async throws -> [PawlyTrail] {
        let lat = min(85, max(-85, point.latitude)) * Double.pi / 180
        let earth = 6378137.0
        let x = Int((earth * point.longitude * Double.pi / 180 / 2000).rounded()) * 2000
        let y = Int((earth * log(tan(Double.pi / 4 + lat / 2)) / 2000).rounded()) * 2000
        let radius = Int(15000 / cos(lat))
        let box = [x - radius, y - radius, x + radius, y + radius].map(String.init).joined(separator: ",")
        let key = box + "|" + language
        if let hit = cache[key], Date().timeIntervalSince(hit.0) < 3600 { return hit.1 }
        var url = URLComponents(string: "https://hiking.waymarkedtrails.org/api/v1/list/by_area")!
        url.queryItems = [URLQueryItem(name: "bbox", value: box), URLQueryItem(name: "limit", value: "25")]
        var request = URLRequest(url: url.url!)
        request.timeoutInterval = 10
        request.setValue(language, forHTTPHeaderField: "Accept-Language")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let rows = try JSONDecoder().decode(Response.self, from: data).results
            .filter { $0.type == "relation" && ($0.name != nil || $0.ref != nil) }
        if cache.count >= 24,
           let oldest = cache.min(by: { $0.value.0 < $1.value.0 }) { cache.removeValue(forKey: oldest.key) }
        cache[key] = (Date(), rows)
        return rows
    }
}
