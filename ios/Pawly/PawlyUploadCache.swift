import Foundation

/// Remembers confirmed HTTP responses while Firestore indexing, saving a form or retrying its attachments.
actor PawlyUploadCache {
    static let shared = PawlyUploadCache()
    private struct Entry {
        let asset: PawlyUploadContract.Asset
        let created: Date
        var indexed: Bool
    }
    private var entries: [String: Entry] = [:]
    private struct Pending {
        let task: Task<String, Error>
        var waiters: Set<UUID>
    }
    private var pending: [String: Pending] = [:]

    private func release(_ waiter: UUID, key: String, cancelling: Bool) {
        guard var current = pending[key], current.waiters.remove(waiter) != nil else { return }
        if current.waiters.isEmpty {
            pending[key] = nil
            if cancelling { current.task.cancel() }
        } else {
            pending[key] = current
        }
    }

    private func wait(for task: Task<String, Error>, key: String, waiter: UUID) async throws -> String {
        defer { release(waiter, key: key, cancelling: false) }
        return try await withTaskCancellationHandler {
            let url = try await task.value
            try Task.checkCancellation()
            return url
        } onCancel: {
            Task {
                await self.release(waiter, key: key, cancelling: true)
            }
        }
    }

    func resolve(key: String, upload: @escaping @Sendable () async throws -> PawlyUploadContract.Asset,
                 index: @escaping @Sendable (PawlyUploadContract.Asset) async throws -> Void) async throws -> String
    {
        try Task.checkCancellation()
        let waiter = UUID()
        if let current = pending[key] {
            pending[key]?.waiters.insert(waiter)
            return try await wait(for: current.task, key: key, waiter: waiter)
        }
        let cutoff = Date().addingTimeInterval(-900)
        entries = entries.filter { $0.value.created > cutoff }
        if let existing = entries[key], existing.indexed { return existing.asset.secure_url }
        let task = Task {
            try Task.checkCancellation()
            let asset: PawlyUploadContract.Asset
            if let existing = entries[key] {
                asset = existing.asset
            } else {
                asset = try await upload()
                if entries.count >= 128, let oldest = entries.min(by: { $0.value.created < $1.value.created }) {
                    entries.removeValue(forKey: oldest.key)
                }
                if !Task.isCancelled { entries[key] = Entry(asset: asset, created: Date(), indexed: false) }
            }
            try await index(asset)
            if entries[key]?.asset.secure_url == asset.secure_url { entries[key]?.indexed = true }
            return asset.secure_url
        }
        pending[key] = Pending(task: task, waiters: [waiter])
        return try await wait(for: task, key: key, waiter: waiter)
    }
}
