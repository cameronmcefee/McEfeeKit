import Foundation
import Testing

import McEfeeKitPersistence
import McEfeeKitPersistenceTesting

@Suite struct GoldenFilesTests {
  private static func fixtures(_ model: String) throws -> URL {
    let url = try #require(Bundle.module.url(forResource: "Fixtures/\(model)", withExtension: nil))
    return url
  }

  /// A folder of fixture files built for one test, never committed.
  private static func folder(_ files: [String: String]) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    for (name, text) in files { try Data(text.utf8).write(to: url.appendingPathComponent(name)) }
    return url
  }

  private static let v0 = "{\n  \"title\": \"a\"\n}\n"
  private static let v1 = "{\n  \"isDone\": false,\n  \"title\": \"a\",\n  \"version\": 1\n}\n"
  private static let v2 = "{\n  \"isDone\": false,\n  \"tags\": [],\n  \"title\": \"a\",\n  \"version\": 2\n}\n"

  private static func failures<M: VersionedModel>(_ type: M.Type, _ files: [String: String]) throws -> [String] {
    let url = try folder(files)
    defer { try? FileManager.default.removeItem(at: url) }
    do {
      try verifyGoldenFiles(for: type, in: url)
      return []
    } catch let failure as GoldenFileFailure {
      return failure.failures
    }
  }

  private static let list0 = "[\n  1,\n  2\n]\n"
  private static let list1 = "{\n  \"items\": [\n    1,\n    2\n  ],\n  \"version\": 1\n}\n"

  @Test func acceptsABareArrayAsVersionZero() throws {
    let found = try Self.failures(ListV1.self, ["v0.json": Self.list0, "v1.json": Self.list1])
    #expect(found.isEmpty)
  }

  @Test func acceptsABareScalarAsVersionZero() throws {
    let found = try Self.failures(
      CountV1.self, ["v0.json": "7\n", "v1.json": "{\n  \"count\": 7,\n  \"version\": 1\n}\n"])
    #expect(found.isEmpty)
  }

  @Test func failsWhenAVersionOneFileIsAnArray() throws {
    let found = try Self.failures(ListV1.self, ["v0.json": Self.list0, "v1.json": Self.list0])
    #expect(found.count == 1)
    #expect((found.first?.hasPrefix("v1.json") ?? false) && (found.first?.contains("always a JSON object") ?? false))
  }

  @Test func failsWhenAnArrayVersionZeroFileIsNotCanonical() throws {
    let found = try Self.failures(ListV1.self, ["v0.json": "[1,2]\n", "v1.json": Self.list1])
    #expect(found.count == 1)
    #expect((found.first?.hasPrefix("v0.json") ?? false) && (found.first?.contains("changes it") ?? false))
  }

  @Test func passesTheShippedFixtures() throws {
    try verifyGoldenFiles(for: ListV1.self, in: Self.fixtures("List"))
    try verifyGoldenFiles(for: CountV1.self, in: Self.fixtures("Count"))
    try verifyGoldenFiles(for: InboxItem.self, in: Self.fixtures("InboxItem"))
    try verifyGoldenFiles(for: NoteV2.self, in: Self.fixtures("Note"))
  }

  @Test func acceptsAGoodFolderAndIgnoresDotfiles() throws {
    let found = try Self.failures(
      InboxItemV2.self,
      ["v0.json": Self.v0, "v1.json": Self.v1, "v2.json": Self.v2, "v2-empty.json": Self.v2, ".DS_Store": "x"])
    #expect(found.isEmpty)
  }

  @Test func listsEveryProblemInOneError() throws {
    let found = try Self.failures(
      InboxItemV2.self,
      [
        "v0.json": Self.v0, "v1.json": Self.v1,
        "v9.json": Self.v2.replacingOccurrences(of: "2", with: "9"), "notes.txt": "x", "v01.json": Self.v0, "v1-.json": Self.v1,
      ])
    #expect(found.count == 5)
    #expect(found.contains { $0.hasPrefix("notes.txt") })
    #expect(found.contains { $0.hasPrefix("v01.json") && $0.contains("name should be") })
    #expect(found.contains { $0.hasPrefix("v1-.json") && $0.contains("name should be") })
    #expect(found.contains { $0.hasPrefix("v9.json") && $0.contains("no version 9") })
    #expect(found.contains { $0.contains("version 2 has no file") })
  }

  @Test func failsWhenTheNameAndTheVersionInsideDisagree() throws {
    let found = try Self.failures(
      InboxItemV2.self, ["v0.json": Self.v0, "v1.json": Self.v1, "v2.json": Self.v2, "v2-b.json": Self.v1])
    #expect(found.count == 1)
    #expect((found.first?.contains("says version 2, but the file says 1") ?? false))
  }

  @Test func failsWhenAVersionZeroFileCarriesAVersion() throws {
    let withVersion = "{\n  \"title\": \"a\",\n  \"version\": 0\n}\n"
    let found = try Self.failures(
      InboxItemV2.self, ["v0.json": withVersion, "v1.json": Self.v1, "v2.json": Self.v2])
    #expect(found.contains { $0.hasPrefix("v0.json") && $0.contains("no `version` key") })
  }

  @Test func failsWhenAFileIsNotCanonical() throws {
    let spaced = "{\"title\": \"a\", \"isDone\": false, \"tags\": [], \"version\": 2}\n"
    let found = try Self.failures(
      InboxItemV2.self, ["v0.json": Self.v0, "v1.json": Self.v1, "v2.json": spaced])
    #expect(found.count == 1)
    #expect((found.first?.hasPrefix("v2.json") ?? false) && (found.first?.contains("changes it") ?? false))
  }

  @Test func failsWhenAFieldIsSilentlyDropped() throws {
    let extra = "{\n  \"extra\": 1,\n  \"isDone\": false,\n  \"tags\": [],\n  \"title\": \"a\",\n  \"version\": 2\n}\n"
    let found = try Self.failures(
      InboxItemV2.self, ["v0.json": Self.v0, "v1.json": Self.v1, "v2.json": extra])
    #expect(found.count == 1)
  }

  @Test func failsWhenAFileCantBeReadAtItsOwnVersion() throws {
    let wrong = "{\n  \"isDone\": 3,\n  \"title\": \"a\",\n  \"version\": 1\n}\n"
    let found = try Self.failures(
      InboxItemV2.self, ["v0.json": Self.v0, "v1.json": wrong, "v2.json": Self.v2])
    #expect(found.contains { $0.hasPrefix("v1.json") })
  }

  @Test func failsWhenTheChainIsMiswired() throws {
    let found = try Self.failures(SkippingV3.self, ["v3.json": "{}\n"])
    #expect(found.count == 1)
    #expect((found.first?.contains("Skipping") ?? false))
  }

  @Test func failsWhenTheFolderIsMissing() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    #expect(throws: GoldenFileFailure.self) { try verifyGoldenFiles(for: InboxItemV2.self, in: url) }
  }

  @Test func failsWhenAFileDoesntUpgradeToTheCurrentVersion() throws {
    let found = try Self.failures(
      ThrowingV1.self,
      ["v0.json": "{\n  \"legacy\": \"x\"\n}\n", "v1.json": "{\n  \"title\": \"a\",\n  \"version\": 1\n}\n"])
    #expect(found.count == 1)
    #expect((found.first?.hasPrefix("v0.json") ?? false) && (found.first?.contains("doesn’t load as the current version") ?? false))
  }

  @Test func failsWhenAFileHasNoTypeAtItsVersion() throws {
    let found = try Self.failures(
      StartsAtOneV2.self,
      ["v0.json": "{\n  \"title\": \"a\"\n}\n", "v1.json": "{\n  \"title\": \"a\",\n  \"version\": 1\n}\n",
        "v2.json": "{\n  \"title\": \"a\",\n  \"version\": 2\n}\n"])
    #expect(found.count == 1)
    #expect((found.first?.contains("no version 0") ?? false))
  }
}
