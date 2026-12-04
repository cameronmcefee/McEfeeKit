import Foundation

/// What the canonical writer refuses, because JSON or the JavaScript reader can't hold it.
enum CanonicalJSONError: Error, Equatable, CustomStringConvertible {
  case nonFiniteNumber

  var description: String {
    switch self {
    case .nonFiniteNumber:
      "NaN and infinity can’t be written as JSON."
    }
  }
}

/// Writes a value in the form pinned by the versioned-models proposal ("Canonical bytes"), so the Swift and
/// JavaScript writers produce identical files and a golden file compares byte for byte.
enum CanonicalJSON {
  /// Compact is the same bytes with every space, newline, and the trailing newline left out, which is what
  /// `JSON.stringify` gives for the same sorted value.
  static func data(for value: JSONValue, layout: VersionedStore.Layout = .pretty) throws -> Data {
    var output = ""
    try write(value, layout: layout, indent: 0, to: &output)
    if layout == .pretty { output += "\n" }
    return Data(output.utf8)
  }

  private static func write(_ value: JSONValue, layout: VersionedStore.Layout, indent: Int, to output: inout String) throws {
    switch value {
    case .null:
      output += "null"
    case .bool(let value):
      output += value ? "true" : "false"
    case .number(let value):
      guard let text = JSONNumber.javaScriptString(for: value) else { throw CanonicalJSONError.nonFiniteNumber }
      output += text
    case .largeWholeNumber(let value):
      output += String(value)
    case .largeUnsignedWholeNumber(let value):
      output += String(value)
    case .string(let value):
      writeString(value, to: &output)
    case .array(let values):
      guard !values.isEmpty else {
        output += "[]"
        return
      }
      output += layout == .pretty ? "[\n" : "["
      for (index, element) in values.enumerated() {
        if layout == .pretty { output += String(repeating: "  ", count: indent + 1) }
        try write(element, layout: layout, indent: indent + 1, to: &output)
        let last = index == values.count - 1
        output += last ? (layout == .pretty ? "\n" : "") : (layout == .pretty ? ",\n" : ",")
      }
      if layout == .pretty { output += String(repeating: "  ", count: indent) }
      output += "]"
    case .object(let object):
      guard !object.isEmpty else {
        output += "{}"
        return
      }
      // UTF-16 order is JavaScript's default sort; Swift's String ordering differs for characters outside the BMP.
      let keys = object.keys.sorted { $0.utf16.lexicographicallyPrecedes($1.utf16) }
      output += layout == .pretty ? "{\n" : "{"
      for (index, key) in keys.enumerated() {
        if layout == .pretty { output += String(repeating: "  ", count: indent + 1) }
        writeString(key, to: &output)
        output += layout == .pretty ? ": " : ":"
        try write(object[key]!, layout: layout, indent: indent + 1, to: &output)
        let last = index == keys.count - 1
        output += last ? (layout == .pretty ? "\n" : "") : (layout == .pretty ? ",\n" : ",")
      }
      if layout == .pretty { output += String(repeating: "  ", count: indent) }
      output += "}"
    }
  }

  /// Escapes exactly as `JSON.stringify` does. Swift strings can't hold lone surrogates, so that rule can't arise.
  private static func writeString(_ string: String, to output: inout String) {
    output += "\""
    for scalar in string.unicodeScalars {
      switch scalar {
      case "\"": output += "\\\""
      case "\\": output += "\\\\"
      case "\u{08}": output += "\\b"
      case "\u{0C}": output += "\\f"
      case "\n": output += "\\n"
      case "\r": output += "\\r"
      case "\t": output += "\\t"
      case _ where scalar.value < 0x20:
        let hex = String(scalar.value, radix: 16)
        output += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
      default:
        output.unicodeScalars.append(scalar)
      }
    }
    output += "\""
  }
}

enum JSONNumber {
  /// `Number.prototype.toString` for a double, or nil for NaN and infinity. Swift's `description` already yields the
  /// shortest digits that read back to the same double, so only the placement of the point and the exponent differ.
  static func javaScriptString(for value: Double) -> String? {
    guard value.isFinite else { return nil }
    if value == 0 { return "0" }
    let negative = value < 0
    let (digits, pointPosition) = shortestDigits(of: abs(value))
    let count = digits.count
    var result: String
    if count <= pointPosition, pointPosition <= 21 {
      result = digits + String(repeating: "0", count: pointPosition - count)
    } else if 0 < pointPosition, pointPosition <= 21 {
      let split = digits.index(digits.startIndex, offsetBy: pointPosition)
      result = digits[..<split] + "." + digits[split...]
    } else if -6 < pointPosition, pointPosition <= 0 {
      result = "0." + String(repeating: "0", count: -pointPosition) + digits
    } else {
      let exponent = pointPosition - 1
      let sign = exponent < 0 ? "-" : "+"
      let mantissa = count == 1 ? digits : String(digits.first!) + "." + digits.dropFirst()
      result = mantissa + "e" + sign + String(abs(exponent))
    }
    return negative ? "-" + result : result
  }

  /// The significant digits and where the decimal point sits relative to them (the `n` of the ECMAScript algorithm,
  /// so the value is `0.DIGITS × 10^n`).
  private static func shortestDigits(of value: Double) -> (digits: String, pointPosition: Int) {
    let description = "\(value)"
    var mantissa = Substring(description)
    var exponent = 0
    if let e = description.firstIndex(where: { $0 == "e" || $0 == "E" }) {
      mantissa = description[..<e]
      exponent = Int(description[description.index(after: e)...]) ?? 0
    }
    var integerPart = mantissa
    var fractionPart = Substring("")
    if let dot = mantissa.firstIndex(of: ".") {
      integerPart = mantissa[..<dot]
      fractionPart = mantissa[mantissa.index(after: dot)...]
    }
    var digits = String(integerPart) + fractionPart
    var pointPosition = integerPart.count + exponent
    let leadingZeros = digits.prefix { $0 == "0" }.count
    digits.removeFirst(leadingZeros)
    pointPosition -= leadingZeros
    while digits.last == "0" { digits.removeLast() }
    return (digits, pointPosition)
  }
}
