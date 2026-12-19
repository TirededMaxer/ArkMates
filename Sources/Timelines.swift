import Foundation
import simd

struct Key38 {
  var time: Float
  var value: Tint
  var name: String
  var offset: Int
  var vertices: [Float]
  var curve: Tint?
  var stepped: Bool
  var drawOrder: [Int]?
  init(_ row: Fields, _ kind: String, slots: [String: Int]) throws {
    time = row.f("time")
    name = row.label("name")
    offset = Int(row.f("offset"))
    vertices = row.list("vertices")
    guard offset >= 0, vertices.allSatisfy({ abs($0) < 1e8 }) else { throw invalidRig }
    stepped = row.label("curve") == "stepped"
    if let values = row["curve"] as? [NSNumber], values.count == 4 {
      curve = Tint(values.map { $0.floatValue })
    } else if row["curve"] is NSNumber {
      curve = Tint(row.f("curve"), row.f("c2"), row.f("c3", 1), row.f("c4", 1))
    }
    switch kind {
    case "position", "spacing": value = Tint(row.f(kind), 0, 0, 0)
    case "mix": value = Tint(row.f("rotateMix", 1), row.f("translateMix", 1), 0, 0)
    case "rotate": value = Tint(row.f("angle"), 0, 0, 0)
    case "color", "twoColor": value = row.tint
    case "scale": value = Tint(row.f("x", 1), row.f("y", 1), 0, 0)
    case "ik": value = Tint(row.f("mix", 1), row["bendPositive"] as? Bool == false ? -1 : 1, 0, 0)
    case "transform":
      value = Tint(
        row.f("rotateMix", 1), row.f("translateMix", 1), row.f("scaleMix", 1), row.f("shearMix", 1))
    case "drawOrder":
      var order = [Int](repeating: -1, count: slots.count)
      var moved = Set<Int>()
      for change in row.rows("offsets") {
        guard let id = slots[change.label("slot")] else { throw invalidRig }
        let dest = id + Int(change.f("offset"))
        guard order.indices.contains(dest), order[dest] < 0, moved.insert(id).inserted else {
          throw invalidRig
        }
        order[dest] = id
      }
      var still = order.indices.filter { !moved.contains($0) }.makeIterator()
      for i in order.indices where order[i] < 0 { order[i] = still.next() ?? i }
      drawOrder = order
      value = .zero
    default: value = Tint(row.f("x"), row.f("y"), 0, 0)
    }
  }
  func fraction(_ t: Float) -> Float {
    if stepped { return 0 }
    guard let c = curve else { return t }
    func cubic(_ a: Float, _ b: Float, _ u: Float) -> Float {
      let r = 1 - u
      return 3 * u * r * (r * a + u * b) + u * u * u
    }
    var lo: Float = 0
    var hi: Float = 1
    for _ in 0..<12 {
      let m = (lo + hi) / 2
      if cubic(c.x, c.z, m) < t { lo = m } else { hi = m }
    }
    return cubic(c.y, c.w, (lo + hi) / 2)
  }
}

struct Sample38 {
  let a: Key38, b: Key38, t: Float
  var value: Tint { a.value + (b.value - a.value) * t }
  func delta(_ i: Int) -> Point2 {
    func get(_ k: Key38) -> Point2 {
      let j = 2 * i - k.offset
      return Point2(
        k.vertices.indices.contains(j) ? k.vertices[j] : 0,
        k.vertices.indices.contains(j + 1) ? k.vertices[j + 1] : 0)
    }
    let v = get(a)
    return v + (get(b) - v) * t
  }
}

struct Track38 {
  let id: Int, kind: String, shape: String, keys: [Key38]
  func sample(_ time: Float) -> Sample38? {
    var low = 0
    var high = keys.count
    while low < high {
      let mid = (low + high) / 2
      if keys[mid].time <= time { low = mid + 1 } else { high = mid }
    }
    guard low > 0 else { return nil }
    let a = keys[low - 1]
    if low == keys.count { return Sample38(a: a, b: a, t: 0) }
    let b = keys[low]
    let t = a.fraction((time - a.time) / max(0.000001, b.time - a.time))
    return Sample38(a: a, b: b, t: t)
  }
}

struct Action38 {
  var duration: Float = 0
  var tracks = [Track38]()
  init(_ doc: Fields, bones: [String: Int], slots: [String: Int], constraints: [String: Int]) throws
  {
    func add(_ id: Int, _ kind: String, _ rows: [Fields], _ shape: String = "") throws {
      guard !rows.isEmpty else { return }
      let keys = try rows.map { try Key38($0, kind, slots: slots) }
      duration = max(duration, keys.last!.time)
      tracks.append(Track38(id: id, kind: kind, shape: shape, keys: keys))
    }
    for (section, lookup) in [("slots", slots), ("bones", bones)] {
      for (name, group) in doc.dict(section) {
        guard let id = lookup[name], let timelines = group as? Fields else { throw invalidRig }
        for (kind, list) in timelines {
          let valid =
            section == "slots"
            ? ["attachment", "color", "twoColor"] : ["rotate", "translate", "scale", "shear"]
          guard valid.contains(kind) else { throw invalidRig }
          try add(id, kind, list as? [Fields] ?? [])
        }
      }
    }
    for kind in ["ik", "transform"] {
      for (name, list) in doc.dict(kind) {
        if let id = constraints[kind + name] { try add(id, kind, list as? [Fields] ?? []) }
      }
    }
    for (name, channels) in doc.dict("path") {
      if let id = constraints["path" + name], let map = channels as? Fields {
        for kind in ["position", "spacing", "mix"] { try add(id, kind, map.rows(kind)) }
      }
    }
    for (slot, entries) in doc.dict("deform").dict("default") {
      guard let id = slots[slot], let map = entries as? Fields else { throw invalidRig }
      for (shape, list) in map { try add(id, "deform", list as? [Fields] ?? [], shape) }
    }
    try add(0, "drawOrder", doc.rows("drawOrder") + doc.rows("draworder"))
    if duration <= 0 { duration = 1 }
  }
}
