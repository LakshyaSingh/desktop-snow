// Renders the models in scene.metal and snowman.metal to PNGs.
// Usage: render <file.metal> <out-dir> deer|sleigh|snowman <pixels wide> <samples> <frames>
import AppKit
import Metal
struct Args { var size: SIMD2<Float>; var centre: SIMD2<Float>; var width: Float; var phase: Float; var model: Int32; var samples: Int32; var y0: Int32 }
let a = CommandLine.arguments, isDeer = a[3] == "deer", isSnowman = a[3] == "snowman", W = Int(a[4])!, frames = Int(a[6])!
let H = isDeer ? W : isSnowman ? W * 6 / 5 : W * 23 / 25
let dev = MTLCreateSystemDefaultDevice()!, q = dev.makeCommandQueue()!
let lib: MTLLibrary
do { lib = try dev.makeLibrary(source: String(contentsOfFile: a[1], encoding: .utf8), options: nil) } catch { print("shader error:", error); exit(1) }
let pipe = try! dev.makeComputePipelineState(function: lib.makeFunction(name: "render")!)
for f in 0..<frames {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: W, height: H, mipmapped: false)
    d.usage = [.shaderWrite]; d.storageMode = .shared
    let t = dev.makeTexture(descriptor: d)!
    var arg = Args(size: [Float(W), Float(H)], centre: isDeer ? [0.17, 1.28] : isSnowman ? [0, 1.09] : [0.06, 1.13], width: isDeer ? 2.75 : isSnowman ? 1.9 : 2.9, phase: Float(f) / Float(frames), model: isDeer ? 0 : 1, samples: Int32(a[5])!, y0: 0)
    for y in stride(from: 0, to: H, by: 32) { // in strips, so the screen never stalls
        arg.y0 = Int32(y)
        let b = q.makeCommandBuffer()!, e = b.makeComputeCommandEncoder()!
        e.setComputePipelineState(pipe); e.setTexture(t, index: 0); e.setBytes(&arg, length: MemoryLayout<Args>.stride, index: 0)
        e.dispatchThreads(MTLSize(width: W, height: min(32, H - y), depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
        e.endEncoding(); b.commit(); b.waitUntilCompleted()
        if let err = b.error { print("gpu error", err); exit(1) }
    }
    let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    t.getBytes(c.data!, bytesPerRow: W * 4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0)
    try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(a[2])/\(a[3])-\(String(format: "%02d", f)).png"))
}
