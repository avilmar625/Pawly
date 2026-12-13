import FirebaseFirestore

extension Firestore {
    /// Firestore may retry the body on its own queue. Transfer only the typed result.
    @MainActor
    func pawlyTransaction<Value: Sendable>(
        _ type: Value.Type,
        _ body: @escaping @Sendable (Transaction, NSErrorPointer) -> Any?
    ) async throws -> Value? {
        try await withCheckedThrowingContinuation { pending in
            runTransaction(body) { value, error in
                if let error { pending.resume(throwing: error) }
                else { pending.resume(returning: value as? Value) }
            }
        }
    }
}

@MainActor final class PawlySubscriptions {
    private let listeners: [ListenerRegistration]
    init(_ listeners: [ListenerRegistration]) { self.listeners = listeners }
    func stop() { listeners.forEach { $0.remove() } }
}
