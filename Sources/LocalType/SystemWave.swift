import Metal
import QuartzCore

// Use the installed DesignLibrary wave kernel only when its reflected layout matches.
// No Siri process, session or microphone access is required by the renderer.
final class SystemWave {
  let layer = CAMetalLayer()
  private let queue: MTLCommandQueue
  private let pipeline: MTLComputePipelineState
  private let available = DispatchSemaphore(value: 2)

  init?() {
    let url = URL(fileURLWithPath:
      "/System/Library/PrivateFrameworks/DesignLibrary.framework/Resources/default.metallib")
    guard let gpu = MTLCreateSystemDefaultDevice(), let queue = gpu.makeCommandQueue(),
      let library = try? gpu.makeLibrary(URL: url),
      let function = library.makeFunction(name: "siriEffect"),
      let mode = function.functionConstantsDictionary["siriEffectMode"],
      mode.type == .int, mode.index == 0, function.functionConstantsDictionary.count == 1
    else { return nil }
    let constants = MTLFunctionConstantValues()
    var wave: Int32 = 0
    constants.setConstantValue(&wave, type: .int, index: 0)
    var reflection: MTLComputePipelineReflection?
    guard let kernel = try? library.makeFunction(name: "siriEffect", constantValues: constants),
      kernel.functionType == .kernel,
      let state = try? gpu.makeComputePipelineState(function: kernel,
        options: [.bindingInfo, .bufferTypeInfo], reflection: &reflection),
      let bindings = reflection?.bindings, bindings.count == 2,
      let texture = bindings.first(where: { $0.type == .texture }) as? MTLTextureBinding,
      texture.index == 0, texture.textureType == .type2D, texture.access == .writeOnly,
      let u = bindings.first(where: { $0.type == .buffer }) as? MTLBufferBinding,
      u.index == 0, u.bufferDataSize == 272,
      let fields = u.bufferStructType, fields.memberByName("wave")?.offset == 40,
      fields.memberByName("fluidDots")?.offset == 184,
      let parameters = fields.memberByName("wave")?.structType(),
      parameters.memberByName("phase")?.offset == 16,
      parameters.memberByName("low")?.offset == 100,
      parameters.memberByName("highAberration")?.offset == 140
    else { return nil }
    pipeline = state
    self.queue = queue
    layer.device = gpu
    layer.isOpaque = false
    layer.framebufferOnly = false
    layer.pixelFormat = .bgra8Unorm
    layer.frame = CGRect(origin: .zero, size: Indicator.size)
    layer.drawableSize = CGSize(width: Indicator.size.width * 2, height: Indicator.size.height * 2)
    layer.cornerRadius = Indicator.size.height / 2
    layer.masksToBounds = true
    layer.contentsScale = 2
  }

  func render(phase: Double, levels: [Double], power: Double, locked: Bool) {
    guard available.wait(timeout: .now()) == .success else { return }
    guard let command = queue.makeCommandBuffer(), let drawable = layer.nextDrawable(),
      let encoder = command.makeComputeCommandEncoder() else { available.signal(); return }
    let width = drawable.texture.width, height = drawable.texture.height
    let low = Float(max(levels[0], levels[1]))
    let mid = Float(max(levels[2], levels[3]))
    let high = Float(levels[4])
    let p = Float(power)
    // Wave mode uses the first 46 floats. The remaining fields belong to the dot animation.
    var uniforms: [Float] = [
      Float(phase) / 2.5, 1, 0.05, p * 0.35, 2, 0, Float(width), Float(height), 0.5, 0.5,
      0.125, 1.25, 1.25, -1, -Float(phase), 0.84, 0, 16, 8, locked ? 8.5 : 7, 2,
      0, 0, 0, 0.001, 2.5, 35, -26, -13, 0.3, 1.6, 0.8, 0.8, 0, 0,
      low * 0.16, mid * 0.095, high * 0.16, 42, 3.5, 1.5, 0, 10, 6, 200, 4
    ]
    uniforms += Array(repeating: 0, count: 68 - uniforms.count)
    encoder.setComputePipelineState(pipeline)
    encoder.setTexture(drawable.texture, index: 0)
    encoder.setBytes(&uniforms, length: 272, index: 0)
    encoder.dispatchThreads(MTLSize(width: width, height: height, depth: 1),
      threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
    encoder.endEncoding()
    command.present(drawable)
    command.addCompletedHandler { [available] _ in available.signal() }
    command.commit()
  }
}
