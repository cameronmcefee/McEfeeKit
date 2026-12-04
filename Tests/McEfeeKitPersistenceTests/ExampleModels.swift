import Foundation

import McEfeeKitPersistence

/// The shape from before versioning.
struct InboxItemV0: VersionedModel {
  static let version = 0
  static let kind: String? = nil
  var title: String
}

struct InboxItemV1: UpgradedModel {
  static let version = 1
  static let kind: String? = nil
  var title: String
  var isDone: Bool

  init(title: String, isDone: Bool) {
    self.title = title
    self.isDone = isDone
  }

  init(upgrading previous: InboxItemV0) throws {
    self.init(title: previous.title, isDone: false)
  }
}

struct InboxItemV2: UpgradedModel {
  static let version = 2
  static let kind: String? = nil
  var title: String
  var isDone: Bool
  var tags: [String]

  init(title: String, isDone: Bool, tags: [String]) {
    self.title = title
    self.isDone = isDone
    self.tags = tags
  }

  init(upgrading previous: InboxItemV1) throws {
    self.init(title: previous.title, isDone: previous.isDone, tags: [])
  }
}

typealias InboxItem = InboxItemV2

struct NoteV1: VersionedModel {
  static let version = 1
  static let kind: String? = "note"
  var text: String
}

struct NoteV2: UpgradedModel {
  static let version = 2
  static let kind: String? = "note"
  var text: String
  var pinned: Bool

  init(text: String, pinned: Bool) {
    self.text = text
    self.pinned = pinned
  }

  init(upgrading previous: NoteV1) throws {
    self.init(text: previous.text, pinned: false)
  }
}

struct ThrowingV0: VersionedModel {
  static let version = 0
  static let kind: String? = nil
  var legacy: String
}

struct ThrowingV1: UpgradedModel {
  static let version = 1
  static let kind: String? = nil
  var title: String

  struct Unknown: Error {}

  init(upgrading previous: ThrowingV0) throws {
    throw Unknown()
  }
}

/// A chain whose `Previous` skips a version.
struct SkippingV3: UpgradedModel {
  static let version = 3
  static let kind: String? = nil
  var title: String
  init(upgrading previous: InboxItemV1) throws { title = previous.title }
}

/// A chain that starts at version 1, with no version 0 type.
struct StartsAtOneV1: VersionedModel {
  static let version = 1
  static let kind: String? = nil
  var title: String
}

struct StartsAtOneV2: UpgradedModel {
  static let version = 2
  static let kind: String? = nil
  var title: String
  init(upgrading previous: StartsAtOneV1) throws { title = previous.title }
}

struct ArrayModelV1: VersionedModel {
  static let version = 1
  static let kind: String? = nil
  var items: [Int]

  func encode(to encoder: any Encoder) throws {
    var container = encoder.unkeyedContainer()
    for item in items { try container.encode(item) }
  }

  init(items: [Int]) { self.items = items }
  init(from decoder: any Decoder) throws {
    var container = try decoder.unkeyedContainer()
    items = []
    while !container.isAtEnd { items.append(try container.decode(Int.self)) }
  }
}

struct HasVersionKeyV1: VersionedModel {
  static let version = 1
  static let kind: String? = nil
  var version: Int
}

struct HasKindKeyV1: VersionedModel {
  static let version = 1
  static let kind: String? = "thing"
  var kind: String
}

struct OwnKindKeyV1: VersionedModel {
  static let version = 1
  static let kind: String? = nil
  var kind: String
}

struct VersionZeroOnly: VersionedModel {
  static let version = 0
  static let kind: String? = nil
  var title: String
}

struct BigNumberV1: VersionedModel {
  static let version = 1
  static let kind: String? = nil
  var value: Double
}

struct BigIntV1: VersionedModel {
  static let version = 1
  static let kind: String? = nil
  var value: UInt64
}

/// Refuses any key it doesn't know, so it fails unless the store strips `version` and `kind` first.
struct StrictV1: VersionedModel {
  static let version = 1
  static let kind: String? = "strict"
  var title: String

  private enum CodingKeys: String, CodingKey { case title }

  init(title: String) { self.title = title }

  init(from decoder: any Decoder) throws {
    let raw = try decoder.container(keyedBy: AnyKey.self)
    guard raw.allKeys.map(\.stringValue) == ["title"] else {
      throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "unexpected keys \(raw.allKeys)"))
    }
    title = try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .title)
  }

  private struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
  }
}

struct BigIntFieldV1: VersionedModel {
  static let version = 1
  static let kind: String? = nil
  var value: Int64
}

struct DecimalFieldV1: VersionedModel {
  static let version = 1
  static let kind: String? = nil
  var value: Decimal
}

/// A list saved as a bare array before versioning.
struct ListV0: VersionedModel {
  static let version = 0
  static let kind: String? = nil
  var items: [Int]

  init(items: [Int]) { self.items = items }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.unkeyedContainer()
    for item in items { try container.encode(item) }
  }

  init(from decoder: any Decoder) throws {
    var container = try decoder.unkeyedContainer()
    items = []
    while !container.isAtEnd { items.append(try container.decode(Int.self)) }
  }
}

struct ListV1: UpgradedModel {
  static let version = 1
  static let kind: String? = nil
  var items: [Int]

  init(upgrading previous: ListV0) throws { items = previous.items }
}

/// A count saved as a bare number before versioning.
struct CountV0: VersionedModel {
  static let version = 0
  static let kind: String? = nil
  var count: Int

  init(count: Int) { self.count = count }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(count)
  }

  init(from decoder: any Decoder) throws {
    count = try decoder.singleValueContainer().decode(Int.self)
  }
}

struct CountV1: UpgradedModel {
  static let version = 1
  static let kind: String? = nil
  var count: Int

  init(upgrading previous: CountV0) throws { count = previous.count }
}

/// The shape from before versioning, whose own `kind` is a legacy marker. It declares the same static kind as its
/// successor, so only the version decides whether the store checks and strips the key.
struct ThingV0: VersionedModel {
  static let version = 0
  static let kind: String? = "thing"
  var kind: String
  var name: String
}

struct ThingV1: UpgradedModel {
  static let version = 1
  static let kind: String? = "thing"
  var name: String
  var legacyKind: String?

  init(upgrading previous: ThingV0) throws {
    name = previous.name
    legacyKind = previous.kind
  }
}
