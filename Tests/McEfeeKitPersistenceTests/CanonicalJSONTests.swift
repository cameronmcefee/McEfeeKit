import Foundation
import Testing

@testable import McEfeeKitPersistence

@Suite struct CanonicalJSONTests {
  /// Generated with node (`JSON.stringify(sorted(value), null, 2) + "\n"`) from the value built below. Replace with
  /// mcefeekit-js's `conformance/canonical.json` once it exists (McEfeeKit#5).
  static let expected = #"""
{
  "B": 1,
  "a": [],
  "esc": "quote\" back\\ slash/ del\#u{7F} ls\#u{2028} ps\#u{2029} us\u001f nl\n cr\r tab\t bs\b ff\f é😀",
  "nested": {
    "e": {},
    "z": [
      1,
      {
        "a": true,
        "b": null
      }
    ]
  },
  "nums": [
    1e+21,
    0.000001,
    1e-7,
    123456789012345680000,
    0.30000000000000004,
    5e-324,
    1.7976931348623157e+308,
    0,
    100,
    -1.5,
    100000000000000000000,
    0.000001234,
    -1e-7,
    123456
  ],
  "~": {},
  "😀": "emoji",
  "～": "fullwidth"
}

"""#

  static var value: JSONValue {
    .object([
      "B": .number(1),
      "a": .array([]),
      "~": .object([:]),
      "\u{FF5E}": .string("fullwidth"),
      "\u{1F600}": .string("emoji"),
      "nested": .object([
        "z": .array([.number(1), .object(["b": .null, "a": .bool(true)])]),
        "e": .object([:]),
      ]),
      "esc": .string(
        "quote\" back\\ slash/ del\u{7F} ls\u{2028} ps\u{2029} us\u{1F} nl\n cr\r tab\t bs\u{8} ff\u{C} é😀"),
      "nums": .array(
        [1e21, 1e-6, 1e-7, 1.2345678901234568e20, 0.30000000000000004, 5e-324, 1.7976931348623157e308, -0.0, 100,
          -1.5, 1e20, 0.000001234, -1e-7, 123456].map(JSONValue.number)),
    ])
  }

  @Test func writesTheCanonicalBytes() throws {
    let bytes = try CanonicalJSON.data(for: Self.value)
    #expect(String(decoding: bytes, as: UTF8.self) == Self.expected)
  }

  @Test func writesEmptyContainersAtTheTopLevel() throws {
    #expect(String(decoding: try CanonicalJSON.data(for: .object([:])), as: UTF8.self) == "{}\n")
    #expect(String(decoding: try CanonicalJSON.data(for: .array([])), as: UTF8.self) == "[]\n")
  }

  @Test(arguments: [Double.nan, .infinity, -.infinity])
  func refusesWhatJSONCantHold(_ number: Double) {
    #expect(throws: CanonicalJSONError.self) { try CanonicalJSON.data(for: .array([.number(number)])) }
  }

  @Test func sortsKeysByUTF16NotByScalar() throws {
    let bytes = try CanonicalJSON.data(for: .object(["\u{FF5E}": .null, "\u{1F600}": .null]))
    #expect(String(decoding: bytes, as: UTF8.self) == "{\n  \"\u{1F600}\": null,\n  \"\u{FF5E}\": null\n}\n")
  }

  @Test(arguments: [
    "9007199254740991", "-9007199254740991", "9007199254740992", "-9007199254740992", "10000000000000000",
    "1152921504606847000", "-1152921504606847000",
  ])
  func acceptsIntegersJavaScriptWritesBackUnchanged(token: String) throws {
    #expect(throws: Never.self) { try JSONValue.parse(Data(token.utf8), mode: .modelEncoding) }
  }

  @Test(arguments: [
    "9007199254740993", "-9007199254740993", "1152921504606846976", "-1152921504606846976", "4611686018427387904",
    "-4611686018427387904", "18446744073709551615", "-9223372036854775808",
  ])
  func refusesIntegersJavaScriptWouldRound(token: String) {
    #expect(throws: DecodingError.self) { try JSONValue.parse(Data(token.utf8), mode: .modelEncoding) }
  }

  @Test(arguments: [
    "9007199254740992", "-9007199254740992", "4611686018427387904", "9007199254740993", "18446744073709551615",
    "-9223372036854775808",
  ])
  func keepsIntegersBeyondTheSafeLimitInAFile(token: String) throws {
    let value = try JSONValue.parse(Data(token.utf8), mode: .file)
    let written = String(decoding: try CanonicalJSON.data(for: value), as: UTF8.self)
    #expect(written == token + "\n")
  }

  @Test func mergesKeysThatDifferOnlyByNormalization() throws {
    let text = "{\"\u{E9}\": 1, \"e\u{301}\": 2}"
    let value = try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
    guard case .object(let object) = value else {
      Issue.record("expected an object")
      return
    }
    #expect(object.count == 1)
  }

  @Test func readsAnExactlyRepeatedKeyAsOne() throws {
    let value = try JSONDecoder().decode(JSONValue.self, from: Data(#"{"a": 1, "a": 2}"#.utf8))
    guard case .object(let object) = value else {
      Issue.record("expected an object")
      return
    }
    #expect(object.count == 1)
  }

  @Test func readsBoolsAndNumbersApart() throws {
    let value = try JSONDecoder().decode(JSONValue.self, from: Data(#"[true, 1, 0, false, 1.5, null]"#.utf8))
    #expect(value == .array([.bool(true), .number(1), .number(0), .bool(false), .number(1.5), .null]))
  }
}
