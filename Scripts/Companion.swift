// Original sample rig. Each cell is a separate attachment with its own transform.
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let image = NSBitmapImageRep(
  bitmapDataPlanes: nil, pixelsWide: 2048, pixelsHigh: 1024,
  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
let ctx = NSGraphicsContext.current!.cgContext
let ink = 0x233349
let snow = 0xfffcf4
let shade = 0xcedfe9
let blush = 0xffa59d
func color(_ n: Int) -> CGColor {
  let palette = [0x068ab5: 0xc44748, 0x27c7e0: 0xff8463, 0x00a3cb: 0xc44748, 0x37799a: 0xa45536]
  let n = CommandLine.arguments.contains("--sunset") ? (palette[n] ?? n) : n
  return CGColor(
    red: CGFloat(n >> 16) / 255, green: CGFloat((n >> 8) & 255) / 255,
    blue: CGFloat(n & 255) / 255, alpha: 1)
}
func paint(_ fill: Int, _ line: CGFloat = 0) {
  ctx.setFillColor(color(fill))
  ctx.setStrokeColor(color(ink))
  ctx.setLineWidth(line)
  ctx.drawPath(using: line == 0 ? .fill : .fillStroke)
}
func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ f: Int, _ l: CGFloat = 0) {
  ctx.addEllipse(in: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h))
  paint(f, l)
}
func path(_ p: [(CGFloat, CGFloat)], _ fill: Int, _ width: CGFloat = 0) {
  for (i, v) in p.enumerated() {
    let pt = CGPoint(x: v.0, y: v.1)
    if i == 0 { ctx.move(to: pt) } else { ctx.addLine(to: pt) }
  }
  ctx.closePath()
  paint(fill, width)
}
func cell(_ n: Int, _ draw: () -> Void) {
  ctx.saveGState()
  ctx.translateBy(x: CGFloat(n % 4 * 512 + 256), y: CGFloat(768 - n / 4 * 512))
  ctx.scaleBy(x: 2, y: 2)
  ctx.setLineJoin(.round)
  ctx.setLineCap(.round)
  draw()
  ctx.restoreGState()
}
cell(0) {
  oval(0, 0, 122, 106, shade, 5)
  oval(0, 2, 112, 98, snow)
  path([(-49, 39), (-88, -4), (-68, -6), (-73, -23), (-25, 17)], 0x00a3cb, 4)
  oval(0, 28, 132, 44, 0x068ab5, 5)
  oval(0, 34, 126, 26, 0x27c7e0)
  path([(0, 30), (13, 17), (0, 4), (-13, 17)], 0xffce62, 3)
}
cell(1) {
  for s in [-1.0, 1.0] as [CGFloat] {
    ctx.saveGState()
    ctx.scaleBy(x: s, y: 1)
    ctx.move(to: CGPoint(x: 24, y: 57))
    ctx.addQuadCurve(to: CGPoint(x: 75, y: 91), control: CGPoint(x: 58, y: 92))
    ctx.addQuadCurve(to: CGPoint(x: 89, y: 8), control: CGPoint(x: 91, y: 77))
    paint(snow, 5)
    path([(42, 50), (71, 79), (80, 24)], blush)
    ctx.restoreGState()
  }
  oval(0, 0, 195, 139, shade, 5)
  oval(0, 4, 189, 132, snow)
  path([(-19, 59), (0, 82), (2, 68), (19, 73), (12, 56)], snow)
  for s in [-1.0, 1.0] as [CGFloat] {
    oval(s * 61, -24, 27, 13, blush)
    for y in [-14.0, -27.0] as [CGFloat] {
      path([(s * 84, y), (s * 109, y + (y == -14 ? 6 : -6))], ink, 4)
    }
  }
  oval(0, -14, 9, 6, ink)
  ctx.move(to: CGPoint(x: -13, y: -21))
  ctx.addQuadCurve(to: CGPoint(x: 0, y: -19), control: CGPoint(x: -6, y: -29))
  ctx.addQuadCurve(to: CGPoint(x: 13, y: -21), control: CGPoint(x: 6, y: -29))
  ctx.setLineWidth(3.5)
  ctx.strokePath()
  path(
    [(25, 48), (33, 64), (41, 48), (55, 45), (41, 39), (33, 25), (27, 39), (12, 45)], 0xffcd56, 3)
}
cell(2) {
  for x in [-40.0, 40.0] as [CGFloat] {
    oval(x, 0, 20, 30, ink)
    oval(x + 2, -7, 12, 9, 0x37799a)
    oval(x - 3, 6, 7, 8, 0xffffff)
  }
}
cell(3) {
  oval(0, 0, 37, 37, snow, 4)
  oval(0, -3, 17, 12, blush)
  for x in [-9.0, 0, 9.0] as [CGFloat] { oval(x, 7, 5, 6, blush) }
}
cell(4) {
  oval(0, 0, 43, 27, shade, 4)
  oval(0, 3, 37, 19, snow)
}
cell(5) {
  ctx.move(to: .zero)
  ctx.addCurve(
    to: CGPoint(x: 54, y: 52), control1: CGPoint(x: 62, y: -16), control2: CGPoint(x: 85, y: 43))
  let curve = ctx.path!
  for (n, w) in [(ink, 33), (snow, 24)] {
    ctx.addPath(curve)
    ctx.setLineWidth(CGFloat(w))
    ctx.setStrokeColor(color(n))
    ctx.strokePath()
  }
}
try image.representation(using: .png, properties: [:])!.write(
  to: out.appendingPathComponent("Mochi.png"))
let parts = ["body", "head", "eyes", "paw", "foot", "tail"]
let sizes = [
  "body": (188, 116), "head": (228, 194), "eyes": (106, 36), "paw": (46, 46), "foot": (52, 36),
  "tail": (184, 146),
]
var atlas = "Mochi.png\nsize: 2048,1024\nformat: RGBA8888\nfilter: Linear,Linear\nrepeat: none\n"
for (i, part) in parts.enumerated() {
  let (w, h) = sizes[part]!
  atlas +=
    "\(part)\n  rotate: false\n  xy: \(i%4*512+256-w), \(i/4*512+256-h)\n  size: \(w*2), \(h*2)\n  orig: \(w*2), \(h*2)\n  offset: 0, 0\n  index: -1\n"
}
try atlas.write(to: out.appendingPathComponent("Mochi.atlas"), atomically: true, encoding: .utf8)
typealias Object = [String: Any]
var bones: [Object] = [["name": "root"]]
var slots: [Object] = []
var attachments: Object = [:]
func add(_ name: String, _ parent: String, _ part: String, _ x: Int, _ y: Int) {
  bones.append(["name": name, "parent": parent, "x": x, "y": y])
  slots.append(["name": name, "bone": name, "attachment": part])
  attachments[name] = [part: ["width": sizes[part]!.0, "height": sizes[part]!.1]]
}
add("tail", "root", "tail", 40, 35)
add("left", "root", "foot", -32, 12)
add("right", "root", "foot", 32, 12)
add("body", "root", "body", 0, 64)
add("pawL", "body", "paw", -43, 0)
add("pawR", "body", "paw", 43, 0)
add("head", "body", "head", 0, 88)
add("eyes", "head", "eyes", 0, -3)
func keys(_ end: Double, _ values: [Double], _ key: String = "y") -> [Object] {
  values.enumerated().map {
    ["time": Double($0.offset) * end / Double(values.count - 1), key: $0.element]
  }
}
func clip(_ t: Double, _ bob: Double, _ tilt: Double, _ step: Double, _ paw: Double) -> Object {
  [
    "bones": [
      "tail": ["rotate": keys(t, [0, 16, 0, -12, 0], "angle")],
      "body": ["translate": keys(t, [0, bob, 0, bob, 0])],
      "head": ["rotate": keys(t, [0, tilt, 0, -tilt, 0], "angle")],
      "eyes": [
        "scale": [
          ["time": 0, "x": 1, "y": 1], ["time": t * 0.72, "x": 1, "y": 1],
          ["time": t * 0.78, "x": 1, "y": 0.08], ["time": t * 0.84, "x": 1, "y": 1],
        ]
      ],
      "left": ["translate": keys(t, [0, step, 0, 0, 0])],
      "right": ["translate": keys(t, [0, 0, 0, step, 0])],
      "pawL": ["translate": keys(t, [0, paw, 0, paw, 0])],
    ]
  ]
}
let json: Object = [
  "skeleton": ["spine": "3.8.99"], "bones": bones, "slots": slots,
  "skins": [["name": "default", "attachments": attachments]],
  "animations": [
    "Idle": clip(3.4, 4, 2, 0, 1), "Move": clip(0.65, 7, 4, 9, 6),
    "Interact": clip(0.95, 16, 12, 0, 22), "Special": clip(2, 9, 16, 0, 12),
  ],
]
try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]).write(
  to: out.appendingPathComponent("Mochi.json"))
