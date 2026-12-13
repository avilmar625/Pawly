import Foundation

private actor Fixture {
    var urls = [URL]()
    var status = 200
    func respond(_ url: URL) async throws -> (Data, URLResponse) {
        urls.append(url)
        try await Task.sleep(nanoseconds: 5_000_000)
        let hit = ["artistName": "Pawly", "trackName": "Paseo", "trackViewUrl": "https://music.apple.com/es/song/123"]
        let invalid = ["artistName": "Pawly", "trackName": "Otro", "trackViewUrl": "https://example.org/song/1"]
        let data = try JSONSerialization.data(withJSONObject: ["results": [hit, hit, invalid]])
        return (
            data,
            HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Retry-After": "120"])!
        )
    }
    func setStatus(_ code: Int) { status = code }
}

private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var time: TimeInterval = 0
    func read() -> TimeInterval { lock.withLock { time } }
    func advance(_ seconds: TimeInterval) { lock.withLock { time += seconds } }
}

@main
struct MusicSearchTests {
    static func main() async throws {
        let clock = Clock()
        let fixture = Fixture()
        let service = PawlyMusicSearchService(now: { clock.read() }, fetch: { try await fixture.respond($0) })
        async let first = service.search(" A & B ", country: "es")
        async let second = service.search("a & b", country: "ES")
        let pair = try await (first, second)
        precondition(pair.0.count == 1 && pair.1.first?.title == "Paseo — Pawly")
        _ = try await service.search(" A & B ", country: "ES")
        let urls = await fixture.urls
        precondition(urls.count == 1)
        let parts = URLComponents(url: urls[0], resolvingAgainstBaseURL: false)!
        let params = Dictionary(uniqueKeysWithValues: parts.queryItems!.map { ($0.name, $0.value!) })
        precondition(parts.host == "itunes.apple.com" && params["country"] == "ES" && params["term"]?
            .lowercased() == "a & b")
        _ = try await service.search("A & B", country: "FR")
        clock.advance(301)
        _ = try await service.search("A & B", country: "ES")
        let afterExpiry = await fixture.urls.count
        precondition(afterExpiry == 3)
        await fixture.setStatus(500)
        do {
            _ = try await service.search("retry", country: "ES")
            fatalError("Expected HTTP failure")
        } catch {}
        await fixture.setStatus(200)
        _ = try await service.search("retry", country: "ES")
        await fixture.setStatus(429)
        do {
            _ = try await service.search("busy", country: "ES")
            fatalError("Expected throttling")
        } catch {}
        await fixture.setStatus(200)
        clock.advance(90)
        do {
            _ = try await service.search("busy", country: "ES")
            fatalError("Expected provider cooldown")
        } catch {}
        let afterCooldown = await fixture.urls.count
        precondition(afterCooldown == 6)
        clock.advance(31)
        for i in 0 ..< 15 { _ = try await service.search("term \(i)", country: "ES") }
        do {
            _ = try await service.search("sixteenth", country: "ES")
            fatalError("Expected client limit")
        } catch {}
        let cached = try await service.search("term 1", country: "ES")
        precondition(cached.count == 1)
        clock.advance(60)
        _ = try await service.search("sixteenth", country: "ES")
        print("Music search cache, storefronts, shared requests, expiry and rate limits passed")
    }
}
