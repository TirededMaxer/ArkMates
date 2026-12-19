import Foundation
import simd

private let rad = Float.pi / 180
private func axis(_ angle: Float) -> Point2 { Point2(cos(angle), sin(angle)) }
private func angle(_ v: Point2) -> Float { atan2(v.y, v.x) }
private func shortest(_ a: Float) -> Float { atan2(sin(a), cos(a)) }

struct Matrix38 {
  var x = Point2(1, 0), y = Point2(0, 1), origin = Point2.zero
  func vector(_ v: Point2) -> Point2 { x * v.x + y * v.y }
  func point(_ v: Point2) -> Point2 { origin + vector(v) }
  mutating func rotate(_ a: Float) {
    let vec = axis(a)
    let r = Matrix38(x: vec, y: Point2(-vec.y, vec.x))
    x = r.vector(x)
    y = r.vector(y)
  }
}

struct Joint38 {
  let parent: Int
  let mode: String
  var rotation: Float
  var position, scale, shear: Point2
  let length: Float
  func matrix(_ parentMatrix: Matrix38) -> Matrix38 {
    var basis = parentMatrix
    let sign: Float = basis.x.x * basis.y.y - basis.x.y * basis.y.x < 0 ? -1 : 1
    switch mode {
    case "onlyTranslation": basis = Matrix38()
    case "noScale", "noScaleOrReflection":
      basis.x = axis(angle(basis.x))
      basis.y = Point2(-basis.x.y, basis.x.x) * (mode == "noScale" ? sign : 1)
    case "noRotationOrReflection":
      basis = Matrix38(x: Point2(simd_length(basis.x), 0), y: Point2(0, simd_length(basis.y)))
    default: break
    }
    return Matrix38(
      x: basis.vector(axis((rotation + shear.x) * rad) * scale.x),
      y: basis.vector(axis((rotation + 90 + shear.y) * rad) * scale.y),
      origin: parentMatrix.point(position))
  }
}

struct Constraint38 {
  let kind: String, name: String, target: Int, ids: [Int], order: Int
  let position: Point2, rotation: Float, scale: Point2
  var mix: Tint
  var distance: Float, spacing: Float
  let percent: Bool, spacingMode: String, rotateMode: String
  init(_ data: Fields, _ kind: String, _ lookup: [String: Int], _ slots: [String: Int]) throws {
    self.kind = kind
    name = data.label("name")
    order = Int(data.f("order"))
    guard let target = (kind == "path" ? slots : lookup)[data.label("target")] else {
      throw invalidRig
    }
    self.target = target
    ids = (data["bones"] as? [String] ?? []).compactMap { lookup[$0] }
    position = data.pair()
    rotation = data.f("rotation") * rad
    scale = data.pair("scaleX", "scaleY")
    distance = data.f("position")
    spacing = data.f("spacing")
    percent = data.label("positionMode", "percent") == "percent"
    spacingMode = data.label("spacingMode", "length")
    rotateMode = data.label("rotateMode", "tangent")
    mix = try Key38(data, kind == "path" ? "mix" : kind, slots: [:]).value
  }
  func apply(_ world: inout [Matrix38], _ joints: [Joint38], _ layers: [Slot38]) {
    let goal = kind == "path" ? Matrix38() : world[target]
    if kind == "path" {
      let slot = layers[target]
      guard let shape = slot.shapes[slot.attachment], let closed = shape.pathClosed else { return }
      let vertices = shape.positions(world, deform: slot.deforms[shape.name])
      guard let path = CurvePath(vertices, closed: closed) else { return }
      var cursor = distance * (percent ? path.length : 1)
      for id in ids {
        let start = path.sample(cursor)
        let tangent = path.sample(cursor + 0.1) - start
        let size = joints[id].length * simd_length(world[id].x)
        cursor +=
          spacingMode == "percent"
          ? spacing * path.length : spacing + (spacingMode == "length" ? size : 0)
        let segment = rotateMode == "tangent" ? tangent : path.sample(cursor) - start
        var m = world[id]
        m.origin += (start - m.origin) * mix.y
        m.rotate(shortest(angle(segment) + rotation - angle(m.x)) * mix.x)
        if rotateMode == "chainScale" && size > 0 {
          m.x *= 1 + (simd_length(segment) / size - 1) * mix.x
        }
        world[id] = m
      }
    } else if kind == "ik" {
      guard let end = ids.last, mix.x != 0 else { return }
      if ids.count == 2 {
        let root = ids[0]
        let first = world[end].origin - world[root].origin
        let target = goal.origin - world[root].origin
        let l = simd_length(first)
        let r = simd_length(world[end].x) * joints[end].length
        let d = simd_length(target)
        if l * d > 0.00001 {
          let cosA = max(-1, min(1, (l * l + d * d - r * r) / (2 * l * d)))
          let delta = shortest(angle(target) - angle(first) - mix.y * acos(cosA)) * mix.x
          world[root].rotate(delta)
          world[end] = joints[end].matrix(world[root])
        }
      }
      let delta = shortest(angle(goal.origin - world[end].origin) - angle(world[end].x))
      world[end].rotate(delta * mix.x)
    } else {
      for id in ids {
        var m = world[id]
        m.rotate(shortest(angle(goal.x) + rotation - angle(m.x)) * mix.x)
        m.origin += (goal.point(position) - m.origin) * mix.y
        m.x *= 1 + ((simd_length(goal.x) + scale.x) / max(0.00001, simd_length(m.x)) - 1) * mix.z
        m.y *= 1 + ((simd_length(goal.y) + scale.y) / max(0.00001, simd_length(m.y)) - 1) * mix.z
        let shear = shortest(angle(goal.y) - angle(goal.x) - angle(m.y) + angle(m.x))
        m.y = axis(angle(m.y) + mix.w * shear) * simd_length(m.y)
        world[id] = m
      }
    }
    var changed = Set(ids)
    for i in joints.indices where !changed.contains(i) && changed.contains(joints[i].parent) {
      world[i] = joints[i].matrix(world[joints[i].parent])
      changed.insert(i)
    }
  }
}

struct Slot38 {
  let name: String, blend: Int
  var tint: Tint, attachment: String
  var shapes = [String: Shape38]()
  var deforms = [String: Sample38]()
}

final class Skeleton38 {
  let atlas: Atlas38
  var joints = [Joint38](), slots = [Slot38](), constraints = [Constraint38]()
  var actions = [Action38?]()
  let names: [String]
  convenience init(_ model: Model) throws {
    let atlas = try Atlas38(model.atlas)
    let binary = try model.validate()
    let bytes = try Data(contentsOf: model.skeleton)
    let raw: Fields
    if binary {
      raw = try Binary38(bytes).read()
    } else {
      guard let doc = try JSONSerialization.jsonObject(with: bytes) as? Fields else {
        throw invalidRig
      }
      raw = doc
    }
    try self.init(atlas: atlas, raw: raw)
  }
  init(atlas: Atlas38, raw: Fields) throws {
    self.atlas = atlas
    var boneIDs = [String: Int]()
    var slotIDs = [String: Int]()
    var constraintIDs = [String: Int]()
    for bone in raw.rows("bones") {
      let name = bone.label("name")
      let parent = boneIDs[bone.label("parent")] ?? -1
      guard !name.isEmpty, boneIDs[name] == nil, joints.count < 4096, parent >= 0 || joints.isEmpty
      else { throw invalidRig }
      boneIDs[name] = joints.count
      joints.append(
        Joint38(
          parent: parent, mode: bone.label("transform"), rotation: bone.f("rotation"),
          position: bone.pair(), scale: bone.pair("scaleX", "scaleY", 1),
          shear: bone.pair("shearX", "shearY"), length: bone.f("length")))
    }

    let skins = raw.rows("skins")
    let look = skins.first(where: { $0.label("name") == "default" }) ?? skins.first
    let attachments = look?.dict("attachments") ?? raw.dict("skins").dict("default")
    for row in raw.rows("slots") {
      let name = row.label("name")
      guard slotIDs[name] == nil, let joint = boneIDs[row.label("bone")], slots.count < 8192 else {
        throw invalidRig
      }
      slotIDs[name] = slots.count
      var slot = Slot38(
        name: name,
        blend: ["normal", "additive", "multiply", "screen"].firstIndex(of: row.label("blend")) ?? 0,
        tint: row.tint, attachment: row.label("attachment"))
      let choices = attachments.dict(name)
      for key in choices.keys {
        var fields = choices.dict(key)
        if fields.label("type") == "linkedmesh" {
          fields.merge(choices.dict(fields.label("parent"))) { old, _ in old }
          fields["type"] = "mesh"
        }
        guard ["region", "mesh", "clipping", "path"].contains(fields.label("type", "region")) else {
          continue
        }
        slot.shapes[key] = try Shape38(
          name: key, fields: fields, atlas: atlas, joint: joint, boneCount: joints.count)
      }
      slots.append(slot)
    }
    for kind in ["ik", "transform", "path"] {
      for data in raw.rows(kind) {
        constraints.append(try Constraint38(data, kind, boneIDs, slotIDs))
      }
    }
    constraints.sort { $0.order < $1.order }
    for (i, c) in constraints.enumerated() { constraintIDs[c.kind + c.name] = i }
    let animations = raw.dict("animations")
    let available = animations.keys.sorted()
    guard let first = available.first else { throw invalidRig }
    func match(_ options: [String]) -> String? {
      for exact in [true, false] {
        for option in options {
          if let name = available.first(where: {
            exact ? $0.lowercased() == option : $0.lowercased().contains(option)
          }) {
            return name
          }
        }
      }
      return nil
    }
    names = [
      match(["relax", "idle", "default", "stand"]) ?? first,
      match(["move", "walk", "run", "drive", "flying"]) ?? "",
      match(["interact", "special", "attack", "skill", "shoot", "blink"]) ?? "",
      match(["special"]) ?? "",
    ]
    for name in names {
      if name.isEmpty {
        actions.append(nil)
      } else {
        actions.append(
          try Action38(
            animations.dict(name), bones: boneIDs, slots: slotIDs, constraints: constraintIDs))
      }
    }
  }

  func pose(_ kind: Int, _ time: Float) -> Pose {
    guard let action = actions[kind] else { return Pose() }
    var bones = joints
    var layers = slots
    var rules = constraints
    var order = Array(slots.indices)
    for track in action.tracks {
      guard let key = track.sample(time) else { continue }
      let i = track.id
      let v = key.value
      let p = Point2(v.x, v.y)
      switch track.kind {
      case "rotate":
        let delta = shortest((key.b.value.x - key.a.value.x) * rad) / rad
        bones[i].rotation += key.a.value.x + key.t * delta
      case "translate": bones[i].position += p
      case "scale": bones[i].scale *= p
      case "shear": bones[i].shear += p
      case "color", "twoColor": layers[i].tint = v
      case "attachment": layers[i].attachment = key.a.name
      case "drawOrder": order = key.a.drawOrder ?? order
      case "deform": layers[i].deforms[track.shape] = key
      case "position": rules[i].distance = v.x
      case "spacing": rules[i].spacing = v.x
      case "ik", "transform", "mix": rules[i].mix = v
      default: break
      }
    }
    var world = [Matrix38]()
    world.reserveCapacity(bones.count)
    for b in bones { world.append(b.matrix(b.parent < 0 ? Matrix38() : world[b.parent])) }
    for rule in rules { rule.apply(&world, bones, layers) }
    var result = Pose()
    var mask = [Point2]()
    var end: String?
    for i in order {
      let slot = layers[i]
      let ending = slot.name == end
      defer {
        if ending {
          mask = []
          end = nil
        }
      }
      guard let shape = slot.shapes[slot.attachment] else { continue }
      let tint = slot.tint * shape.tint
      if tint.w <= 0 { continue }
      let deform = slot.deforms[shape.name]
      if shape.pathClosed != nil { continue }
      let points = shape.positions(world, deform: deform)
      guard points.allSatisfy({ abs($0.x) < 1e8 && abs($0.y) < 1e8 }) else { continue }
      if let stop = shape.clipEnd {
        mask = points
        end = stop
        continue
      }
      let offset = result.vertices.count
      if mask.isEmpty {
        for j in shape.indices {
          let xy = points[j]
          let uv = shape.uv[j]
          result.vertices.append(
            AMVertex(x: xy.x, y: xy.y, u: uv.x, v: uv.y, r: tint.x, g: tint.y, b: tint.z, a: tint.w)
          )
        }
      } else {
        result.clip(shape, points: points, mask: mask, tint: tint)
      }
      let count = result.vertices.count - offset
      if count == 0 { continue }
      if result.batches.last?.page == Int32(shape.page)
        && result.batches.last?.blend == Int32(slot.blend)
      {
        result.batches[result.batches.count - 1].count += Int32(count)
      } else {
        result.batches.append(
          AMBatch(
            page: Int32(shape.page), blend: Int32(slot.blend), first: Int32(offset),
            count: Int32(count)))
      }
    }
    return result
  }
}

extension Pose {
  // Clip triangles in world space, interpolating UVs at each new edge.
  mutating func clip(_ shape: Shape38, points: [Point2], mask: [Point2], tint: Tint) {
    func cross(_ a: Point2, _ b: Point2) -> Float { a.x * b.y - a.y * b.x }
    var area: Float = 0
    for i in mask.indices { area += cross(mask[i], mask[(i + 1) % mask.count]) }
    let sign: Float = area < 0 ? -1 : 1
    for base in stride(from: 0, to: shape.indices.count, by: 3) {
      var polygon = (base..<(base + 3)).map { index -> Tint in
        let i = shape.indices[index]
        let p = points[i]
        let uv = shape.uv[i]
        return Tint(p.x, p.y, uv.x, uv.y)
      }
      for i in mask.indices {
        guard var previous = polygon.last else { break }
        let a = mask[i]
        let v = mask[(i + 1) % mask.count] - a
        func distance(_ p: Tint) -> Float { cross(v, Point2(p.x, p.y) - a) * sign }
        var next = [Tint]()
        var last = distance(previous)
        for p in polygon {
          let now = distance(p)
          if (now >= 0) != (last >= 0) {
            next.append(previous + (p - previous) * (last / (last - now)))
          }
          if now >= 0 { next.append(p) }
          previous = p
          last = now
        }
        polygon = next
      }
      if polygon.count < 3 { continue }
      for k in 2..<polygon.count {
        for v in [polygon[0], polygon[k - 1], polygon[k]] {
          vertices.append(
            AMVertex(x: v.x, y: v.y, u: v.z, v: v.w, r: tint.x, g: tint.y, b: tint.z, a: tint.w))
        }
      }
    }
  }
}

// Approximate arc length with short chords so equally spaced bones follow a cubic path.
struct CurvePath {
  let closed: Bool
  var length: Float = 0
  var samples = [Point2]()
  var distances = [Float]()
  init?(_ controls: [Point2], closed: Bool) {
    self.closed = closed
    guard controls.count >= 3 else { return nil }
    var p = Array(controls.dropFirst())
    if closed { p += [controls[0], controls[1]] }
    samples = [p[0]]
    distances = [0]
    for i in stride(from: 3, to: p.count, by: 3) {
      for step in 1...16 {
        let t = Float(step) / 16
        let u = 1 - t
        let a = p[i - 3] * (u * u * u) + p[i - 2] * (3 * u * u * t)
        let b = p[i - 1] * (3 * u * t * t) + p[i] * (t * t * t)
        let q = a + b
        length += simd_length(q - samples.last!)
        samples.append(q)
        distances.append(length)
      }
    }
    guard length.isFinite, length > 0 else { return nil }
  }
  func sample(_ value: Float) -> Point2 {
    let d =
      closed
      ? ((value.truncatingRemainder(dividingBy: length) + length).truncatingRemainder(
        dividingBy: length)) : value
    var lo = 0
    var hi = samples.count - 1
    while hi - lo > 1 {
      let mid = (lo + hi) / 2
      if distances[mid] < d { lo = mid } else { hi = mid }
    }
    return samples[lo] + (samples[hi] - samples[lo])
      * ((d - distances[lo]) / max(0.00001, distances[hi] - distances[lo]))
  }
}
