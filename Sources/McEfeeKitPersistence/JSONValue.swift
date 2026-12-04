import Foundation

/// A parsed JSON value. Numbers are doubles, as in JavaScript, so the canonical writer prints each the way
/// `Number.prototype.toString` does; a number a double can't hold exactly is refused when parsed.
enum JSONValue: Equatable, Sendable {
  case null
  case bool(Bool)
  case number(Double)
  case string(String)
  case array([JSONValue])
  case object([String: JSONValue])
}

extension JSONValue: Codable {
  private struct Key: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
  }

  init(from decoder: any Decoder) throws {
    if let keyed = try? decoder.container(keyedBy: Key.self) {
      var object: [String: JSONValue] = [:]
      for key in keyed.allKeys {
        object[key.stringValue] = try keyed.decode(JSONValue.self, forKey: key)
      }
      self = .object(object)
      return
    }
    if var unkeyed = try? decoder.unkeyedContainer() {
      var array: [JSONValue] = []
      while !unkeyed.isAtEnd {
        array.append(try unkeyed.decode(JSONValue.self))
      }
      self = .array(array)
      return
    }
    let single = try decoder.singleValueContainer()
    // Order matters: a decoder may read a number as a bool, or a whole number as a double, if asked in the wrong order.
    if single.decodeNil() {
      self = .null
    } else if let value = try? single.decode(Bool.self) {
      self = .bool(value)
    } else if let value = try? single.decode(Int64.self) {
      // An integer a double rounds would be saved as a different number than the model held.
      guard Int64(exactly: Double(value)) == value else { throw Self.inexact(value, in: single) }
      self = .number(Double(value))
    } else if let value = try? single.decode(UInt64.self) {
      guard UInt64(exactly: Double(value)) == value else { throw Self.inexact(value, in: single) }
      self = .number(Double(value))
    } else if let value = try? single.decode(Double.self) {
      self = .number(value)
    } else {
      self = .string(try single.decode(String.self))
    }
  }

  private static func inexact(_ value: any CustomStringConvertible, in container: any SingleValueDecodingContainer)
    -> DecodingError
  {
    DecodingError.dataCorruptedError(
      in: container, debugDescription: "\(value) is beyond what JavaScript reads back exactly.")
  }

  func encode(to encoder: any Encoder) throws {
    switch self {
    case .null:
      var container = encoder.singleValueContainer()
      try container.encodeNil()
    case .bool(let value):
      var container = encoder.singleValueContainer()
      try container.encode(value)
    case .number(let value):
      var container = encoder.singleValueContainer()
      try container.encode(value)
    case .string(let value):
      var container = encoder.singleValueContainer()
      try container.encode(value)
    case .array(let values):
      var container = encoder.unkeyedContainer()
      for value in values { try container.encode(value) }
    case .object(let object):
      var container = encoder.container(keyedBy: Key.self)
      for (key, value) in object {
        try container.encode(value, forKey: Key(stringValue: key))
      }
    }
  }
}

extension JSONValue {
  /// A short description for messages: what kind of value arrived, and the value itself when it is small.
  var summary: String {
    switch self {
    case .null: "null"
    case .bool(let value): "\(value)"
    case .number(let value): JSONNumber.javaScriptString(for: value) ?? "\(value)"
    case .string(let value): "“\(value.prefix(40))”"
    case .array: "an array"
    case .object: "an object"
    }
  }
}
