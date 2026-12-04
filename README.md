# McEfeeKit

A collection of Swift bits to share between my projects. You don't want to use this.

## McEfeeKitPersistence

Saves a model as JSON with a top-level `version`, and loads any older version by upgrading it one step at a time. A file from a newer build is reported and refused, not read.

Keep each shipped version as its own type. The newest one says how to upgrade from the one before it, and the app uses a typealias so only the newest appears in app code.

```swift
import McEfeeKitPersistence

struct InboxItemV1: VersionedModel {
  static let version = 1
  static let kind: String? = nil
  var title: String
}

struct InboxItemV2: UpgradedModel {
  static let version = 2
  static let kind: String? = nil
  var title: String
  var isDone: Bool

  init(upgrading previous: InboxItemV1) throws {
    title = previous.title
    isDone = false
  }
}

typealias InboxItem = InboxItemV2
```

Build one store when the app starts and pass it down. `report` has no default, so a store always says where problems go, such as your crash reporter.

```swift
let store = VersionedStore(report: { issue in crashReporter.capture(issue.description) })

let data = try store.save(item)
let item = try store.load(InboxItem.self, from: data, location: "inbox/\(id).json")
```

A file with no `version` key is version 0, the shape from before versioning. Give it a type with `version = 0` only if you need to read those files; nothing saves version 0. A top-level array or scalar has nowhere to keep `version`, so it is version 0 too: its type decodes it exactly as it arrived, and the step up to version 1 wraps it in an object. With no version 0 type, it is refused as an older version. `save` always writes an object, so a model that encodes to a bare array is refused; wrap it in a struct.

Every model declares `static let kind: String? = nil`, or a name such as `static let kind: String? = "inbox-item"` when its files carry a `kind` key. It is checked from version 1 on. There is no default, so a missing `?` fails to compile instead of silently dropping the check.

`save` writes one canonical form: keys sorted by UTF-16 code unit, two-space indent, and strings and numbers as `JSON.stringify` writes them. A golden file compares byte for byte, and the JavaScript package writes the same bytes. Two limits come with it. Swift can’t hold a lone surrogate in a string. `JSONDecoder` also merges keys that differ only by Unicode normalization.

### Golden files

Keep one saved file per version in `Fixtures/<Model>/`, plus one per enum case or union arm that changes the shape:

```
Tests/MyAppTests/Fixtures/InboxItem/v1.json
Tests/MyAppTests/Fixtures/InboxItem/v2.json
Tests/MyAppTests/Fixtures/InboxItem/v2-done.json
```

Copy the folder into the test bundle with `.copy("Fixtures")`, and call the helper from `McEfeeKitPersistenceTesting`. It works from the files, throws one error that lists every problem, and needs neither Swift Testing nor XCTest.

```swift
import McEfeeKitPersistenceTesting

@Test func inboxItemGoldenFiles() throws {
  let folder = try #require(Bundle.module.url(forResource: "Fixtures/InboxItem", withExtension: nil))
  try verifyGoldenFiles(for: InboxItem.self, in: folder)
}
```

It checks that every file’s name matches its `version`, every file has a type and every type has a file, every file reads and writes back to the same bytes at its own version, and every file loads as the current type. Never edit a shipped file; add the next version’s.
