// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

import Foundation

/// Any JSON, for fields this version does not know.
enum JSONValue: Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    /// A whole number from 2^53 on, where a `Double` skips some.
    case large(Decimal)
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

extension JSONValue: Encodable {
    /// With `JSONSerialization`: a `JSONDecoder` has to try one type after the other for every value, which takes
    /// twenty times as long.
    init(json data: Data) throws { self.init(try JSONSerialization.jsonObject(with: data)) }

    private init(_ value: Any) {
        switch value {
        case let value as [String: Any]: self = .object(value.mapValues(JSONValue.init))
        case let value as [Any]: self = .array(value.map(JSONValue.init))
        case let value as String: self = .string(value)
        case let value as NSNumber: self.init(value)
        default: self = .null
        }
    }

    private init(_ value: NSNumber) {
        // Only `true` and `false` are stored as a C char.
        if value.objCType.pointee == CChar(UInt8(ascii: "c")) {
            self = .bool(value.boolValue)
            return
        }
        // Numbers with many digits arrive as decimals, whose own way to a Double may be off by its last digit.
        let isDecimal = value is NSDecimalNumber
        let double = isDecimal ? Double(value.stringValue) ?? value.doubleValue : value.doubleValue
        let isWhole = isDecimal ? double.rounded() == double : value.objCType.pointee != CChar(UInt8(ascii: "d"))
        // By its text: `decimalValue` may go through a Double as well.
        self = isWhole && abs(double) >= 0x1p53 ? .large(Decimal(string: value.stringValue) ?? value.decimalValue) : .number(double)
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
        self = try JSONDecoder().decode(Project.self, from: data)
        let known = try JSONValue(json: JSONEncoder().encode(self))
        unknown = try JSONValue(json: data).without(known)?.members ?? [:]
        // The rest of a Shot belongs to the Shot, which may be split, joined and brought back by undo.
        if case .array(let rest)? = unknown.removeValue(forKey: CodingKeys.shots.rawValue) { shots.unknown = rest }
    }

    func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(self)
        // Almost always there is nothing to put back, and saving has to keep up with the fingers.
        if unknown.isEmpty, shots.unknown.allSatisfy({ $0.members?.isEmpty == true }) { return data }
        let known = try JSONValue(json: data)
        var rest = unknown
        rest[CodingKeys.shots.rawValue] = .array(shots.unknown)
        return try encoder.encode(known.with(.object(rest)))
    }
}
