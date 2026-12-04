import Foundation

/// A model as it was saved at one version. Types don’t store `version`; the store writes and reads it.
public protocol VersionedModel: Codable {
  static var version: Int { get }
  /// A name for the kind of file, where a format has one. Checked from version 1 on; the store writes and reads it.
  static var kind: String? { get }
}

extension VersionedModel {
  public static var kind: String? { nil }
}

/// A version that has an older one before it. `Previous.version` must be `version - 1`.
public protocol UpgradedModel: VersionedModel {
  associatedtype Previous: VersionedModel
  init(upgrading previous: Previous) throws
}
