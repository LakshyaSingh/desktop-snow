// bake grid <metal> <model> <phase> <voxel> x0 y0 z0 nx ny nz <outdir> ids…   |   bake paint <metal> <model> <phase> <id> <points.raw>
import Foundation
import Metal
struct Grid { var origin: SIMD4<Float>; var n: SIMD4<Int32>; var voxel: Float; var phase: Float; var model: Int32; var z0: Int32 }
let a = CommandLine.arguments, dev = MTLCreateSystemDefaultDevice()!, q = dev.makeCommandQueue()!, src = try! String(contentsOfFile: a[2], encoding: .utf8)
func pipe(_ id: Int, _ f: String) -> MTLComputePipelineState { let o = MTLCompileOptions(); o.mathMode = .safe; o.preprocessorMacros = ["ONLY": NSNumber(value: id)]
  do { return try dev.makeComputePipelineState(function: dev.makeLibrary(source: src, options: o).makeFunction(name: f)!) } catch { print("shader", error); exit(1) } }
func run(_ p: MTLComputePipelineState, _ b: MTLBuffer, _ g: Grid, _ s: MTLSize) { var g = g; let c = q.makeCommandBuffer()!, e = c.makeComputeCommandEncoder()!; e.setComputePipelineState(p); e.setBuffer(b, offset: 0, index: 0); e.setBytes(&g, length: MemoryLayout<Grid>.stride, index: 1)
  e.dispatchThreads(s, threadsPerThreadgroup: s.height > 1 ? MTLSize(width: 8, height: 8, depth: 4) : MTLSize(width: 256, height: 1, depth: 1)); e.endEncoding(); c.commit(); c.waitUntilCompleted(); if let x = c.error { print("gpu", x); exit(1) } }
func f(_ i: Int) -> Float { Float(a[i])! }; func n(_ i: Int) -> Int32 { Int32(a[i])! }
if a[1] == "grid" { var g = Grid(origin: [f(6), f(7), f(8), 0], n: [n(9), n(10), n(11), 0], voxel: f(5), phase: f(4), model: n(3), z0: 0); let count = Int(g.n.x) * Int(g.n.y) * Int(g.n.z), b = dev.makeBuffer(length: count * 4, options: .storageModeShared)!
  for id in a[13...] { let p = pipe(Int(id)!, "grid"); for z in stride(from: 0, to: Int(g.n.z), by: 16) { g.z0 = Int32(z); run(p, b, g, MTLSize(width: Int(g.n.x), height: Int(g.n.y), depth: min(16, Int(g.n.z) - z))) }
    try! Data(bytesNoCopy: b.contents(), count: count * 4, deallocator: .none).write(to: URL(fileURLWithPath: "\(a[12])/\(id).raw")) } }
else { let u = URL(fileURLWithPath: a[6]); let d = try! Data(contentsOf: u), b = d.withUnsafeBytes { dev.makeBuffer(bytes: $0.baseAddress!, length: d.count, options: .storageModeShared)! }
  run(pipe(Int(a[5])!, "paint"), b, Grid(origin: .zero, n: .zero, voxel: 0, phase: f(4), model: n(3), z0: 0), MTLSize(width: d.count / 12, height: 1, depth: 1)); try! Data(bytesNoCopy: b.contents(), count: d.count, deallocator: .none).write(to: u) }
