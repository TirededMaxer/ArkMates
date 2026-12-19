import Foundation

typealias Fields = [String: Any]

// Decode 3.8's big-endian skeleton stream into the same document used by the JSON loader.
// Strings stored by index are one-based. Bone and slot references are zero-based.
final class Binary38 {
  private let bytes: [UInt8]
  private var pos = 0
  private var extended = false
  private var strings = [""], bones = [String](), slots = [String](), skins = [String]()
  private var ik = [String](), transforms = [String](), paths = [String](), audio = [Bool]()
  private var error: PetError { PetError("Spine 3.8 骨骼数据无效（偏移 \(pos)）") }

  init(_ data: Data) { bytes = Array(data) }
  private func byte() throws -> Int {
    guard pos < bytes.count else { throw error }
    defer { pos += 1 }
    return Int(bytes[pos])
  }
  private func skip(_ n: Int) throws {
    guard n >= 0, n <= bytes.count - pos else { throw error }
    pos += n
  }
  private func varint() throws -> Int {
    var value: UInt32 = 0
    for shift in stride(from: 0, through: 28, by: 7) {
      let b = try byte()
      value |= UInt32(b & 127) << shift
      if b < 128 { return Int(Int32(bitPattern: value)) }
    }
    throw error
  }
  private func count(_ limit: Int = 65535) throws -> Int {
    let n = try varint()
    guard n >= 0, n <= limit else { throw error }
    return n
  }
  private func index<T>(_ list: [T]) throws -> T {
    let i = try count()
    guard i < list.count else { throw error }
    return list[i]
  }
  private func text() throws -> String {
    let n = try count(1_048_576)
    if n < 2 { return "" }
    let start = pos
    try skip(n - 1)
    guard let s = String(bytes: bytes[start..<pos], encoding: .utf8) else { throw error }
    return s
  }
  private func ref() throws -> String { try index(strings) }
  private func number() throws -> Float {
    let p = pos
    try skip(4)
    let bits =
      UInt32(bytes[p]) << 24 | UInt32(bytes[p + 1]) << 16 | UInt32(bytes[p + 2]) << 8
      | UInt32(bytes[p + 3])
    let f = Float(bitPattern: bits)
    guard f.isFinite, abs(f) < 1e10 else { throw error }
    return f
  }
  private func values(_ names: String) throws -> Fields {
    var out = Fields()
    for key in names.split(separator: " ") { out[String(key)] = try number() }
    return out
  }
  private func color() throws -> String {
    let p = pos
    try skip(4)
    return bytes[p..<pos].map { String(format: "%02x", $0) }.joined()
  }
  private func points(_ n: Int) throws -> [Float] {
    if try byte() == 0 { return try (0..<n * 2).map { _ in try number() } }
    var result = [Float]()
    for _ in 0..<n {
      let influences = try count(256)
      result.append(Float(influences))
      for _ in 0..<influences {
        result += [Float(try count()), try number(), try number(), try number()]
      }
    }
    return result
  }
  private func shape(_ key: String) throws -> Fields {
    let override = try ref()
    let kind = try byte()
    var result = Fields()
    if [0, 2, 3].contains(kind) {
      let name = try ref()
      result["path"] = name.isEmpty ? (override.isEmpty ? key : override) : name
    }
    switch kind {
    case 0:
      result.merge(try values("rotation x y scaleX scaleY width height")) { $1 }
      result["color"] = try color()
    case 2:
      result["type"] = "mesh"
      result["color"] = try color()
      let n = try count()
      result["uvs"] = try (0..<n * 2).map { _ in try number() }
      result["triangles"] = try (0..<count(500000)).map { _ in try byte() * 256 + byte() }
      result["vertices"] = try points(n)
      _ = try count()
      if extended { try skip(count() * 2 + 8) }
    case 3:
      result["type"] = "linkedmesh"
      result["color"] = try color()
      result["skin"] = try ref()
      result["parent"] = try ref()
      try skip(extended ? 9 : 1)
    case 1, 4, 6:
      result["type"] = [1: "boundingbox", 4: "path", 6: "clipping"][kind]
      if kind == 6 { result["end"] = try index(slots) }
      if kind == 4 {
        result["closed"] = try byte() == 1
        result["constantSpeed"] = try byte() == 1
      }
      let n = try count()
      result["vertexCount"] = n
      result["vertices"] = try points(n)
      if kind == 4 { try skip(n / 3 * 4) }
      if extended { try skip(4) }
    case 5:
      result["type"] = "point"
      try skip(extended ? 16 : 12)
    default: throw error
    }
    return result
  }
  private func skin(_ isDefault: Bool) throws -> Fields? {
    let name = isDefault ? "default" : try ref()
    if !isDefault {
      for _ in 0..<4 { for _ in 0..<(try count()) { _ = try count() } }
    }
    let n = try count()
    if isDefault && n == 0 { return nil }
    skins.append(name)
    var map = Fields()
    for _ in 0..<n {
      let slot = try index(slots)
      var items = Fields()
      for _ in 0..<(try count()) {
        let key = try ref()
        items[key] = try shape(key)
      }
      map[slot] = items
    }
    return ["name": name, "attachments": map]
  }

  private func keys(_ kind: String) throws -> [Fields] {
    let n = try count()
    var output = [Fields]()
    for i in 0..<n {
      var key: Fields = ["time": try number()]
      switch kind {
      case "attachment": key["name"] = try ref()
      case "color", "twoColor":
        key["color"] = try color()
        if kind == "twoColor" { try skip(4) }
      case "rotate": key["angle"] = try number()
      case "translate", "scale", "shear":
        key["x"] = try number()
        key["y"] = try number()
      case "ik":
        key["mix"] = try number()
        key["softness"] = try number()
        key["bendPositive"] = try byte() == 1
        try skip(2)
      case "transform": key.merge(try values("rotateMix translateMix scaleMix shearMix")) { $1 }
      case "deform":
        let m = try count(500000)
        if m > 0 {
          key["offset"] = try count(500000)
          key["vertices"] = try (0..<m).map { _ in try number() }
        }
      case "position", "spacing": key[kind] = try number()
      case "mix": key.merge(try values("rotateMix translateMix")) { $1 }
      default: throw error
      }
      if i + 1 < n && kind != "attachment" {
        switch try byte() {
        case 0: break
        case 1: key["curve"] = "stepped"
        case 2: key.merge(try values("curve c2 c3 c4")) { $1 }
        default: throw error
        }
      }
      output.append(key)
    }
    return output
  }
  private func tracks(_ names: [String], _ types: [String]) throws -> Fields {
    var output = Fields()
    for _ in 0..<(try count()) {
      let name = try index(names)
      var channels = Fields()
      for _ in 0..<(try count()) {
        let k = try byte()
        guard k < types.count else { throw error }
        channels[types[k]] = try keys(types[k])
      }
      output[name] = channels
    }
    return output
  }
  private func animation() throws -> Fields {
    var result = Fields()
    result["slots"] = try tracks(slots, ["attachment", "color", "twoColor"])
    result["bones"] = try tracks(bones, ["rotate", "translate", "scale", "shear"])
    for (kind, names) in [("ik", ik), ("transform", transforms)] {
      var channels = Fields()
      for _ in 0..<(try count()) {
        let id = try index(names)
        channels[id] = try keys(kind)
      }
      result[kind] = channels
    }
    result["path"] = try tracks(paths, ["position", "spacing", "mix"])
    var deform = Fields()
    for _ in 0..<(try count()) {
      let skin = try index(skins)
      var groups = Fields()
      for _ in 0..<(try count()) {
        let slot = try index(slots)
        var changes = Fields()
        for _ in 0..<(try count()) {
          let name = try ref()
          changes[name] = try keys("deform")
        }
        groups[slot] = changes
      }
      deform[skin] = groups
    }
    result["deform"] = deform
    var orders = [Fields]()
    for _ in 0..<(try count()) {
      let time = try number()
      var offsets = [Fields]()
      for _ in 0..<(try count()) {
        offsets.append(["slot": try index(slots), "offset": try varint()])
      }
      orders.append(["time": time, "offsets": offsets])
    }
    result["drawOrder"] = orders
    for _ in 0..<(try count()) {
      try skip(4)
      let sound = try index(audio)
      _ = try varint()
      try skip(4)
      if try byte() != 0 { _ = try text() }
      if sound { try skip(8) }
    }
    return result
  }

  func read() throws -> Fields {
    _ = try text()
    guard try text().hasPrefix("3.8.") else { throw error }
    try skip(16)
    extended = try byte() != 0
    if extended {
      try skip(4)
      _ = try text()
      _ = try text()
    }
    for _ in 0..<(try count()) { strings.append(try text()) }
    var doc = Fields()
    var joints = [Fields]()
    var layers = [Fields]()
    for i in 0..<(try count(4096)) {
      let name = try text()
      var b: Fields = ["name": name]
      if i > 0 { b["parent"] = try index(bones) }
      b.merge(try values("rotation x y scaleX scaleY shearX shearY length")) { $1 }
      b["transform"] = try index([
        "normal", "onlyTranslation", "noRotationOrReflection", "noScale", "noScaleOrReflection",
      ])
      try skip(extended ? 5 : 1)
      bones.append(name)
      joints.append(b)
    }
    doc["bones"] = joints
    for _ in 0..<(try count(8192)) {
      let name = try text()
      let bone = try index(bones)
      let tint = try color()
      try skip(4)
      let attachment = try ref()
      let blend = try index(["normal", "additive", "multiply", "screen"])
      slots.append(name)
      layers.append([
        "name": name, "bone": bone, "attachment": attachment, "color": tint, "blend": blend,
      ])
    }
    doc["slots"] = layers
    for kind in ["ik", "transform", "path"] {
      var constraints = [Fields]()
      for _ in 0..<(try count(1024)) {
        let name = try text()
        let order = try count()
        try skip(1)
        var record: Fields = ["name": name, "order": order]
        record["bones"] = try (0..<count(4096)).map { _ in try index(bones) }
        record["target"] = try index(kind == "path" ? slots : bones)
        if kind == "ik" {
          ik.append(name)
          record.merge(try values("mix softness")) { $1 }
          record["bendPositive"] = try byte() == 1
          try skip(3)
        } else if kind == "transform" {
          transforms.append(name)
          record["local"] = try byte() == 1
          record["relative"] = try byte() == 1
          record.merge(
            try values("rotation x y scaleX scaleY shearY rotateMix translateMix scaleMix shearMix")
          ) { $1 }
        } else {
          paths.append(name)
          record["positionMode"] = try index(["fixed", "percent"])
          record["spacingMode"] = try index(["length", "fixed", "percent"])
          record["rotateMode"] = try index(["tangent", "chain", "chainScale"])
          record.merge(try values("rotation position spacing rotateMix translateMix")) { $1 }
        }
        constraints.append(record)
      }
      doc[kind] = constraints
    }
    var looks = [Fields]()
    if let initial = try skin(true) { looks.append(initial) }
    for _ in 0..<(try count(1024)) {
      if let next = try skin(false) { looks.append(next) }
    }
    doc["skins"] = looks
    for _ in 0..<(try count()) {
      _ = try ref()
      _ = try varint()
      try skip(4)
      _ = try text()
      let sound = try !text().isEmpty
      audio.append(sound)
      if sound { try skip(8) }
    }
    var animations = [String: Fields]()
    for _ in 0..<(try count(2048)) {
      let name = try text()
      animations[name] = try animation()
    }
    guard pos == bytes.count else { throw error }
    doc["animations"] = animations
    return doc
  }
}
