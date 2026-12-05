import Foundation
import os

/// Loads and saves versioned models. Build one per app and pass it down.
public struct VersionedStore: Sendable {
  private let reporter: Reporter

  /// No default: a store always says where problems go. `report` gets every issue except `newerVersion`.
  public init(report: @escaping @Sendable (VersionedStoreIssue) -> Void) {
    reporter = Reporter(report: report)
  }

  /// Reads `version` (missing is 0, and so is a top-level array or scalar), decodes that version’s type, and upgrades it step by step to `Current`.
  /// `location` names the file or column in errors.
  /// Throws `VersionedStoreIssue.newerVersion` for a file from a newer build without calling `report`; catch it and ask the person to update.
  /// Every other issue is reported, once per launch, and thrown.
  public func load<Current: VersionedModel>(
    _: Current.Type,
    from data: Data,
    location: String
  ) throws -> Current {
    let model = VersionedModelName.of(Current.self)
    do {
      let chain = try VersionedChain.make(for: Current.self, model: model, location: location)
      let value: JSONValue
      do {
        value = try JSONValue.parse(data, mode: .file)
      } catch {
        throw VersionedStoreIssue.notJSON(model: model, location: location, underlying: error)
      }
      let arrived = try VersionProbe.version(of: value, model: model, location: location).version
      guard arrived <= Current.version else {
        throw VersionedStoreIssue.newerVersion(
          model: model, supported: Current.version, arrived: arrived, location: location)
      }
      guard let index = chain.types.firstIndex(where: { $0.version == arrived }) else {
        throw VersionedStoreIssue.olderVersion(
          model: model, oldest: chain.types.last?.version ?? Current.version, arrived: arrived, location: location)
      }
      let stripped = try VersionedChain.envelope(
        of: value, for: chain.types[index], version: arrived, model: model, location: location)
      var current: any VersionedModel
      do {
        current = try VersionedChain.decode(chain.types[index], from: stripped)
      } catch {
        throw VersionedStoreIssue.undecodable(model: model, version: arrived, location: location, underlying: error)
      }
      for step in stride(from: index - 1, through: 0, by: -1) {
        // Every step above the oldest type is an `UpgradedModel`, which the chain check already established.
        guard let upgraded = chain.types[step] as? any UpgradedModel.Type else { continue }
        do {
          current = try VersionedChain.upgrade(upgraded, from: current, model: model, location: location)
        } catch let issue as VersionedStoreIssue {
          throw issue
        } catch {
          throw VersionedStoreIssue.upgradeFailed(
            model: model, from: chain.types[step + 1].version, to: chain.types[step].version,
            location: location, underlying: error)
        }
      }
      guard let result = current as? Current else {
        // Unreachable while the chain checks hold; a loud failure beats a silent wrong type.
        throw VersionedStoreIssue.chainMiswired(
          model: model, expected: "`\(model)`", arrived: "\(type(of: current))", location: location)
      }
      return result
    } catch let issue as VersionedStoreIssue {
      if issue.isReported { reporter.send(issue) }
      throw issue
    }
  }

  /// How `save` lays out the canonical bytes. Keys, numbers, and strings are the same either way.
  public enum Layout: Sendable {
    /// Two-space indent and a trailing newline. Files on disk and golden files always use this.
    case pretty
    /// No whitespace at all, for payloads that live in a URL, where every byte counts.
    case compact
  }

  /// Encodes `model`, adds its `version` key, and writes the canonical form, so a golden file compares byte for byte.
  public func save<Model: VersionedModel>(_ model: Model, layout: Layout = .pretty) throws -> Data {
    do {
      return try CanonicalForm.data(for: model, addingEnvelope: true, layout: layout)
    } catch let issue as VersionedStoreIssue {
      reporter.send(issue)
      throw issue
    }
  }
}

extension VersionedStore {
  /// Guards the set of reports already sent. Copies of a store share one, so the dedupe holds across them.
  private final class Reporter: Sendable {
    private struct Key: Hashable {
      let model: String
      let caseName: String
      let arrived: String
    }

    private let report: @Sendable (VersionedStoreIssue) -> Void
    private let sent = OSAllocatedUnfairLock(initialState: Set<Key>())

    init(report: @escaping @Sendable (VersionedStoreIssue) -> Void) {
      self.report = report
    }

    func send(_ issue: VersionedStoreIssue) {
      let key = Key(model: issue.model, caseName: issue.caseName, arrived: issue.arrived)
      let isNew = sent.withLock { $0.insert(key).inserted }
      // Outside the lock, so a slow or re-entrant report can't block other loads.
      if isNew { report(issue) }
    }
  }
}
