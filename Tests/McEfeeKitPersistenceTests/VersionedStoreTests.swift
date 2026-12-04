import Foundation
import Testing

@testable import McEfeeKitPersistence

final class Recorder: Sendable {
  private let lock = NSLock()
  nonisolated(unsafe) private var stored: [VersionedStoreIssue] = []
  var issues: [VersionedStoreIssue] {
    lock.withLock { stored }
  }
  func add(_ issue: VersionedStoreIssue) {
    lock.withLock { stored.append(issue) }
  }
  var store: VersionedStore {
    VersionedStore(report: { [self] in add($0) })
  }
}

func fixtureData(_ model: String, _ name: String) throws -> Data {
  let url = try #require(Bundle.module.url(forResource: "Fixtures/\(model)/\(name)", withExtension: "json"))
  return try Data(contentsOf: url)
}

private func json(_ text: String) -> Data { Data(text.utf8) }

@Suite struct VersionedStoreTests {
  // MARK: Round trips

  @Test func savesTheCanonicalBytesOfEachFixture() throws {
    let store = Recorder().store
    let tagged = InboxItemV2(title: "Buy milk", isDone: true, tags: ["home", "food"])
    #expect(try store.save(tagged) == fixtureData("InboxItem", "v2-tagged"))
    #expect(try store.save(NoteV2(text: "Hello", pinned: true)) == fixtureData("Note", "v2"))
  }

  @Test func loadsEveryVersionUpToTheCurrentOne() throws {
    let recorder = Recorder()
    for name in ["v0", "v1", "v2", "v2-tagged"] {
      let item = try recorder.store.load(InboxItem.self, from: fixtureData("InboxItem", name), location: name)
      #expect(item.title == "Buy milk")
    }
    let upgraded = try recorder.store.load(InboxItem.self, from: fixtureData("InboxItem", "v1"), location: "v1")
    #expect(upgraded.isDone && upgraded.tags.isEmpty)
    #expect(recorder.issues.isEmpty)
  }

  @Test func acceptsAVersionWrittenAsAFloat() throws {
    let item = try Recorder().store.load(
      InboxItemV1.self, from: json(#"{"version": 1.0, "title": "a", "isDone": true}"#), location: "x")
    #expect(item.isDone)
  }

  // MARK: Refusals on load

  @Test func throwsANewerVersionWithoutReportingIt() {
    let recorder = Recorder()
    let store = recorder.store
    for _ in 0..<2 {
      do {
        _ = try store.load(InboxItem.self, from: json(#"{"version": 3}"#), location: "inbox/a.json")
        Issue.record("expected newerVersion to be thrown")
      } catch let issue as VersionedStoreIssue {
        guard case .newerVersion(let model, let supported, let arrived, let location) = issue else {
          Issue.record("expected newerVersion, got \(issue)")
          return
        }
        #expect((model, supported, arrived, location) == ("InboxItem", 2, 3, "inbox/a.json"))
        #expect(issue.description == "`InboxItem` version 3 is newer than this build reads (up to 2), in inbox/a.json.")
      } catch {
        Issue.record("expected a VersionedStoreIssue, got \(error)")
      }
    }
    #expect(recorder.issues.isEmpty)
  }

  @Test func stillReportsOtherRefusalsOncePerModelAndVersionAcrossCopies() {
    let recorder = Recorder()
    let store = recorder.store
    let copy = store
    func load(_ store: VersionedStore, _ text: String) {
      _ = try? store.load(InboxItem.self, from: json(text), location: "inbox/a.json")
    }
    load(store, "not json")
    load(copy, "not json")
    load(store, "not json")
    #expect(recorder.issues.count == 1)
    load(copy, #"{"version": null}"#)
    #expect(recorder.issues.count == 2)
    guard case .notJSON(let model, let location, _) = recorder.issues[0] else {
      Issue.record("expected notJSON, got \(recorder.issues[0])")
      return
    }
    #expect((model, location) == ("InboxItem", "inbox/a.json"))
  }

  @Test(arguments: [
    (#"null"#, "null"), (#""1""#, "“1”"), (#"true"#, "true"), (#"false"#, "false"), (#"-1"#, "-1"),
    (#"1.5"#, "1.5"), (#"1e30"#, "1e+30"), (#"[]"#, "an array"), (#"{}"#, "an object"),
  ])
  func refusesAVersionThatIsNotAWholeNumber(raw: String, shown: String) {
    let recorder = Recorder()
    #expect(throws: VersionedStoreIssue.self) {
      try recorder.store.load(InboxItem.self, from: json(#"{"version": \#(raw), "title": "a"}"#), location: "x")
    }
    guard case .invalidVersion(_, let arrived, _)? = recorder.issues.first else {
      Issue.record("expected invalidVersion, got \(recorder.issues)")
      return
    }
    #expect(arrived == shown)
  }

  @Test func reportsDifferentProblemsThatShareAnArrivedValueSeparately() {
    let recorder = Recorder()
    let store = recorder.store
    // Each pair arrives as the same text, "1" and "0", but is a different problem.
    let loads: [() -> Void] = [
      { _ = try? store.load(ThrowingV1.self, from: json(#"{"version": 1, "title": 4}"#), location: "x") },
      { _ = try? store.load(ThrowingV1.self, from: json(#"{"legacy": "x"}"#), location: "x") },
      { _ = try? store.load(StartsAtOneV2.self, from: json(#"{"title": "a"}"#), location: "x") },
      { _ = try? store.load(ThrowingV1.self, from: json(#"{"legacy": 4}"#), location: "x") },
    ]
    for load in loads { load() }
    #expect(recorder.issues.count == 4)
    for load in loads { load() }
    #expect(recorder.issues.count == 4)
  }

  @Test func reportsAMalformedVersionOnceToo() {
    let recorder = Recorder()
    let store = recorder.store
    for _ in 0..<3 { _ = try? store.load(InboxItem.self, from: json(#"{"version": null}"#), location: "x") }
    #expect(recorder.issues.count == 1)
  }

  @Test func readsABareArrayAsVersionZeroAndUpgradesIt() throws {
    let recorder = Recorder()
    let list = try recorder.store.load(ListV1.self, from: json("[1, 2, 3]"), location: "x")
    #expect(list.items == [1, 2, 3])
    #expect(recorder.issues.isEmpty)
  }

  @Test func readsABareScalarAsVersionZeroAndUpgradesIt() throws {
    let recorder = Recorder()
    let count = try recorder.store.load(CountV1.self, from: json("7"), location: "x")
    #expect(count.count == 7)
    #expect(recorder.issues.isEmpty)
  }

  @Test(arguments: ["[1, 2]", "3", #""text""#, "null", "true"])
  func refusesATopLevelThatIsNotAnObjectAsOlderWhenThereIsNoVersionZero(text: String) {
    let recorder = Recorder()
    #expect(throws: VersionedStoreIssue.self) {
      try recorder.store.load(StartsAtOneV2.self, from: json(text), location: "x")
    }
    guard case .olderVersion(_, let oldest, let arrived, _)? = recorder.issues.first else {
      Issue.record("expected olderVersion, got \(recorder.issues)")
      return
    }
    #expect((oldest, arrived) == (1, 0))
  }

  @Test func refusesBytesThatAreNotJSON() {
    let recorder = Recorder()
    #expect(throws: VersionedStoreIssue.self) {
      try recorder.store.load(InboxItem.self, from: json("{nope"), location: "x")
    }
    guard case .notJSON? = recorder.issues.first else {
      Issue.record("expected notJSON, got \(recorder.issues)")
      return
    }
  }

  @Test func refusesAFileOlderThanTheOldestTypeAndReportsIt() {
    let recorder = Recorder()
    #expect(throws: VersionedStoreIssue.self) {
      try recorder.store.load(StartsAtOneV2.self, from: json(#"{"title": "a"}"#), location: "x")
    }
    guard case .olderVersion(_, let oldest, let arrived, _)? = recorder.issues.first else {
      Issue.record("expected olderVersion, got \(recorder.issues)")
      return
    }
    #expect((oldest, arrived) == (1, 0))
  }

  @Test func reportsAFileItsTypeCantDecode() {
    let recorder = Recorder()
    #expect(throws: VersionedStoreIssue.self) {
      try recorder.store.load(InboxItem.self, from: json(#"{"version": 2, "title": 4}"#), location: "x")
    }
    guard case .undecodable(_, let version, _, _)? = recorder.issues.first else {
      Issue.record("expected undecodable, got \(recorder.issues)")
      return
    }
    #expect(version == 2)
  }

  @Test func reportsAThrowingUpgradeStep() {
    let recorder = Recorder()
    #expect(throws: VersionedStoreIssue.self) {
      try recorder.store.load(ThrowingV1.self, from: json(#"{"legacy": "x"}"#), location: "x")
    }
    guard case .upgradeFailed(_, let from, let to, _, let underlying)? = recorder.issues.first else {
      Issue.record("expected upgradeFailed, got \(recorder.issues)")
      return
    }
    #expect((from, to) == (0, 1))
    #expect(underlying is ThrowingV1.Unknown)
  }

  @Test func failsLoudlyWhenPreviousIsNotTheVersionBefore() {
    let recorder = Recorder()
    #expect(throws: VersionedStoreIssue.self) {
      try recorder.store.load(SkippingV3.self, from: json(#"{"version": 3, "title": "a"}"#), location: "x")
    }
    guard case .chainMiswired(let model, _, _, _)? = recorder.issues.first else {
      Issue.record("expected chainMiswired, got \(recorder.issues)")
      return
    }
    #expect(model == "Skipping")
  }

  @Test func namesTheModelWithoutItsVersionSuffix() {
    #expect(VersionedModelName.of(InboxItemV2.self) == "InboxItem")
    #expect(VersionedModelName.of(InboxItemV0.self) == "InboxItem")
    #expect(VersionedModelName.of(VersionZeroOnly.self) == "VersionZeroOnly")
    #expect(VersionedModelName.of(Int.self) == "Int")
  }

  // MARK: kind

  @Test func checksKindFromVersionOneOn() throws {
    let recorder = Recorder()
    let note = try recorder.store.load(NoteV2.self, from: fixtureData("Note", "v1"), location: "x")
    #expect(note.text == "Hello" && !note.pinned)
    for text in [
      #"{"version": 2, "kind": "other", "text": "a", "pinned": true}"#,
      #"{"version": 2, "text": "a", "pinned": true}"#,
      #"{"version": 2, "kind": 4, "text": "a", "pinned": true}"#,
      #"{"version": 1, "kind": "other", "text": "a"}"#,
    ] {
      #expect(throws: VersionedStoreIssue.self) { try recorder.store.load(NoteV2.self, from: json(text), location: "x") }
    }
    guard case .kindMismatch(_, let expected, let arrived, _)? = recorder.issues.first else {
      Issue.record("expected kindMismatch, got \(recorder.issues)")
      return
    }
    #expect((expected, arrived) == ("note", "“other”"))
  }

  @Test func keepsAKindFieldOfItsOwnWhenTheModelHasNoKind() throws {
    let model = try Recorder().store.load(
      OwnKindKeyV1.self, from: json(#"{"version": 1, "kind": "mine"}"#), location: "x")
    #expect(model.kind == "mine")
  }

  @Test func stripsVersionAndKindBeforeTheModelDecodes() throws {
    let model = try Recorder().store.load(
      StrictV1.self, from: json(#"{"version": 1, "kind": "strict", "title": "a"}"#), location: "x")
    #expect(model.title == "a")
  }

  // MARK: save

  @Test func refusesToSaveVersionZero() {
    let recorder = Recorder()
    #expect(throws: VersionedStoreIssue.self) { try recorder.store.save(VersionZeroOnly(title: "a")) }
    guard case .cannotSave? = recorder.issues.first else {
      Issue.record("expected cannotSave, got \(recorder.issues)")
      return
    }
  }

  @Test func refusesToSaveAModelThatIsNotAnObject() {
    let recorder = Recorder()
    #expect(throws: VersionedStoreIssue.self) { try recorder.store.save(ArrayModelV1(items: [1])) }
    guard case .cannotSave? = recorder.issues.first else {
      Issue.record("expected cannotSave, got \(recorder.issues)")
      return
    }
  }

  @Test func refusesToSaveAModelWithAVersionKeyOfItsOwn() {
    #expect(throws: VersionedStoreIssue.self) { try Recorder().store.save(HasVersionKeyV1(version: 9)) }
  }

  @Test func refusesToSaveAModelWithAKindKeyWhenItHasAKind() {
    #expect(throws: VersionedStoreIssue.self) { try Recorder().store.save(HasKindKeyV1(kind: "x")) }
  }

  @Test func savesAKindFieldOfItsOwnWhenTheModelHasNoKind() throws {
    let bytes = try Recorder().store.save(OwnKindKeyV1(kind: "mine"))
    #expect(String(decoding: bytes, as: UTF8.self) == "{\n  \"kind\": \"mine\",\n  \"version\": 1\n}\n")
  }

  @Test func refusesToSaveANumberJavaScriptCantReadBack() {
    #expect(throws: VersionedStoreIssue.self) { try Recorder().store.save(BigIntV1(value: UInt64.max)) }
    #expect(throws: VersionedStoreIssue.self) { try Recorder().store.save(BigNumberV1(value: .nan)) }
  }

  @Test(arguments: [1e16, 1152921504606846976.0, 1e21, 9007199254740992.0])
  func savesAndLoadsALargeDoubleField(value: Double) throws {
    let store = Recorder().store
    let bytes = try store.save(BigNumberV1(value: value))
    #expect(try store.load(BigNumberV1.self, from: bytes, location: "x").value == value)
  }

  @Test(arguments: ["12345678901234567.89", "0.1234567890123456789"])
  func refusesToSaveADecimalAFloatingPointNumberWouldRound(text: String) throws {
    let value = try #require(Decimal(string: text))
    let recorder = Recorder()
    #expect(throws: VersionedStoreIssue.self) { try recorder.store.save(DecimalFieldV1(value: value)) }
    guard case .cannotSave(_, _, _, let underlying?)? = recorder.issues.first else {
      Issue.record("expected cannotSave with a cause, got \(recorder.issues)")
      return
    }
    #expect("\(underlying)".contains(text.prefix(17)))
  }

  @Test(arguments: ["12345678901234567.89", "0.1234567890123456789", "1234567.123456789012345678"])
  func refusesADecimalTokenADoubleWouldRound(token: String) {
    #expect(throws: DecodingError.self) { try JSONValue.parse(Data(token.utf8), mode: .modelEncoding) }
  }

  @Test(arguments: ["1.5", "0.1", "1e+21", "1.7976931348623157e308", "5e-324", "0.30000000000000004"])
  func acceptsADecimalTokenADoubleHoldsExactly(token: String) throws {
    #expect(throws: Never.self) { try JSONValue.parse(Data(token.utf8), mode: .modelEncoding) }
  }

  @Test func savesAndLoadsADecimalThatADoubleHoldsExactly() throws {
    let store = Recorder().store
    let value = try #require(Decimal(string: "1.5"))
    let bytes = try store.save(DecimalFieldV1(value: value))
    #expect(String(decoding: bytes, as: UTF8.self) == "{\n  \"value\": 1.5,\n  \"version\": 1\n}\n")
    #expect(try store.load(DecimalFieldV1.self, from: bytes, location: "x").value == value)
  }

  @Test(arguments: [1e21, 5e-324, 1.7976931348623157e308, 0.1, 0.30000000000000004, 1e-7, 1e-130, 3e165])
  func savesADoubleFieldWhoseDigitsADecimalWouldReadDifferently(value: Double) throws {
    let store = Recorder().store
    let bytes = try store.save(BigNumberV1(value: value))
    #expect(try store.load(BigNumberV1.self, from: bytes, location: "x").value == value)
  }

  @Test func loadsAWholeNumberBeyondTheSafeLimitIntoAnIntField() throws {
    let model = try Recorder().store.load(
      BigIntFieldV1.self, from: json(#"{"version": 1, "value": 9007199254740993}"#), location: "x")
    #expect(model.value == 9_007_199_254_740_993)
  }

  @Test(arguments: [Int64(1) << 60, Int64(1) << 62, -(Int64(1) << 60)])
  func refusesToSaveAnIntegerFieldJavaScriptWouldRound(value: Int64) {
    #expect(throws: VersionedStoreIssue.self) { try Recorder().store.save(BigIntFieldV1(value: value)) }
  }

  @Test func refusesToSaveAWholeNumberBeyondTheSafeLimit() {
    #expect(throws: VersionedStoreIssue.self) {
      try Recorder().store.save(BigIntFieldV1(value: 9_007_199_254_740_993))
    }
  }
}

private struct FeedLinkV1: VersionedModel, Equatable {
  struct Entry: Codable, Equatable {
    var name: String
    var scores: [Double]
  }

  static let version = 1
  static let kind: String? = nil
  var title: String
  var entries: [Entry]
  var extra: [String: [String]]
  var empty: [String]
}

@Suite struct CompactLayoutTests {
  private let model = FeedLinkV1(
    title: "Say \"hi\"\n", entries: [.init(name: "a", scores: [1, 2.5])], extra: ["k": ["x", "y"]], empty: [])

  @Test func savesCompactBytes() throws {
    let bytes = try Recorder().store.save(model, layout: .compact)
    #expect(
      String(decoding: bytes, as: UTF8.self)
        == #"{"empty":[],"entries":[{"name":"a","scores":[1,2.5]}],"extra":{"k":["x","y"]},"title":"Say \"hi\"\n","version":1}"#
    )
  }

  @Test func loadsCompactBytesBackToAnEqualModel() throws {
    let store = Recorder().store
    let loaded = try store.load(FeedLinkV1.self, from: store.save(model, layout: .compact), location: "test")
    #expect(loaded == model)
  }

  @Test func defaultSaveStaysPretty() throws {
    let store = Recorder().store
    #expect(try store.save(model) == store.save(model, layout: .pretty))
    #expect(String(decoding: try store.save(model), as: UTF8.self).hasSuffix("}\n"))
  }

  @Test func compactEqualsPrettyWithoutWhitespaceOutsideStrings() throws {
    let url = try #require(Bundle.module.url(forResource: "Conformance/input", withExtension: "json"))
    let value = try JSONValue.parse(Data(contentsOf: url), mode: .file)
    let pretty = String(decoding: try CanonicalJSON.data(for: value), as: UTF8.self)
    let compact = String(decoding: try CanonicalJSON.data(for: value, layout: .compact), as: UTF8.self)
    var stripped = ""
    var inString = false
    var escaped = false
    for character in pretty {
      if inString {
        stripped.append(character)
        if escaped {
          escaped = false
        } else if character == "\\" {
          escaped = true
        } else if character == "\"" {
          inString = false
        }
      } else if character == "\"" {
        inString = true
        stripped.append(character)
      } else if !character.isWhitespace {
        stripped.append(character)
      }
    }
    #expect(compact == stripped)
  }
}
