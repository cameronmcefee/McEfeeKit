import Foundation

/// What the store refused, thrown to the caller and, except for `newerVersion`, reported through `VersionedStore`’s `report` closure.
/// Every case names what was expected, what arrived, and where.
public enum VersionedStoreIssue: Error, Sendable, CustomStringConvertible, LocalizedError {
  /// The file is newer than the newest type this build keeps. Thrown but not reported: the app should catch it and ask the person to update.
  case newerVersion(model: String, supported: Int, arrived: Int, location: String)
  /// The `version` key isn’t a whole number at or above 0.
  case invalidVersion(model: String, arrived: String, location: String)
  /// The file is older than the oldest type this build keeps.
  case olderVersion(model: String, oldest: Int, arrived: Int, location: String)
  /// The file’s `kind` isn’t the one its version’s type expects.
  case kindMismatch(model: String, expected: String, arrived: String, location: String)
  /// The bytes aren’t JSON this build can read.
  case notJSON(model: String, location: String, underlying: any Error)
  /// The saved version’s type couldn’t decode the file.
  case undecodable(model: String, version: Int, location: String, underlying: any Error)
  /// An upgrade step threw.
  case upgradeFailed(model: String, from: Int, to: Int, location: String, underlying: any Error)
  /// A type’s `Previous` isn’t the version before it, which is a mistake in the app’s types.
  case chainMiswired(model: String, expected: String, arrived: String, location: String)
  /// A model that can’t be written in the saved form.
  case cannotSave(model: String, expected: String, arrived: String, underlying: (any Error)?)

  public var description: String {
    switch self {
    case .newerVersion(let model, let supported, let arrived, let location):
      "`\(model)` version \(arrived) is newer than this build reads (up to \(supported)), in \(location)."
    case .invalidVersion(let model, let arrived, let location):
      "`\(model)` needs a version that is a whole number at or above 0, but got \(arrived), in \(location)."
    case .olderVersion(let model, let oldest, let arrived, let location):
      "`\(model)` version \(arrived) is older than the oldest this build reads (\(oldest)), in \(location)."
    case .kindMismatch(let model, let expected, let arrived, let location):
      "`\(model)` needs kind “\(expected)”, but got \(arrived), in \(location)."
    case .notJSON(let model, let location, let underlying):
      "`\(model)` needs JSON this build can read, but \(location) isn’t: \(underlying)"
    case .undecodable(let model, let version, let location, let underlying):
      "`\(model)` version \(version) couldn’t be read from \(location): \(underlying)"
    case .upgradeFailed(let model, let from, let to, let location, let underlying):
      "`\(model)` couldn’t upgrade from version \(from) to \(to), in \(location): \(underlying)"
    case .chainMiswired(let model, let expected, let arrived, let location):
      "`\(model)` needs \(expected), but got \(arrived), in \(location)."
    case .cannotSave(let model, let expected, let arrived, let underlying):
      "`\(model)` needs \(expected) to be saved, but got \(arrived)." + (underlying.map { " \($0)" } ?? "")
    }
  }

  public var errorDescription: String? { description }

  /// Whether the store passes this issue to `report`. Exhaustive on purpose, so a new case has to decide.
  var isReported: Bool {
    switch self {
    // A newer file means the person hasn't updated yet, which isn't a bug to report.
    case .newerVersion: false
    case .invalidVersion, .olderVersion, .kindMismatch, .notJSON, .undecodable, .upgradeFailed, .chainMiswired,
      .cannotSave:
      true
    }
  }

  var model: String {
    switch self {
    case .newerVersion(let model, _, _, _), .invalidVersion(let model, _, _), .olderVersion(let model, _, _, _),
      .notJSON(let model, _, _), .kindMismatch(let model, _, _, _),
      .undecodable(let model, _, _, _), .upgradeFailed(let model, _, _, _, _),
      .chainMiswired(let model, _, _, _), .cannotSave(let model, _, _, _):
      model
    }
  }

  /// Part of the dedupe key, so different problems that happen to share an arrived value, such as `undecodable` at
  /// version 1 and `upgradeFailed` from version 1, are each reported.
  var caseName: String {
    switch self {
    case .newerVersion: "newerVersion"
    case .invalidVersion: "invalidVersion"
    case .olderVersion: "olderVersion"
    case .kindMismatch: "kindMismatch"
    case .notJSON: "notJSON"
    case .undecodable: "undecodable"
    case .upgradeFailed: "upgradeFailed"
    case .chainMiswired: "chainMiswired"
    case .cannotSave: "cannotSave"
    }
  }

  /// The version, or the offending value, that arrived. Repeats of one problem with one model and arrival are
  /// reported once.
  var arrived: String {
    switch self {
    case .newerVersion(_, _, let arrived, _), .olderVersion(_, _, let arrived, _): String(arrived)
    case .invalidVersion(_, let arrived, _), .kindMismatch(_, _, let arrived, _),
      .chainMiswired(_, _, let arrived, _), .cannotSave(_, _, let arrived, _):
      arrived
    case .undecodable(_, let version, _, _): String(version)
    case .upgradeFailed(_, let from, _, _, _): String(from)
    case .notJSON: "not JSON"
    }
  }
}
