# ``McEfeeKitPersistenceTesting``

Checks a model’s golden files against its version chain.

## Overview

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

## Topics

### Golden files

- ``verifyGoldenFiles(for:in:)``
- ``GoldenFileFailure``
