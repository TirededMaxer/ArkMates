import Foundation
import simd

typealias Point2 = SIMD2<Float>
typealias Tint = SIMD4<Float>
let invalidRig = PetError("模型数据不完整，或包含当前版本不支持的骨骼结构")

extension Dictionary where Key == String, Value == Any {
  func f(_ key: String, _ fallback: Float = 0) -> Float {
    guard let n = (self[key] as? NSNumber)?.floatValue, n.isFinite, abs(n) < 1e9 else {
      return fallback
    }
    return n
  }
  func pair(_ a: String = "x", _ b: String = "y", _ defaultValue: Float = 0) -> Point2 {
    Point2(f(a, defaultValue), f(b, defaultValue))
  }
  func label(_ key: String, _ fallback: String = "") -> String { self[key] as? String ?? fallback }
  func dict(_ key: String) -> Fields { self[key] as? Fields ?? [:] }
  func rows(_ key: String) -> [Fields] { self[key] as? [Fields] ?? [] }
  func list(_ key: String) -> [Float] { (self[key] as? [NSNumber] ?? []).map { $0.floatValue } }
  var tint: Tint {
    let v = UInt32(label("color", label("light")), radix: 16) ?? 0xffff_ffff
    return Tint(Float(v >> 24), Float(v >> 16 & 255), Float(v >> 8 & 255), Float(v & 255)) / 255
  }
}

struct Tile {
  let page: Int, pageSize: Point2, origin: Point2, size: Point2, original: Point2, offset: Point2,
    rotated: Bool
  // Mesh UVs use the untrimmed top-left origin, slot coordinates use bottom-left.
  func uv(_ p: Point2) -> Point2 {
    let local = p * original - Point2(offset.x, original.y - size.y - offset.y)
    let packed = rotated ? Point2(local.y, size.x - local.x) : local
    return (origin + packed) / pageSize
  }
}

struct Atlas38 {
  var pages = [String]()
  var tiles = [String: Tile]()
  init(_ url: URL) throws {
    try self.init(text: String(contentsOf: url, encoding: .utf8))
  }
  init(text: String) throws {
    let lines = text.replacingOccurrences(
      of: "\r", with: ""
    )
    .components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    var page = true
    var dimensions = Point2.zero
    var i = 0
    while i < lines.count {
      let name = lines[i]
      i += 1
      if name.isEmpty {
        page = true
        continue
      }
      var props = [String: String]()
      while i < lines.count, let split = lines[i].firstIndex(of: ":") {
        let line = lines[i]
        i += 1
        props[String(line[..<split])] = line[line.index(after: split)...].trimmingCharacters(
          in: .whitespaces)
      }
      func pair(_ key: String, _ fallback: Point2 = .zero) -> Point2 {
        let values = (props[key] ?? "").split(separator: ",").compactMap {
          Float($0.trimmingCharacters(in: .whitespaces))
        }
        guard values.count == 2, values.allSatisfy({ $0.isFinite && abs($0) < 1e6 }) else {
          return fallback
        }
        return Point2(values[0], values[1])
      }
      let size = pair("size")
      guard size.x > 0, size.y > 0 else { throw invalidRig }
      if page {
        guard safeName(name), pages.count < 64 else { throw invalidRig }
        page = false
        pages.append(name)
        dimensions = size
      } else {
        let orig = pair("orig", size)
        guard orig.x > 0, orig.y > 0 else { throw invalidRig }
        tiles[name] = Tile(
          page: pages.count - 1, pageSize: dimensions, origin: pair("xy"), size: size,
          original: orig, offset: pair("offset"),
          rotated: ["true", "90"].contains(props["rotate"] ?? ""))
      }
    }
  }
}

struct Weight38 {
  var bone: Int, point: Point2, weight: Float
}

struct Shape38 {
  let name: String
  var page = 0
  var tint: Tint
  var uv = [Point2]()
  var indices = [Int]()
  var weights = [Weight38]()
  var ends = [Int]()
  var clipEnd: String?
  var pathClosed: Bool?
  func positions(_ world: [Matrix38], deform: Sample38?) -> [Point2] {
    var points = [Point2]()
    var start = 0
    points.reserveCapacity(ends.count)
    for limit in ends {
      var p = Point2.zero
      for j in start..<limit {
        let w = weights[j]
        p += world[w.bone].point(w.point + (deform?.delta(j) ?? .zero)) * w.weight
      }
      points.append(p)
      start = limit
    }
    return points
  }
  init(name: String, fields: Fields, atlas: Atlas38, joint: Int, boneCount: Int) throws {
    self.name = name
    tint = fields.tint
    let type = fields.label("type", "region")
    let tile = atlas.tiles[fields.label("path", fields.label("name", name))]
    if type == "region" {
      guard let tile else { throw PetError("图集缺少区域 " + name) }
      page = tile.page
      let angle = fields.f("rotation") * .pi / 180
      let x = Point2(cos(angle), sin(angle))
      let y = Point2(-x.y, x.x)
      let size = fields.pair("width", "height") * fields.pair("scaleX", "scaleY", 1)
      for p: Point2 in [[0, 0], [1, 0], [1, 1], [0, 1]] {
        let fraction = (tile.offset + tile.size * p) / tile.original
        let q = (fraction - 0.5) * size
        weights.append(Weight38(bone: joint, point: fields.pair() + x * q.x + y * q.y, weight: 1))
        ends.append(weights.count)
        uv.append(tile.uv(Point2(fraction.x, 1 - fraction.y)))
      }
      indices = [0, 1, 2, 2, 3, 0]
      return
    }
    var count = 0
    if type == "clipping" || type == "path" {
      if type == "clipping" {
        clipEnd = fields.label("end")
      } else {
        pathClosed = fields["closed"] as? Bool ?? false
      }
      count = Int(fields.f("vertexCount"))
      guard count <= 512 else { throw invalidRig }
    } else {
      guard let tile else { throw PetError("图集缺少网格 " + name) }
      page = tile.page
      let raw = fields.list("uvs")
      count = raw.count / 2
      for i in 0..<count { uv.append(tile.uv(Point2(raw[i * 2], raw[i * 2 + 1]))) }
      indices = fields["triangles"] as? [Int] ?? []
      guard !indices.isEmpty, indices.count % 3 == 0, indices.allSatisfy({ $0 >= 0 && $0 < count })
      else { throw invalidRig }
    }
    let vertices = fields.list("vertices")
    guard count >= 3, count <= 65535, vertices.allSatisfy({ abs($0) < 1e8 }) else {
      throw invalidRig
    }
    if vertices.count == count * 2 {
      for j in 0..<count {
        weights.append(
          Weight38(bone: joint, point: Point2(vertices[j * 2], vertices[j * 2 + 1]), weight: 1))
        ends.append(j + 1)
      }
    } else {
      var p = 0
      for _ in 0..<count {
        guard p < vertices.count else { throw invalidRig }
        let n = Int(vertices[p])
        p += 1
        guard (1...256).contains(n), p + 4 * n <= vertices.count else { throw invalidRig }
        for _ in 0..<n {
          let b = Int(vertices[p])
          guard b >= 0, b < boneCount else { throw invalidRig }
          weights.append(
            Weight38(
              bone: b, point: Point2(vertices[p + 1], vertices[p + 2]), weight: vertices[p + 3]))
          p += 4
        }
        ends.append(weights.count)
      }
      guard p == vertices.count else { throw invalidRig }
    }
  }
}
