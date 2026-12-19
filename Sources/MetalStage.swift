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
    let cache = NSCache<NSURL, Page>()
    init() throws {
        guard let gpu = MTLCreateSystemDefaultDevice(), let q = gpu.makeCommandQueue() else {
            throw PetError("当前设备不支持 Metal")
        }
        device = gpu
        queue = q
        cache.totalCostLimit = 96*1024*1024
        let lib = try gpu.makeLibrary(source: shader, options:nil)
        for blend in 0...3 {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name:"place")
            d.fragmentFunction = lib.makeFunction(name:"paint")
            let a = d.colorAttachments[0]!
            a.pixelFormat = .bgra8Unorm
            a.isBlendingEnabled = true
            a.sourceRGBBlendFactor = blend == 2 ? .destinationColor : .one
            a.destinationRGBBlendFactor = blend == 1 ? .one : (blend == 3 ? .oneMinusSourceColor : .oneMinusSourceAlpha)
            a.sourceAlphaBlendFactor = .one
            a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            pipelines.append(try gpu.makeRenderPipelineState(descriptor:d))
        }
    }
    func page(_ url: URL) throws -> Page {
        if let page = cache.object(forKey:url as NSURL) { return page }
        let page = try Page(url,device)
        cache.setObject(page,forKey:url as NSURL,cost:page.texture.allocatedSize + page.alpha.count)
        return page
    }
}

final class Page {
    let texture: MTLTexture
    let alpha: [UInt8]
    init(_ url: URL, _ device:MTLDevice) throws {
        texture = try MTKTextureLoader(device:device).newTexture(URL:url,options:[.SRGB:false,.generateMipmaps:true])
        let w = texture.width, h = texture.height
        guard w <= 8192, h <= 8192, let src = CGImageSourceCreateWithURL(url as CFURL,nil),
              let img = CGImageSourceCreateImageAtIndex(src,0,nil) else { throw PetError("无法解码贴图") }
        var bytes = [UInt8](repeating:0,count:w*h*4)
        try bytes.withUnsafeMutableBytes { raw in
            guard let c = CGContext(data:raw.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,
                                   space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { throw PetError("无法读取透明度") }
            c.draw(img,in:CGRect(x:0,y:0,width:w,height:h))
        }
        alpha = stride(from:3,to:bytes.count,by:4).map { bytes[$0] }
    }
    func opaque(_ uv: SIMD2<Float>) -> Bool {
        let w = texture.width, h = texture.height
        let x = max(0,min(w-1,Int(uv.x*Float(w))))
        let y = max(0,min(h-1,Int(uv.y*Float(h))))
        return alpha[y*w+x] > 24
    }
}

final class Rig {
    let handle: OpaquePointer
    var pages = [Page]()
    var premultiplied = [UInt32]()
    let center: SIMD2<Float>
    let span: Float
    init(_ model: Model, _ gpu: GPU) throws {
        let binary = try model.validate()
        guard let rig = amOpen(model.atlas.path,model.skeleton.path,binary ? 1 : 0) else {
            throw PetError("无法加载骨骼，请检查 Spine 3.8 数据和图集")
        }
        handle = rig
        do {
            while let name = amTexture(rig,Int32(pages.count)) {
                let file = String(cString:name)
                guard safeName(file) else { throw PetError("不支持嵌套贴图路径") }
                pages.append(try gpu.page(model.folder.appendingPathComponent(file)))
                premultiplied.append(model.pma ? 1 : 0)
            }
            let frame = amStep(rig,0)
            guard frame.count>0, !pages.isEmpty else { throw PetError("待机动作没有可显示的图层") }
            var lo = SIMD2<Float>(repeating:.infinity), hi = -lo
            for v in UnsafeBufferPointer(start:frame.vertices,count:Int(frame.count)) {
                lo = simd_min(lo,SIMD2(v.x,v.y))
                hi = simd_max(hi,SIMD2(v.x,v.y))
            }
            center = (lo+hi)/2
            span = max(hi.x-lo.x,hi.y-lo.y)*1.15
            guard span.isFinite && span>0 else { throw PetError("模型大小无效") }
        } catch { amClose(rig); throw error }
    }
    deinit { amClose(handle) }
}

final class Stage: MTKView {
    let gpu:GPU
    var rig:Rig
    var mirror = false
    var frameData = AMFrame()
    var transform = SIMD4<Float>()
    var last = CACurrentMediaTime()
    private var action = -1
    private var remaining: Double = 0
    var interacting: Bool { remaining > 0 }
    var pressed: ((NSEvent)->Void)?
    var dragged: (()->Void)?
    var released: (()->Void)?
    var context: ((NSEvent)->Void)?
    override func mouseDown(with event:NSEvent) { pressed?(event) }
    override func mouseDragged(with event:NSEvent) { dragged?() }
    override func mouseUp(with event:NSEvent) { released?() }
    override func rightMouseDown(with event:NSEvent) { context?(event) }
    override var acceptsFirstResponder:Bool { true }
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool { true }

    init(_ rig:Rig, gpu:GPU) {
        self.rig = rig
        self.gpu = gpu
        super.init(frame:CGRect(x:0,y:0,width:220,height:220),device:gpu.device)
        isPaused = true
        enableSetNeedsDisplay = false
        layer?.isOpaque = false
        clearColor = MTLClearColorMake(0,0,0,0)
        colorPixelFormat = .bgra8Unorm
    }
    required init(coder:NSCoder) { fatalError() }
    func play(_ kind:Int, once:Bool = false) {
        if action == kind && !once { return }
        let duration = amPlay(rig.handle,Int32(kind),once ? 0 : 1)
        if duration <= 0 { _ = amPlay(rig.handle,0,1) }
        action = kind
        remaining = once ? Double(duration) : 0
    }
    func render(walking:Bool) {
        let now = CACurrentMediaTime()
        let dt = min(now-last,0.1)
        last = now
        remaining -= dt
        if !interacting { play(walking ? 1 : 0) }
        frameData = amStep(rig.handle,Float(dt))
        draw()
    }
    override func draw(_ dirtyRect:NSRect) {
        let f = frameData
        guard f.count>0, bounds.width>0, bounds.height>0,
              let buffer = gpu.device.makeBuffer(bytes:f.vertices,length:Int(f.count)*MemoryLayout<AMVertex>.stride),
              let command = gpu.queue.makeCommandBuffer(), let pass = currentRenderPassDescriptor,
              let drawable = currentDrawable, let encoder = command.makeRenderCommandEncoder(descriptor:pass) else { return }
        let zoom = 2/rig.span*Float(min(bounds.width,bounds.height))
        transform = SIMD4(rig.center.x,rig.center.y,(mirror ? -zoom : zoom)/Float(bounds.width),zoom/Float(bounds.height))
        encoder.setVertexBuffer(buffer,offset:0,index:0)
        encoder.setVertexBytes(&transform,length:16,index:1)
        for batch in UnsafeBufferPointer(start:f.batches,count:Int(f.batchCount)) {
            let i = Int(batch.page)
            encoder.setRenderPipelineState(gpu.pipelines[Int(batch.blend)])
            encoder.setFragmentTexture(rig.pages[i].texture,index:0)
            var pma = rig.premultiplied[i]
            encoder.setFragmentBytes(&pma,length:4,index:0)
            encoder.drawPrimitives(type:.triangle,vertexStart:Int(batch.first),vertexCount:Int(batch.count))
        }
        encoder.endEncoding()
        command.present(drawable)
        command.commit()
    }
    // Sample the actual animated triangle and its texture, including mesh clipping.
    func containsArt(_ point: CGPoint) -> Bool {
        guard bounds.contains(point), transform.z != 0 else { return false }
        let p = SIMD2(Float(2*point.x/bounds.width-1)/transform.z+transform.x,
                      Float(2*point.y/bounds.height-1)/transform.w+transform.y)
        func cross(_ a:SIMD2<Float>,_ b:SIMD2<Float>)->Float { a.x*b.y-a.y*b.x }
        let f = frameData
        for batch in UnsafeBufferPointer(start:f.batches,count:Int(f.batchCount)) {
            for i in stride(from:Int(batch.first),to:Int(batch.first+batch.count),by:3) {
                let a = f.vertices[i], b = f.vertices[i+1], c = f.vertices[i+2]
                let v = SIMD2(b.x-a.x,b.y-a.y), w = SIMD2(c.x-a.x,c.y-a.y), d = p-SIMD2(a.x,a.y)
                let det = cross(v,w)
                if abs(det)<0.0001 || a.a<0.08 { continue }
                let x = cross(d,w)/det, y = cross(v,d)/det
                if x>=0 && y>=0 && x+y<=1 {
                    let uv = SIMD2(a.u,a.v)*(1-x-y) + SIMD2(b.u,b.v)*x + SIMD2(c.u,c.v)*y
                    if rig.pages[Int(batch.page)].opaque(uv) { return true }
                }
            }
        }
        return false
    }
}
