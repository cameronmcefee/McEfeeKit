import Foundation
import Testing

@testable import McEfeeKitPersistence

@Suite struct CanonicalJSONTests {
  /// mcefeekit-js's shared pair, pinned by `bin/update-conformance.sh`. Parsing as a file keeps every key and number
  /// the way the pair's input has them.
  @Test func writesTheSharedConformanceBytes() throws {
    func conformance(_ name: String) throws -> Data {
      let url = try #require(Bundle.module.url(forResource: "Conformance/\(name)", withExtension: "json"))
      return try Data(contentsOf: url)
    }
    let written = try CanonicalJSON.data(for: JSONValue.parse(conformance("input"), mode: .file))
    let expected = try conformance("canonical")
    #expect(written == expected, "\(String(decoding: written, as: UTF8.self))")
  }

  /// Numbers the shared pair doesn't hold.
  @Test func writesNumbersAsJSONStringifyDoes() throws {
    let numbers: [Double] = [0.000001234, -1e-7, 123456, 1e-6]
    let bytes = try CanonicalJSON.data(for: .array(numbers.map(JSONValue.number)))
    #expect(String(decoding: bytes, as: UTF8.self) == "[\n  0.000001234,\n  -1e-7,\n  123456,\n  0.000001\n]\n")
  }

  @Test func writesEmptyContainersAtTheTopLevel() throws {
    #expect(String(decoding: try CanonicalJSON.data(for: .object([:])), as: UTF8.self) == "{}\n")
    #expect(String(decoding: try CanonicalJSON.data(for: .array([])), as: UTF8.self) == "[]\n")
  }

  @Test(arguments: [Double.nan, .infinity, -.infinity])
  func refusesWhatJSONCantHold(_ number: Double) {
    #expect(throws: CanonicalJSONError.self) { try CanonicalJSON.data(for: .array([.number(number)])) }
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
