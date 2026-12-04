import Foundation

enum VersionedModelName {
  /// The model's name without its `V<digits>` suffix, so `InboxItemV2` reads as `InboxItem`. Always taken from the
  /// type being loaded, so one model has one name however far its chain is walked.
  static func of(_ type: Any.Type) -> String {
    let name = String(describing: type)
    var base = Substring(name)
    var digits = 0
    while let last = base.last, last.isASCII, last.isNumber {
      base.removeLast()
      digits += 1
    }
    guard digits > 0, base.last == "V", base.count > 1 else { return name }
    base.removeLast()
    return String(base)
  }
}

enum VersionProbe {
  /// A value that isn't an object has nowhere to keep a `version`, so it is version 0: a bare array or scalar saved
  /// before versioning. From version 1 on a saved value is always an object.
  static func version(of value: JSONValue, model: String, location: String) throws -> (version: Int, hasKey: Bool) {
    guard case .object(let object) = value else { return (0, false) }
    return (try version(in: object, model: model, location: location), object["version"] != nil)
  }

  /// A missing key is 0. An integral number at or above 0 is accepted, `1.0` included, because JavaScript can't tell
  /// it from `1`. Everything else is refused.
  static func version(in object: [String: JSONValue], model: String, location: String) throws -> Int {
    guard let raw = object["version"] else { return 0 }
    if case .number(let number) = raw, number >= 0, number == number.rounded(), number < 9.2e18 {
      return Int(number)
    }
    throw VersionedStoreIssue.invalidVersion(model: model, arrived: raw.summary, location: location)
  }
}

struct VersionedChain {
  /// Newest first, with each entry's version one below the one before it.
  let types: [any VersionedModel.Type]

  static func make(for current: any VersionedModel.Type, model: String, location: String) throws -> VersionedChain {
    guard current.version >= 0 else {
      throw VersionedStoreIssue.chainMiswired(
        model: model, expected: "a version of 0 or more", arrived: String(current.version), location: location)
    }
    var types: [any VersionedModel.Type] = [current]
    var tip = current
    while let upgraded = tip as? any UpgradedModel.Type {
      let previous = previousType(of: upgraded)
      guard previous.version == tip.version - 1 else {
        throw VersionedStoreIssue.chainMiswired(
          model: model,
          expected: "`\(tip)` version \(tip.version) to follow version \(tip.version - 1)",
          arrived: "`\(previous)` at version \(previous.version)",
          location: location)
      }
      types.append(previous)
      tip = previous
    }
    return VersionedChain(types: types)
  }

  private static func previousType<U: UpgradedModel>(of _: U.Type) -> any VersionedModel.Type {
    U.Previous.self
  }

  /// Decodes from the parsed value rather than the original bytes, so what was stripped stays stripped.
  static func decode<M: VersionedModel>(_: M.Type, from value: JSONValue) throws -> any VersionedModel {
    try JSONDecoder().decode(M.self, from: JSONEncoder().encode(value))
  }

  static func upgrade<U: UpgradedModel>(
    _: U.Type, from previous: any VersionedModel, model: String, location: String
  ) throws -> any VersionedModel {
    guard let typed = previous as? U.Previous else {
      throw VersionedStoreIssue.chainMiswired(
        model: model, expected: "`\(U.Previous.self)`", arrived: "`\(type(of: previous))`", location: location)
    }
    return try U(upgrading: typed)
  }

  /// What a file carries around the model's own fields, and what the saved version's type expects of it.
  static func envelope(
    of value: JSONValue, for type: any VersionedModel.Type, version: Int, model: String, location: String
  ) throws -> JSONValue {
    // A bare array or scalar is version 0 and reaches its decoder exactly as it arrived.
    guard case .object(let object) = value else { return value }
    var stripped = object
    stripped["version"] = nil
    // Version 0 is the shape from before versioning, so a `kind` there is the legacy decoder's to read.
    guard version >= 1, let expected = type.kind else { return .object(stripped) }
    let arrived: String
    switch object["kind"] {
    case nil: arrived = "no kind"
    case .string(let value): arrived = "“\(value)”"
    case .some(let other): arrived = other.summary
    }
    guard arrived == "“\(expected)”" else {
      throw VersionedStoreIssue.kindMismatch(model: model, expected: expected, arrived: arrived, location: location)
    }
    stripped["kind"] = nil
    return .object(stripped)
  }
}

enum CanonicalForm {
  /// The model's canonical bytes. From version 1 on, `version` (and `kind`, where there is one) is added; version 0
  /// is the shape from before versioning, so it is written without either, and only golden files do that.
  static func data<M: VersionedModel>(
    for model: M, addingEnvelope: Bool, layout: VersionedStore.Layout = .pretty
  ) throws -> Data {
    let name = VersionedModelName.of(M.self)
    if addingEnvelope && M.version == 0 {
      throw VersionedStoreIssue.cannotSave(
        model: name, expected: "a version above 0, since nothing writes the shape from before versioning",
        arrived: "version 0", underlying: nil)
    }
    let value: JSONValue
    do {
      value = try JSONValue.parse(JSONEncoder().encode(model), mode: .modelEncoding)
    } catch {
      throw VersionedStoreIssue.cannotSave(
        model: name, expected: "a model that encodes to JSON JavaScript can read back", arrived: "an encoding error",
        underlying: error)
    }
    var written = value
    if addingEnvelope {
      guard case .object(var object) = value else {
        throw VersionedStoreIssue.cannotSave(
          model: name, expected: "a model that encodes to an object", arrived: value.summary, underlying: nil)
      }
      guard object["version"] == nil else {
        throw VersionedStoreIssue.cannotSave(
          model: name, expected: "a model with no `version` key of its own", arrived: "a `version` key",
          underlying: nil)
      }
      object["version"] = .number(Double(M.version))
      if let kind = M.kind {
        guard object["kind"] == nil else {
          throw VersionedStoreIssue.cannotSave(
            model: name, expected: "a model with no `kind` key of its own", arrived: "a `kind` key", underlying: nil)
        }
        object["kind"] = .string(kind)
      }
      written = .object(object)
    }
    do {
      return try CanonicalJSON.data(for: written, layout: layout)
    } catch {
      throw VersionedStoreIssue.cannotSave(
        model: name, expected: "numbers JSON can hold", arrived: "\(error)", underlying: nil)
    }
  }
}

/// What the golden-file helper needs from the store's internals, kept out of the public surface.
@_spi(GoldenFiles)
public enum GoldenFileSupport {
  public static func modelName(of type: any VersionedModel.Type) -> String {
    VersionedModelName.of(type)
  }

  /// The chain from `current` back to its oldest type, newest first.
  public static func chain(of current: any VersionedModel.Type) throws -> [any VersionedModel.Type] {
    try VersionedChain.make(for: current, model: VersionedModelName.of(current), location: "the model’s chain").types
  }

  /// The version a file carries, and whether it has a `version` key at all.
  public static func version(of data: Data, model: String, location: String) throws -> (
    version: Int, hasKey: Bool, isObject: Bool
  ) {
    let value = try JSONValue.parse(data, mode: .file)
    let probe = try VersionProbe.version(of: value, model: model, location: location)
    var isObject = false
    if case .object = value { isObject = true }
    return (probe.version, probe.hasKey, isObject)
  }

  /// Decodes a file at its own version's type and writes it back in canonical form.
  public static func roundTrip(_ type: any VersionedModel.Type, data: Data, model: String, location: String) throws
    -> Data
  {
    try roundTrip(of: type, data: data, model: model, location: location)
  }

  private static func roundTrip<M: VersionedModel>(of _: M.Type, data: Data, model: String, location: String) throws
    -> Data
  {
    let value = try JSONValue.parse(data, mode: .file)
    let version = try VersionProbe.version(of: value, model: model, location: location).version
    let stripped = try VersionedChain.envelope(of: value, for: M.self, version: version, model: model, location: location)
    let decoded = try VersionedChain.decode(M.self, from: stripped)
    return try CanonicalForm.data(for: decoded as! M, addingEnvelope: M.version > 0)
  }
}
