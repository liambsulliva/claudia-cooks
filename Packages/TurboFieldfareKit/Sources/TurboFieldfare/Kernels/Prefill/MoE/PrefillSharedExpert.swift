import Foundation
import Metal

final class PrefillSharedExpert {
    private let shared: SharedExpertRuntime
    private let batched: MPPPrefillAffineQMM?
    private let activationPSO: MTLComputePipelineState

    init(context: MetalContext, weightBits: Int = 8, isBatched: Bool = false) throws {
        self.shared = try SharedExpertRuntime(context: context, weightBits: weightBits)
        self.batched = isBatched ? MPPPrefillAffineQMM(context: context, bits: weightBits, groupSize: Quantization.groupSize) : nil
        self.activationPSO = try context.pipeline("gelu_mul_fp16")
    }

    func encodeBlock(commandBuffer cb: MTLCommandBuffer,
                            x: MTLBuffer,
                            xOffset: Int = 0,
                            y: MTLBuffer,
                            yOffset: Int = 0,
                            gate: SharedExpertInt8Proj,
                            up: SharedExpertInt8Proj,
                            down: SharedExpertInt8Proj,
                            scratchGate: MTLBuffer,
                            scratchGateOffset: Int = 0,
                            scratchUp: MTLBuffer,
                            scratchUpOffset: Int = 0,
                            scratchAct: MTLBuffer,
                            scratchActOffset: Int = 0,
                            queryCount: Int,
                            d: Int,
                            intermediate: Int,
                            xStrideElements: Int,
                            yStrideElements: Int) throws {
        precondition(queryCount >= 0, "queryCount must be non-negative")
        precondition(d > 0, "d must be positive")
        precondition(intermediate > 0, "intermediate must be positive")
        precondition(xStrideElements >= d, "x stride is too small")
        precondition(yStrideElements >= d, "y stride is too small")
        guard gate.rows == UInt32(intermediate), gate.cols == UInt32(d),
              up.rows == UInt32(intermediate), up.cols == UInt32(d),
              down.rows == UInt32(d), down.cols == UInt32(intermediate) else {
            throw SharedExpertInt8Error.dimensionMismatch(
                "expected gate/up=(\(intermediate),\(d)) down=(\(d),\(intermediate))")
        }

        let halfBytes = MemoryLayout<Float16>.stride
        if queryCount >= 2, xStrideElements == d, yStrideElements == d,
           try encodeBatched(commandBuffer: cb, x: x, xOffset: xOffset, y: y, yOffset: yOffset, gate: gate, up: up, down: down,
                             scratchGate: scratchGate, scratchGateOffset: scratchGateOffset, scratchUp: scratchUp, scratchUpOffset: scratchUpOffset,
                             scratchAct: scratchAct, scratchActOffset: scratchActOffset, queryCount: queryCount, d: d, intermediate: intermediate) { return }
        for row in 0..<queryCount {
            try shared.encode(commandBuffer: cb,
                              x: x,
                              xOffset: xOffset + row * xStrideElements * halfBytes,
                              gate: gate,
                              up: up,
                              down: down,
                              y: y,
                              yOffset: yOffset + row * yStrideElements * halfBytes,
                              scratchGate: scratchGate,
                              scratchGateOffset: scratchGateOffset,
                              scratchUp: scratchUp,
                              scratchUpOffset: scratchUpOffset,
                              scratchAct: scratchAct,
                              scratchActOffset: scratchActOffset)
        }
    }

    /// The whole chunk as three batched projections around one activation
    /// pass: gate and up [T, I], activation [T, I], down [T, D]. Returns false
    /// before encoding anything when the batched kernel or the scratch cannot
    /// serve it, so the caller falls back to the per-token loop.
    private func encodeBatched(commandBuffer cb: MTLCommandBuffer,
                               x: MTLBuffer, xOffset: Int,
                               y: MTLBuffer, yOffset: Int,
                               gate: SharedExpertInt8Proj,
                               up: SharedExpertInt8Proj,
                               down: SharedExpertInt8Proj,
                               scratchGate: MTLBuffer, scratchGateOffset: Int,
                               scratchUp: MTLBuffer, scratchUpOffset: Int,
                               scratchAct: MTLBuffer, scratchActOffset: Int,
                               queryCount: Int, d: Int, intermediate: Int) throws -> Bool {
        guard let batched,
              MPPPrefillAffineQMM.supports(k: d, n: intermediate, m: queryCount),
              MPPPrefillAffineQMM.supports(k: intermediate, n: d, m: queryCount),
              d.isMultiple(of: batched.groupSize),
              intermediate.isMultiple(of: batched.groupSize) else {
            return false
        }
        let bytes = queryCount * intermediate * MemoryLayout<Float16>.stride
        guard scratchGateOffset + bytes <= scratchGate.length,
              scratchUpOffset + bytes <= scratchUp.length,
              scratchActOffset + bytes <= scratchAct.length else {
            return false
        }
        func project(_ projection: SharedExpertInt8Proj,
                     _ input: MTLBuffer, _ inputOffset: Int,
                     _ output: MTLBuffer, _ outputOffset: Int) -> Bool {
            batched.encode(commandBuffer: cb,
                           weights: projection.weights, weightsOffset: projection.weightsOffset,
                           scales: projection.scales, scalesOffset: projection.scalesOffset,
                           biases: projection.biases, biasesOffset: projection.biasesOffset,
                           x: input, xOffset: inputOffset,
                           y: output, yOffset: outputOffset,
                           m: queryCount, n: Int(projection.rows), k: Int(projection.cols))
        }
        var encodedGateUpConcurrently = false
        if batched.accepts(scalesOffset: gate.scalesOffset, biasesOffset: gate.biasesOffset,
                           xOffset: xOffset, yOffset: scratchGateOffset,
                           m: queryCount, n: Int(gate.rows), k: Int(gate.cols)),
           batched.accepts(scalesOffset: up.scalesOffset, biasesOffset: up.biasesOffset,
                           xOffset: xOffset, yOffset: scratchUpOffset,
                           m: queryCount, n: Int(up.rows), k: Int(up.cols)) {
            if let encoder = cb.makeComputeCommandEncoder(dispatchType: .concurrent) {
                batched.encode(into: encoder,
                               weights: gate.weights, weightsOffset: gate.weightsOffset,
                               scales: gate.scales, scalesOffset: gate.scalesOffset,
                               biases: gate.biases, biasesOffset: gate.biasesOffset,
                               x: x, xOffset: xOffset,
                               y: scratchGate, yOffset: scratchGateOffset,
                               m: queryCount, n: Int(gate.rows), k: Int(gate.cols))
                batched.encode(into: encoder,
                               weights: up.weights, weightsOffset: up.weightsOffset,
                               scales: up.scales, scalesOffset: up.scalesOffset,
                               biases: up.biases, biasesOffset: up.biasesOffset,
                               x: x, xOffset: xOffset,
                               y: scratchUp, yOffset: scratchUpOffset,
                               m: queryCount, n: Int(up.rows), k: Int(up.cols))
                encoder.endEncoding()
                encodedGateUpConcurrently = true
            }
        }
        if !encodedGateUpConcurrently {
            guard project(gate, x, xOffset, scratchGate, scratchGateOffset),
                  project(up, x, xOffset, scratchUp, scratchUpOffset) else {
                throw SharedExpertInt8Error.dimensionMismatch(
                    "batched shared-expert projection refused after its shape was accepted")
            }
        }
        guard let encoder = cb.makeComputeCommandEncoder() else { return true }
        encoder.setComputePipelineState(activationPSO)
        encoder.setBuffer(scratchGate, offset: scratchGateOffset, index: 0)
        encoder.setBuffer(scratchUp, offset: scratchUpOffset, index: 1)
        encoder.setBuffer(scratchAct, offset: scratchActOffset, index: 2)
        var count = UInt32(queryCount * intermediate)
        encoder.setBytes(&count, length: MemoryLayout<UInt32>.size, index: 3)
        let width = min(activationPSO.maxTotalThreadsPerThreadgroup, 256)
        encoder.dispatchThreads(MTLSize(width: Int(count), height: 1, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: width, height: 1, depth: 1))
        encoder.endEncoding()
        guard project(down, scratchAct, scratchActOffset, y, yOffset) else {
            throw SharedExpertInt8Error.dimensionMismatch(
                "batched shared-expert down projection refused after its shape was accepted")
        }
        return true
    }
}
