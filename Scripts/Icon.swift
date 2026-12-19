import AppKit

// The PRTS brand mark from the original settings sidebar.
let out = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let n = size * scale
    let image = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    let c = NSGraphicsContext.current!.cgContext
    c.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    c.setFillColor(CGColor(red: 31 / 255, green: 36 / 255, blue: 44 / 255, alpha: 1))
    c.addPath(
      CGPath(
        roundedRect: CGRect(x: 92, y: 92, width: 840, height: 840), cornerWidth: 186,
        cornerHeight: 186, transform: nil))
    c.fillPath()
    c.translateBy(x: 512, y: 512)
    c.rotate(by: .pi / 4)
    let cyan = CGColor(red: 0, green: 174 / 255, blue: 239 / 255, alpha: 1)
    c.setStrokeColor(cyan)
    c.setLineWidth(46)
    c.stroke(CGRect(x: -211, y: -211, width: 422, height: 422))
    c.setFillColor(cyan)
    c.fill(CGRect(x: -96, y: -96, width: 192, height: 192))
    let suffix = scale == 1 ? "" : "@2x"
    let name = "icon_\(size)x\(size)\(suffix).png"
    try image.representation(using: .png, properties: [:])!.write(
      to: out.appendingPathComponent(name))
  }
}
