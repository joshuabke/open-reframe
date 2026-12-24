// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation

/// Any JSON, for fields this version does not know.
enum JSONValue: Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    /// Too large for a `Double` to hold every digit.
    case large(Int64)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    var members: [String: JSONValue]? {
        if case .object(let members) = self { members } else { nil }
    }

    /// What is left of this value without everything `known` has. Nil if that is nothing.
    func without(_ known: JSONValue) -> JSONValue? {
        switch (self, known) {
        case (.object(let own), .object(let known)):
            var rest: [String: JSONValue] = [:]
            for (key, value) in own {
                if let other = known[key] { rest[key] = value.without(other) } else { rest[key] = value }
            }
            return rest.isEmpty ? nil : .object(rest)
        case (.array(let own), .array(let known)) where own.count == known.count:
            let rest = zip(own, known).map { $0.without($1) }
            return rest.contains { $0 != nil } ? .array(rest.map { $0 ?? .null }) : nil
        default: return nil
        }
    }

    /// The opposite: puts the rest back. What this value has itself wins.
    func with(_ rest: JSONValue) -> JSONValue {
        switch (self, rest) {
        case (.object(let own), .object(let rest)): .object(own.merging(rest) { $0.with($1) })
        case (.array(let own), .array(let rest)) where own.count == rest.count: .array(zip(own, rest).map { $0.with($1) })
        default: self
        }
    }
}

extension JSONValue: Codable {
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Double.self) {
            // Above 2^53 a Double skips whole numbers.
            if abs(value) >= 0x1p53, let whole = try? container.decode(Int64.self) { self = .large(whole) } else { self = .number(value) }
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else {
            self = .array(try container.decode([JSONValue].self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .large(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
}

extension Project {
    /// Reads `project.json`. Whatever a rewritten file would not contain is kept as unknown, at any depth.
    init(json data: Data) throws {
        let decoder = JSONDecoder()
        self = try decoder.decode(Project.self, from: data)
        let known = try decoder.decode(JSONValue.self, from: JSONEncoder().encode(self))
        unknown = try decoder.decode(JSONValue.self, from: data).without(known)?.members ?? [:]
        // The rest of a Shot belongs to the Shot, which may be split, joined and brought back by undo.
        if case .array(let rest)? = unknown.removeValue(forKey: CodingKeys.shots.rawValue) { shots.unknown = rest }
    }

    func json() throws -> Data {
        var rest = unknown
        rest[CodingKeys.shots.rawValue] = .array(shots.unknown)
        let known = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(self))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(known.with(.object(rest)))
    }
}
