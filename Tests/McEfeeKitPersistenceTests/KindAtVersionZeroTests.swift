import Foundation
import Testing

@testable import McEfeeKitPersistence

@Suite struct KindAtVersionZeroTests {
  @Test func leavesALegacyKindForTheVersionZeroDecoder() throws {
    let recorder = Recorder()
    let data = Data(#"{"kind": "legacy-thing", "name": "a"}"#.utf8)
    let thing = try recorder.store.load(ThingV1.self, from: data, location: "x")
    #expect(thing.name == "a")
    #expect(thing.legacyKind == "legacy-thing")
    #expect(recorder.issues.isEmpty)
  }
}
