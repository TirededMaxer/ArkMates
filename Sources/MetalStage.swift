import MetalKit

struct PetError: LocalizedError {
  let errorDescription: String?
  init(_ text: String) { errorDescription = text }
}

private let shader = """
  #include <metal_stdlib>
  using namespace metal;
  struct Vertex { float2 pos, uv; float4 tint; };
  struct Out { float4 pos [[position]]; float2 uv; float4 tint; };
  vertex Out place(uint i [[vertex_id]], const device Vertex *v [[buffer(0)]],
                   constant float4 &transform [[buffer(1)]]) {
      return {float4((v[i].pos - transform.xy)*transform.zw,0,1), v[i].uv, v[i].tint};
  }
  fragment float4 paint(Out in [[stage_in]], texture2d<float> page [[texture(0)]],
                        constant uint &pma [[buffer(0)]]) {
      constexpr sampler s(filter::linear, mip_filter::linear, address::clamp_to_edge);
      float4 c = page.sample(s,in.uv);
      c.rgb *= in.tint.rgb * in.tint.a * (pma ? 1.0 : c.a);
      c.a *= in.tint.a;
      return c;
  }
  """

final class GPU {
  static let shared = try? GPU()
  let device: MTLDevice
  let queue: MTLCommandQueue
  var pipelines = [MTLRenderPipelineState]()
  let motions = NSCache<NSURL, Motion>()
  let cache = NSCache<NSURL, Page>()
  init() throws {
    guard let gpu = MTLCreateSystemDefaultDevice(), let q = gpu.makeCommandQueue() else {
      throw PetError("当前设备不支持 Metal")
    }
    device = gpu
    queue = q
    motions.totalCostLimit = 128 * 1024 * 1024
    cache.totalCostLimit = 96 * 1024 * 1024
    let lib = try gpu.makeLibrary(source: shader, options: nil)
    for blend in 0...3 {
      let d = MTLRenderPipelineDescriptor()
      d.vertexFunction = lib.makeFunction(name: "place")
      d.fragmentFunction = lib.makeFunction(name: "paint")
      let a = d.colorAttachments[0]!
      a.pixelFormat = .bgra8Unorm
      a.isBlendingEnabled = true
      a.sourceRGBBlendFactor = blend == 2 ? .destinationColor : .one
      a.destinationRGBBlendFactor =
        blend == 1 ? .one : (blend == 3 ? .oneMinusSourceColor : .oneMinusSourceAlpha)
      a.sourceAlphaBlendFactor = .one
      a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
      pipelines.append(try gpu.makeRenderPipelineState(descriptor: d))
    }
  }
  func page(_ url: URL) throws -> Page {
    if let page = cache.object(forKey: url as NSURL) { return page }
    let page = try Page(url, device)
    cache.setObject(page, forKey: url as NSURL, cost: page.texture.allocatedSize + page.alpha.count)
    return page
  }
}

final class Page {
  let texture: MTLTexture
  let alpha: [UInt8]
  init(_ url: URL, _ device: MTLDevice) throws {
    texture = try MTKTextureLoader(device: device).newTexture(
      URL: url, options: [.SRGB: false, .generateMipmaps: true])
    let w = texture.width
    let h = texture.height
    guard w <= 8192, h <= 8192, let src = CGImageSourceCreateWithURL(url as CFURL, nil),
      let img = CGImageSourceCreateImageAtIndex(src, 0, nil)
    else { throw PetError("无法解码贴图") }
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    try bytes.withUnsafeMutableBytes { raw in
      guard
        let c = CGContext(
          data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { throw PetError("无法读取透明度") }
      c.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    alpha = stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] }
  }
  func opaque(_ uv: SIMD2<Float>) -> Bool {
    let w = texture.width
    let h = texture.height
    let x = max(0, min(w - 1, Int(uv.x * Float(w))))
    let y = max(0, min(h - 1, Int(uv.y * Float(h))))
    return alpha[y * w + x] > 24
  }
}

final class Rig {
  let motion: Motion
  let pages: [Page]
  var premultiplied: [UInt32]
  let center: SIMD2<Float>
  let span: Float
  let footInset: Double
  var time: Float = 0
  var kind = 0
  init(_ model: Model, _ gpu: GPU) throws {
    let baked = model.atlas.deletingPathExtension().appendingPathExtension("arkmotion")
    let prepared = FileManager.default.fileExists(atPath: baked.path)
    let file = prepared ? baked : model.skeleton
    if let existing = gpu.motions.object(forKey: file as NSURL) {
      motion = existing
    } else {
      motion = try prepared ? Motion(file) : Motion(model: model)
      gpu.motions.setObject(motion, forKey: file as NSURL, cost: motion.cost)
    }
    pages = try motion.pages.map { file in
      let url = model.folder.appendingPathComponent(file)
      return try gpu.page(
        FileManager.default.fileExists(atPath: url.path)
          ? url : model.folder.appendingPathComponent(file.lowercased()))
    }
    let lines =
      (try? String(contentsOf: model.atlas, encoding: .utf8))?.components(separatedBy: .newlines)
      ?? []
    var flags: [String: Bool] = [:]
    var active = ""
    for line in lines {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if trimmed.lowercased().hasSuffix(".png") { active = trimmed }
      if trimmed.hasPrefix("pma:") { flags[active] = trimmed.contains("true") }
    }
    premultiplied = motion.pages.map { (flags[$0] ?? model.pma) ? 1 : 0 }
    var lo = SIMD2<Float>(repeating: .infinity)
    var hi = -lo
    for v in motion.clips[0].frames[0].vertices {
      lo = simd_min(lo, SIMD2(v.x, v.y))
      hi = simd_max(hi, SIMD2(v.x, v.y))
    }
    center = (lo + hi) / 2
    span = max(hi.x - lo.x, hi.y - lo.y) * 1.15
    footInset = Double(0.5 - (hi.y - lo.y) / (2 * span))
    guard span.isFinite && span > 0 else { throw PetError("模型大小无效") }
  }
  @discardableResult func play(_ index: Int) -> Float {
    time = 0
    kind = motion.clips[index].duration > 0 ? index : 0
    return motion.clips[index].duration
  }
  func step(_ delta: Float) -> Pose {
    let clip = motion.clips[kind]
    time = (time + delta).truncatingRemainder(dividingBy: clip.duration)
    if let rig = motion.skeleton {
      let frame = rig.pose(kind, time)
      return frame.count == 0 ? motion.clips[0].frames[0] : frame
    }
    let position = time / clip.duration * Float(clip.frames.count)
    let i = min(clip.frames.count - 1, Int(position))
    let a = clip.frames[i]
    let b = clip.frames[(i + 1) % clip.frames.count]
    let weight = position - Float(i)
    guard weight > 0.001, a.count == b.count, a.batches.count == b.batches.count else { return a }
    var result = a
    for j in a.vertices.indices {
      let v = a.vertices[j]
      let w = b.vertices[j]
      if v.u != w.u || v.v != w.v { return a }
      result.vertices[j].x += (w.x - v.x) * weight
      result.vertices[j].y += (w.y - v.y) * weight
    }
    return result
  }
}

final class Stage: MTKView {
  let gpu: GPU
  var rig: Rig
  var mirror = false
  var frameData = Pose()
  var fitDesktop: ((SIMD2<Float>) -> CGFloat)?
  private var extent = SIMD2<Float>(repeating: 1)
  private var desktopSize: CGFloat?

  var transform = SIMD4<Float>()
  var last = CACurrentMediaTime()
  private var action = -1
  private var remaining: Double = 0
  var interacting: Bool { remaining > 0 }
  var pressed: ((NSEvent) -> Void)?
  var dragged: ((NSEvent) -> Void)?
  var released: (() -> Void)?
  var context: ((NSEvent) -> Void)?
  override func mouseDown(with event: NSEvent) { pressed?(event) }
  override func mouseDragged(with event: NSEvent) { dragged?(event) }
  override func mouseUp(with event: NSEvent) { released?() }
  override func rightMouseDown(with event: NSEvent) { context?(event) }
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  init(_ rig: Rig, gpu: GPU) {
    self.rig = rig
    self.gpu = gpu
    super.init(frame: CGRect(x: 0, y: 0, width: 220, height: 220), device: gpu.device)
    isPaused = true
    enableSetNeedsDisplay = false
    wantsLayer = true
    layer?.isOpaque = false
    clearColor = MTLClearColorMake(0, 0, 0, 0)
    colorPixelFormat = .bgra8Unorm
  }
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    updateScale()
  }
  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    updateScale()
  }
  // Standalone transparent panels can start with a zero CAMetalLayer scale even
  // when the drawable size is correct. Keep the compositor in sync with the window.
  private func updateScale() {
    guard let window else { return }
    layer?.contentsScale = max(1, window.backingScaleFactor)
  }
  required init(coder: NSCoder) { fatalError() }
  func play(_ kind: Int, once: Bool = false) {
    if action == kind && !once { return }
    extent = SIMD2(repeating: 1)
    let duration = rig.play(kind)
    action = kind
    remaining = once ? Double(duration) : 0
  }
  func render(walking: Bool, rate: Double = 1) {
    let now = CACurrentMediaTime()
    let dt = min(now - last, 0.1)
    last = now
    remaining -= dt
    if !interacting { play(walking ? 1 : 0) }
    frameData = rig.step(Float(dt * (rig.kind == 1 ? rate : 1)))
    let required = frameData.extent(center: rig.center, span: rig.span)
    extent = simd_max(extent, required)
    desktopSize = fitDesktop?(extent)
    draw()
  }
  override func draw(_ dirtyRect: NSRect) {
    let f = frameData
    guard f.count > 0, bounds.width > 0, bounds.height > 0,
      let buffer = gpu.device.makeBuffer(
        bytes: f.vertices, length: Int(f.count) * MemoryLayout<AMVertex>.stride),
      let command = gpu.queue.makeCommandBuffer(), let pass = currentRenderPassDescriptor,
      let drawable = currentDrawable,
      let encoder = command.makeRenderCommandEncoder(descriptor: pass)
    else { return }
    let size =
      desktopSize.map { Float($0) }
      ?? min(Float(bounds.width) / extent.x, Float(bounds.height) / extent.y)
    let zoom = 2 / rig.span * size
    transform = SIMD4(
      rig.center.x, rig.center.y, (mirror ? -zoom : zoom) / Float(bounds.width),
      zoom / Float(bounds.height))
    encoder.setVertexBuffer(buffer, offset: 0, index: 0)
    encoder.setVertexBytes(&transform, length: 16, index: 1)
    for batch in f.batches {
      let i = Int(batch.page)
      encoder.setRenderPipelineState(gpu.pipelines[Int(batch.blend)])
      encoder.setFragmentTexture(rig.pages[i].texture, index: 0)
      var pma = rig.premultiplied[i]
      encoder.setFragmentBytes(&pma, length: 4, index: 0)
      encoder.drawPrimitives(
        type: .triangle, vertexStart: Int(batch.first), vertexCount: Int(batch.count))
    }
    encoder.endEncoding()
    command.present(drawable)
    command.commit()
  }
  // Sample the actual animated triangle and its texture, including mesh clipping.
  func containsArt(_ point: CGPoint) -> Bool {
    guard bounds.contains(point), transform.z != 0 else { return false }
    let p = SIMD2(
      Float(2 * point.x / bounds.width - 1) / transform.z + transform.x,
      Float(2 * point.y / bounds.height - 1) / transform.w + transform.y)
    func cross(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { a.x * b.y - a.y * b.x }
    let f = frameData
    for batch in f.batches {
      for i in stride(from: Int(batch.first), to: Int(batch.first + batch.count), by: 3) {
        let a = f.vertices[i]
        let b = f.vertices[i + 1]
        let c = f.vertices[i + 2]
        let v = SIMD2(b.x - a.x, b.y - a.y)
        let w = SIMD2(c.x - a.x, c.y - a.y)
        let d = p - SIMD2(a.x, a.y)
        let det = cross(v, w)
        if abs(det) < 0.0001 || a.a < 0.08 { continue }
        let x = cross(d, w) / det
        let y = cross(v, d) / det
        if x >= 0 && y >= 0 && x + y <= 1 {
          let uv = SIMD2(a.u, a.v) * (1 - x - y) + SIMD2(b.u, b.v) * x + SIMD2(c.u, c.v) * y
          if rig.pages[Int(batch.page)].opaque(uv) { return true }
        }
      }
    }
    return false
  }
}
