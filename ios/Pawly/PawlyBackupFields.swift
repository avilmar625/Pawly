import FirebaseFirestore

/// Freeze the decoded backup before Firestore retries it on a different queue.
/// Server timestamps are introduced by the restore code, never by the JSON parser.
struct PawlyBackupFields: Sendable {
    private let fields: [String: Value]

    init(_ raw: [String: Any]) throws {
        fields = try raw.mapValues(Value.init)
    }

    var values: [String: Any] { fields.mapValues(\.raw) }

    private enum Value: Sendable {
        case null, serverTime
        case string(String), number(NSNumber), date(Date), timestamp(Timestamp)
        case array([Value]), map([String: Value])

        init(_ value: Any) throws {
            switch value {
            case is NSNull: self = .null
            case let string as String: self = .string(string)
            case let number as NSNumber: self = .number(number)
            case let date as Date: self = .date(date)
            case let timestamp as Timestamp: self = .timestamp(timestamp)
            case let field as FieldValue where field.isEqual(FieldValue.serverTimestamp()): self = .serverTime
            case let array as [Any]: self = try .array(array.map(Value.init))
            case let map as [String: Any]: self = try .map(map.mapValues(Value.init))
            default: throw PawlyBackupError.invalidFormat
            }
        }

        var raw: Any {
            switch self {
            case .null: return NSNull()
            case .serverTime: return FieldValue.serverTimestamp()
            case let .string(value): return value
            case let .number(value): return value
            case let .date(value): return value
            case let .timestamp(value): return value
            case let .array(array): return array.map(\.raw)
            case let .map(map): return map.mapValues(\.raw)
            }
        }
    }
}
