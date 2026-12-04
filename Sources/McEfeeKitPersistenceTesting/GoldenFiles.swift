import Foundation
import os

@_spi(GoldenFiles) import McEfeeKitPersistence

/// Every golden-file problem found in one folder. One error lists them all, so a failing run shows the whole job.
public struct GoldenFileFailure: Error, CustomStringConvertible, LocalizedError {
  public let model: String
  public let directory: URL
  public let failures: [String]

  public var description: String {
    "`\(model)` golden files in \(directory.path) have \(failures.count) problem\(failures.count == 1 ? "" : "s"):\n"
      + failures.map { "- \($0)" }.joined(separator: "\n")
  }

  public var errorDescription: String? { description }
}

/// Checks a model's saved files, which live in `directory` as `v<N>.json` and `v<N>-<case>.json`. It works from
/// the files, not the types:
/// - every file's version has a type in the chain, and every type has at least one file;
/// - every file reads back through its own version's type and matches byte for byte;
/// - every file loads and upgrades to `Current`.
///
/// It takes no testing framework, so Swift Testing and XCTest can both call it: it throws one error, and the test
/// fails on it.
public func verifyGoldenFiles<Current: VersionedModel>(for _: Current.Type, in directory: URL) throws {
  let model = GoldenFileSupport.modelName(of: Current.self)
  var failures: [String] = []

  let chain: [any VersionedModel.Type]
  do {
    chain = try GoldenFileSupport.chain(of: Current.self)
  } catch {
    throw GoldenFileFailure(model: model, directory: directory, failures: ["\(error)"])
  }
  let chainVersions = Set(chain.map { $0.version })

  let names: [String]
  do {
    names = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
  } catch {
    throw GoldenFileFailure(
      model: model, directory: directory,
      failures: ["The folder can’t be read; create it and add a `v<N>.json` per version: \(error.localizedDescription)"])
  }

  let reports = Collected()
  let store = VersionedStore(report: { reports.add($0) })
  var versionsWithFiles: Set<Int> = []

  for name in names where !name.hasPrefix(".") {
    guard let fileVersion = version(inFileName: name) else {
      failures.append("\(name): the name should be `v<N>.json` or `v<N>-<case>.json`.")
      continue
    }
    versionsWithFiles.insert(fileVersion)
    let url = directory.appendingPathComponent(name)
    let data: Data
    do {
      data = try Data(contentsOf: url)
    } catch {
      failures.append("\(name): can’t be read: \(error.localizedDescription)")
      continue
    }

    do {
      let probe = try GoldenFileSupport.version(of: data, model: model, location: name)
      if fileVersion == 0 {
        if probe.hasKey { failures.append("\(name): version 0 is the shape from before versioning, so it has no `version` key.") }
      } else if !probe.isObject {
        failures.append("\(name): version \(fileVersion) is always a JSON object, but the file holds an array or a single value.")
        continue
      } else if probe.version != fileVersion {
        failures.append("\(name): the name says version \(fileVersion), but the file says \(probe.version).")
        continue
      }
    } catch {
      failures.append("\(name): \(error)")
      continue
    }

    if let type = chain.first(where: { $0.version == fileVersion }) {
      do {
        let written = try GoldenFileSupport.roundTrip(type, data: data, model: model, location: name)
        if written != data {
          failures.append("\(name): reading and writing it again changes it.\n\(firstDifference(expected: data, actual: written))")
        }
      } catch {
        failures.append("\(name): can’t be read as version \(fileVersion): \(error)")
      }
      do {
        _ = try store.load(Current.self, from: data, location: name)
      } catch {
        failures.append("\(name): doesn’t load as the current version: \(error)")
      }
    } else {
      failures.append("\(name): `\(model)` has no version \(fileVersion) (it keeps \(chainVersions.sorted().map(String.init).joined(separator: ", "))). Add the type back or delete the file.")
    }
  }

  for version in chainVersions.sorted() where !versionsWithFiles.contains(version) {
    failures.append("`\(model)` version \(version) has no file; add `v\(version).json`.")
  }
  for issue in reports.issues where !failures.contains(where: { $0.contains(issue.description) }) {
    failures.append("\(issue)")
  }
  if !failures.isEmpty { throw GoldenFileFailure(model: model, directory: directory, failures: failures) }
}

private final class Collected: Sendable {
  private let lock = OSAllocatedUnfairLock(initialState: [VersionedStoreIssue]())
  var issues: [VersionedStoreIssue] { lock.withLock { $0 } }
  func add(_ issue: VersionedStoreIssue) { lock.withLock { $0.append(issue) } }
}

private func firstDifference(expected: Data, actual: Data) -> String {
  let expectedLines = String(decoding: expected, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
  let actualLines = String(decoding: actual, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
  for index in 0..<max(expectedLines.count, actualLines.count) {
    let a = index < expectedLines.count ? String(expectedLines[index]) : "(end of file)"
    let b = index < actualLines.count ? String(actualLines[index]) : "(end of file)"
    if a != b { return "  line \(index + 1): the file has `\(a)`, the model writes `\(b)`" }
  }
  return "  the bytes differ in line endings or the trailing newline"
}

/// `^v(0|[1-9][0-9]*)(-[A-Za-z0-9._-]+)?\.json$`, written out because the regex literal crashes the compiler here.
private func version(inFileName name: String) -> Int? {
  guard name.hasPrefix("v"), name.hasSuffix(".json") else { return nil }
  let middle = name.dropFirst().dropLast(".json".count)
  let digits = middle.prefix { $0.isASCII && $0.isNumber }
  guard !digits.isEmpty, digits == "0" || digits.first != "0" else { return nil }
  let rest = middle.dropFirst(digits.count)
  if !rest.isEmpty {
    guard rest.first == "-", rest.count > 1 else { return nil }
    let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-")
    guard rest.dropFirst().allSatisfy(allowed.contains) else { return nil }
  }
  return Int(digits)
}
