import Foundation

/// A model as it was saved at one version. Types don’t store `version`; the store writes and reads it.
public protocol VersionedModel: Codable {
  static var version: Int { get }
  /// A name for the kind of file, where a format has one, or `nil`. Checked from version 1 on; the store writes and
  /// reads it. Every model declares it as `static let kind: String? = …`, with no default: `static let kind = "x"`
  /// infers `String`, which a default would let slip past as `nil`, dropping the check without a word.
  static var kind: String? { get }
}

/// A version that has an older one before it. `Previous.version` must be `version - 1`.
public protocol UpgradedModel: VersionedModel {
  associatedtype Previous: VersionedModel
  init(upgrading previous: Previous) throws
}
