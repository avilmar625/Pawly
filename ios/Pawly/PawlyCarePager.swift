import Foundation

struct PawlyCareRecord {
    let cursor: PawlyCareCursor
    let entry: PawlyCareLogEntry?
}

@MainActor protocol PawlyCareHistory {
    func fetch(after: PawlyCareCursor?, limit: Int) async throws -> [PawlyCareRecord]
}

@MainActor enum PawlyCarePager {
    static func page(sources: [any PawlyCareHistory], after: PawlyCareCursor?, limit: Int) async throws
        -> (rows: [PawlyCareLogEntry], next: PawlyCareCursor?)
    {
        guard (1 ... 500).contains(limit) else { throw PawlyStoreError.invalidTask }
        var seen = Set<String>()
        var items: [PawlyCareRecord] = []
        for source in sources {
            let chunk = try await source.fetch(after: after, limit: limit + 1)
            items.append(contentsOf: chunk.filter { seen.insert($0.cursor.id).inserted })
        }
        items.sort {
            let a = $0.cursor, b = $1.cursor
            if a.timestamp.seconds != b.timestamp.seconds { return a.timestamp.seconds > b.timestamp.seconds }
            if a.timestamp.nanoseconds != b.timestamp.nanoseconds {
                return a.timestamp.nanoseconds > b.timestamp.nanoseconds
            }
            return b.id.utf8.lexicographicallyPrecedes(a.id.utf8)
        }
        let page = items.prefix(limit)
        // A malformed row is still consumed. Otherwise an entire page of bad rows could loop forever.
        return (page.compactMap(\.entry), items.count > limit ? page.last?.cursor : nil)
    }
}
