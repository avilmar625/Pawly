import Foundation
struct PawlySong: Identifiable {
    let title: String
    let url: URL
    var id: URL { url }
    var lines: String { "🎵 " + title + "\n" + url.absoluteString }
    init?(title: String, raw: String) {
        guard let u = URLComponents(string: raw), u.scheme == "https", u.host == "music.apple.com",
              u.user == nil, u.password == nil, u.port == nil, u.fragment == nil,
              u.path.contains("/album/") || u.path.contains("/song/"),
              let url = u.url,!title.isEmpty else { return nil }
        self.title = title.components(separatedBy: .newlines).joined(separator: " ")
        self.url = url
    }
    static func split(_ text: String) -> (String, PawlySong?) {
        var lines = text.components(separatedBy: "\n")
        guard lines.count >= 2, let last = lines.popLast(), let name = lines.popLast(), name.hasPrefix("🎵 "),
              let song = Self(title: String(name.dropFirst(2)), raw: last) else { return (text, nil) }
        return (lines.joined(separator: "\n"), song)
    }
}

actor PawlyMusicSearchService {
    static let shared = PawlyMusicSearchService()

    typealias Transport = @Sendable (URL) async throws -> (Data, URLResponse)
    private struct Key: Hashable {
        let term: String
        let country: String
    }
    private struct Entry {
        let songs: [PawlySong]
        let created: TimeInterval
    }
    private struct Response: Decodable {
        struct Hit: Decodable {
            let trackName: String
            let artistName: String
            let trackViewUrl: String?
        }
        let results: [Hit]
    }

    private let fetch: Transport
    private let now: @Sendable () -> TimeInterval
    private var cache: [Key: Entry] = [:]
    private var requests: [TimeInterval] = []
    private var active: [Key: Task<[PawlySong], Error>] = [:]
    private var retryAfter: TimeInterval = 0

    init(now: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         fetch: @escaping Transport = { try await URLSession.shared.data(from: $0) })
    {
        self.now = now
        self.fetch = fetch
    }

    func search(_ text: String, country: String) async throws -> [PawlySong] {
        let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return [] }
        let key = Key(term: term.lowercased(), country: country.uppercased())
        let instant = now()
        cache = cache.filter { instant - $0.value.created < 300 }
        if let hit = cache[key] { return hit.songs }
        if let pending = active[key] { return try await pending.value }
        requests.removeAll { instant - $0 >= 60 }
        guard instant >= retryAfter, requests.count < 15 else { throw URLError(.resourceUnavailable) }

        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "itunes.apple.com"
        parts.path = "/search"
        parts.queryItems = [URLQueryItem(name: "term", value: term), URLQueryItem(name: "entity", value: "song"),
                            URLQueryItem(name: "limit", value: "20"), URLQueryItem(name: "country", value: key.country)]
        guard let url = parts.url else { throw URLError(.badURL) }
        requests.append(instant)
        let task = Task { () throws -> [PawlySong] in
            defer { active[key] = nil }
            let (data, response) = try await fetch(url)
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            if http.statusCode == 429 {
                retryAfter = max(
                    retryAfter,
                    now() + (TimeInterval(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 60)
                )
            }
            guard http.statusCode == 200 else { throw URLError(.badServerResponse) }
            var seen = Set<URL>()
            let songs = try JSONDecoder().decode(Response.self, from: data).results.compactMap { hit in
                PawlySong(title: hit.trackName + " — " + hit.artistName, raw: hit.trackViewUrl ?? "")
            }.filter { seen.insert($0.url).inserted }
            if cache.count >= 40, let oldest = cache.min(by: { $0.value.created < $1.value.created }) {
                cache.removeValue(forKey: oldest.key)
            }
            cache[key] = Entry(songs: songs, created: now())
            return songs
        }
        active[key] = task
        return try await task.value
    }
}
