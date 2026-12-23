// Grows a corner of frost and saves it as a PNG.
// Usage: frost <frost.metal> <out.png> <cells> <steps> <seed> [cold]
import AppKit
import Metal
struct P { var n: Int32; var dt: Float; var cold: Float; var seed: UInt32; var step: Int32; var variant: Int32 }
let a = CommandLine.arguments, n = Int(a[3])!, steps = Int(a[4])!
let dev = MTLCreateSystemDefaultDevice()!, q = dev.makeCommandQueue()!, lib: MTLLibrary
do { lib = try dev.makeLibrary(source: String(contentsOfFile: a[1], encoding: .utf8), options: nil) } catch { print("shader error:", error); exit(1) }
let pipes = Dictionary(uniqueKeysWithValues: ["seedIce", "grow", "soften", "lightIce"].map { ($0, try! dev.makeComputePipelineState(function: lib.makeFunction(name: $0)!)) })
func tex(_ f: MTLPixelFormat = .rgba32Float) -> MTLTexture { let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: n, height: n, mipmapped: false); d.usage = [.shaderRead, .shaderWrite]; d.storageMode = .shared; return dev.makeTexture(descriptor: d)! }
var p = P(n: Int32(n), dt: 0.00016, cold: a.count > 6 ? Float(a[6])! : 0.0, seed: UInt32(a[5])!, step: 0, variant: 0)
func run(_ e: MTLComputeCommandEncoder, _ k: String, _ t: [MTLTexture], _ d: SIMD2<Int32>? = nil) {
    e.setComputePipelineState(pipes[k]!); for (i, x) in t.enumerated() { e.setTexture(x, index: i) }
    e.setBytes(&p, length: MemoryLayout<P>.stride, index: 0); if var d { e.setBytes(&d, length: 8, index: 1) }
    e.dispatchThreads(MTLSize(width: n, height: n, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1)) }
func batch(_ f: (MTLComputeCommandEncoder) -> Void) { let b = q.makeCommandBuffer()!, e = b.makeComputeCommandEncoder()!; f(e); e.endEncoding(); b.commit(); b.waitUntilCompleted(); if let x = b.error { print("gpu error", x); exit(1) } }
var x = tex(), y = tex()
batch { run($0, "seedIce", [x]) }
let t0 = Date()
while Int(p.step) < steps { batch { e in for _ in 0..<12 { p.step += 1; run(e, "grow", [x, y]); swap(&x, &y) } } } // short batches keep the screen smooth
let b = [tex(.rgba16Float), tex(.rgba16Float), tex(.rgba16Float)], tmp = tex(.rgba16Float)
for (i, r) in [3, 12, 60].enumerated() { batch { run($0, "soften", [x, tmp], [Int32(r), 0]) }; batch { run($0, "soften", [tmp, b[i]], [0, Int32(r)]) } }
let out = tex(.rgba8Unorm); batch { run($0, "lightIce", [x] + b + [out]) }
let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
out.getBytes(c.data!, bytesPerRow: n * 4, from: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0)
let W = 900, small = CGContext(data: nil, width: W, height: W, bitsPerComponent: 8, bytesPerRow: W * 4, space: c.colorSpace!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
small.interpolationQuality = .high; small.draw(c.makeImage()!, in: CGRect(x: 0, y: 0, width: W, height: W))
try! NSBitmapImageRep(cgImage: small.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2])); print("grown in", String(format: "%.1f s", Date().timeIntervalSince(t0)))
