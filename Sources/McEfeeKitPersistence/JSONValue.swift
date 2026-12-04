import Foundation

/// A parsed JSON value. Numbers are doubles, as in JavaScript, so the canonical writer prints each the way
/// `Number.prototype.toString` does.
enum JSONValue: Equatable, Sendable {
  case null
  case bool(Bool)
  case number(Double)
  /// A whole number from a file that is too large for JavaScript to read exactly. It is kept as written so a model with
  /// an `Int64` field still loads it; only `save` refuses such numbers.
  case largeWholeNumber(Int64)
  case largeUnsignedWholeNumber(UInt64)
  case string(String)
  case array([JSONValue])
  case object([String: JSONValue])
}

/// What is being parsed decides how strict it is about numbers.
enum JSONParseMode: Sendable {
  /// A model's own encoding, about to be saved: a whole number above 2^53 − 1 is refused, because the JavaScript
  /// reader would round it, and so is a fractional `Decimal` that a double can't hold. A `Double` field arrives as its
  /// shortest digits, so it is not affected.
  case modelEncoding
  /// A file being loaded: any finite number is accepted, so a file written by another build still loads.
  case file
}

extension JSONValue {
  static let parseModeKey = CodingUserInfoKey(rawValue: "McEfeeKitPersistence.JSONParseMode")!

  static func parse(_ data: Data, mode: JSONParseMode) throws -> JSONValue {
    let decoder = JSONDecoder()
    decoder.userInfo[parseModeKey] = mode
    return try decoder.decode(JSONValue.self, from: data)
  }
}

extension JSONValue: Codable {
  private struct Key: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
  }

  init(from decoder: any Decoder) throws {
    let mode = decoder.userInfo[Self.parseModeKey] as? JSONParseMode ?? .file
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
      if mode == .file, value.magnitude > Self.maxSafeInteger {
        self = .largeWholeNumber(value)
      } else {
        self = .number(try Self.readable(value, digits: String(value), as: Double(value), in: single))
      }
    } else if let value = try? single.decode(UInt64.self) {
      if mode == .file, value > Self.maxSafeInteger {
        self = .largeUnsignedWholeNumber(value)
      } else {
        self = .number(try Self.readable(value, digits: String(value), as: Double(value), in: single))
      }
    } else if let value = try? single.decode(Double.self) {
      if mode == .modelEncoding { try Self.notRoundedDecimal(value, in: single) }
      self = .number(value)
    } else {
      self = .string(try single.decode(String.self))
    }
  }

  private static let maxSafeInteger: UInt64 = 9_007_199_254_740_991

  /// An integer token is kept only if JavaScript would read it and write back the same digits. A `Double` field
  /// such as 1e16 passes, because its digits are the shortest ones; an `Int64` field holding 2^60 doesn't, because
  /// JavaScript would round it. In a file, which no JavaScript reader has touched yet, every number is kept.
  private static func readable(
    _ value: any CustomStringConvertible, digits: String, as double: Double,
    in container: any SingleValueDecodingContainer
  ) throws -> Double {
    let written = JSONNumber.javaScriptString(for: double)
    guard written == digits else {
      throw DecodingError.dataCorruptedError(
        in: container,
        debugDescription: "\(value) would be written by JavaScript as \(written ?? "NaN").")
    }
    return double
  }

  /// `JSONEncoder` writes a `Decimal` as a bare number such as `12345678901234567.89`, which reads back here as the
  /// nearest double. A token is kept only if that double's JavaScript digits are the same decimal. A token `Decimal`
  /// can't read at all (beyond about 1e-128 and 3e165) can't have come from a `Decimal` field, so it is a `Double`,
  /// which already writes its shortest digits.
  private static func notRoundedDecimal(_ double: Double, in container: any SingleValueDecodingContainer) throws {
    guard let decimal = try? container.decode(Decimal.self) else { return }
    let written = JSONNumber.javaScriptString(for: double)
    guard let written, let reread = Decimal(string: written), reread == decimal else {
      throw DecodingError.dataCorruptedError(
        in: container,
        debugDescription: "\(decimal) would be written by JavaScript as \(written ?? "NaN").")
    }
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
    case .largeWholeNumber(let value):
      var container = encoder.singleValueContainer()
      try container.encode(value)
    case .largeUnsignedWholeNumber(let value):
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
    case .largeWholeNumber(let value): "\(value)"
    case .largeUnsignedWholeNumber(let value): "\(value)"
    case .string(let value): "“\(value.prefix(40))”"
    case .array: "an array"
    case .object: "an object"
    }
  }
}
