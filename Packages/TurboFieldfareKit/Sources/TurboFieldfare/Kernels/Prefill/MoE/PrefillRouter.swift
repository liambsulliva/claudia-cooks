import Foundation
import Metal

@frozen
public struct PrefillTokenExpertPair: Equatable, Sendable {
    public var token: UInt32
    public var expert: UInt32
    public var rank: UInt32
    public var weightBitsAndReserved: UInt32

    public init(token: UInt32, expert: UInt32, rank: UInt32, weight: Float16) {
        self.token = token
        self.expert = expert
        self.rank = rank
        self.weightBitsAndReserved = UInt32(weight.bitPattern)
    }

    public init(token: UInt32, expert: UInt32, rank: UInt32, weightBitsAndReserved: UInt32) {
        self.token = token
        self.expert = expert
        self.rank = rank
        self.weightBitsAndReserved = weightBitsAndReserved
    }

    public var weight: Float16 {
        Float16(bitPattern: UInt16(truncatingIfNeeded: weightBitsAndReserved))
    }
}

final class PrefillRouter {
    private let pso: MTLComputePipelineState
    private let device: MTLDevice
    private let tiledLogitsPSO: MTLComputePipelineState?
    private let topKFromLogitsPSO: MTLComputePipelineState?
    private var tiledLogitsScratch: MTLBuffer?

    init(context: MetalContext, isTiled: Bool = false) throws {
        self.pso = try context.pipeline("prefill_router_gemma4_block")
        self.device = context.device
        self.tiledLogitsPSO = isTiled ? try context.pipeline("prefill_router_gemma4_logits_tiled", constants: [], maxTotalThreadsPerThreadgroup: 256) : nil
        self.topKFromLogitsPSO = isTiled ? try context.pipeline("prefill_router_topk_softmax_from_logits", constants: [], maxTotalThreadsPerThreadgroup: 256) : nil
    }

    private func ensureLogitsScratch(bytes: Int) -> MTLBuffer? {
        guard bytes > 0 else { return nil }
        if let existing = tiledLogitsScratch, existing.length >= bytes {
            return existing
        }
        guard let buf = device.makeBuffer(length: bytes, options: .storageModePrivate) else {
            return nil
        }
        buf.label = "prefill.router.logits"
        tiledLogitsScratch = buf
        return buf
    }

    func encodeGemma4Block(commandBuffer: MTLCommandBuffer,
                                  weights: MTLBuffer,
                                  weightsOffset: Int = 0,
                                  scales: MTLBuffer,
                                  scalesOffset: Int = 0,
                                  biases: MTLBuffer,
                                  biasesOffset: Int = 0,
                                  hidden: MTLBuffer,
                                  hiddenOffset: Int = 0,
                                  effectiveScale: MTLBuffer,
                                  effectiveScaleOffset: Int = 0,
                                  perExpertScale: MTLBuffer,
                                  perExpertScaleOffset: Int = 0,
                                  outIndices: MTLBuffer,
                                  outIndicesOffset: Int = 0,
                                  outWeights: MTLBuffer,
                                  outWeightsOffset: Int = 0,
                                  queryCount: UInt32,
                                  numExperts: UInt32,
                                  d: UInt32,
                                  topK: UInt32,
                                  hiddenStrideElements: UInt32) {
        precondition(queryCount > 0, "queryCount must be positive")
        precondition(numExperts <= 256, "numExperts > 256 is not supported")
        precondition(topK > 0 && topK <= 64, "topK must be in 1...64")
        precondition(d % UInt32(Quantization.groupSize) == 0,
                     "D must be a multiple of \(Quantization.groupSize)")
        precondition(hiddenStrideElements >= d, "hidden stride is too small")
        if queryCount >= 16,
           let logitsPSO = tiledLogitsPSO, let topKPSO = topKFromLogitsPSO,
           logitsPSO.maxTotalThreadsPerThreadgroup >= 256,
           topKPSO.maxTotalThreadsPerThreadgroup >= 256,
           let logitsBuf = ensureLogitsScratch(bytes: Int(queryCount) * Int(numExperts) * MemoryLayout<Float>.stride) {
            guard let enc = commandBuffer.makeComputeCommandEncoder() else {
                return
            }
            enc.setComputePipelineState(logitsPSO)
            enc.setBuffer(weights, offset: weightsOffset, index: 0)
            enc.setBuffer(scales, offset: scalesOffset, index: 1)
            enc.setBuffer(biases, offset: biasesOffset, index: 2)
            enc.setBuffer(hidden, offset: hiddenOffset, index: 3)
            enc.setBuffer(effectiveScale, offset: effectiveScaleOffset, index: 4)
            enc.setBuffer(logitsBuf, offset: 0, index: 5)
            var tVar = queryCount
            var neVar = numExperts
            var dVar = d
            var strideVar = hiddenStrideElements
            enc.setBytes(&tVar, length: MemoryLayout<UInt32>.size, index: 6)
            enc.setBytes(&neVar, length: MemoryLayout<UInt32>.size, index: 7)
            enc.setBytes(&dVar, length: MemoryLayout<UInt32>.size, index: 8)
            enc.setBytes(&strideVar, length: MemoryLayout<UInt32>.size, index: 9)
            enc.dispatchThreadgroups(
                MTLSize(width: (Int(numExperts) + 15) / 16,
                        height: (Int(queryCount) + 15) / 16,
                        depth: 1),
                threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
            // Same serial encoder executes both dispatches atomically in order,
            // guaranteeing logitsBuf is written before top-K reads it.
            enc.setComputePipelineState(topKPSO)
            enc.setBuffer(logitsBuf, offset: 0, index: 0)
            enc.setBuffer(perExpertScale, offset: perExpertScaleOffset, index: 1)
            enc.setBuffer(outIndices, offset: outIndicesOffset, index: 2)
            enc.setBuffer(outWeights, offset: outWeightsOffset, index: 3)
            var topKVar = topK
            enc.setBytes(&tVar, length: MemoryLayout<UInt32>.size, index: 4)
            enc.setBytes(&neVar, length: MemoryLayout<UInt32>.size, index: 5)
            enc.setBytes(&topKVar, length: MemoryLayout<UInt32>.size, index: 6)
            enc.dispatchThreadgroups(
                MTLSize(width: (Int(queryCount) + 7) / 8, height: 1, depth: 1),
                threadsPerThreadgroup: MTLSize(width: 256, height: 1, depth: 1))
            enc.endEncoding()
            return
        }
        guard let enc = commandBuffer.makeComputeCommandEncoder() else { return }
        enc.setComputePipelineState(pso)
        enc.setBuffer(weights, offset: weightsOffset, index: 0)
        enc.setBuffer(scales, offset: scalesOffset, index: 1)
        enc.setBuffer(biases, offset: biasesOffset, index: 2)
        enc.setBuffer(hidden, offset: hiddenOffset, index: 3)
        enc.setBuffer(effectiveScale, offset: effectiveScaleOffset, index: 4)
        enc.setBuffer(perExpertScale, offset: perExpertScaleOffset, index: 5)
        enc.setBuffer(outIndices, offset: outIndicesOffset, index: 6)
        enc.setBuffer(outWeights, offset: outWeightsOffset, index: 7)
        var tVar = queryCount
        var neVar = numExperts
        var dVar = d
        var topKVar = topK
        var strideVar = hiddenStrideElements
        enc.setBytes(&tVar, length: MemoryLayout<UInt32>.size, index: 8)
        enc.setBytes(&neVar, length: MemoryLayout<UInt32>.size, index: 9)
        enc.setBytes(&dVar, length: MemoryLayout<UInt32>.size, index: 10)
        enc.setBytes(&topKVar, length: MemoryLayout<UInt32>.size, index: 11)
        enc.setBytes(&strideVar, length: MemoryLayout<UInt32>.size, index: 12)
        let tgWidth = min(max(Int(numExperts), 32), pso.maxTotalThreadsPerThreadgroup)
        enc.dispatchThreadgroups(MTLSize(width: Int(queryCount), height: 1, depth: 1),
                                 threadsPerThreadgroup: MTLSize(width: tgWidth, height: 1, depth: 1))
        enc.endEncoding()
    }

    static func makeTokenExpertPairs(indices: [UInt32],
                                            weights: [Float16],
                                            queryCount: Int,
                                            topK: Int) -> [PrefillTokenExpertPair] {
        precondition(queryCount >= 0, "queryCount must be non-negative")
        precondition(topK >= 0, "topK must be non-negative")
        precondition(indices.count == queryCount * topK, "indices count mismatch")
        precondition(weights.count == queryCount * topK, "weights count mismatch")
        var pairs: [PrefillTokenExpertPair] = []
        pairs.reserveCapacity(indices.count)
        for token in 0..<queryCount {
            for rank in 0..<topK {
                let i = token * topK + rank
                pairs.append(PrefillTokenExpertPair(token: UInt32(token),
                                                    expert: indices[i],
                                                    rank: UInt32(rank),
                                                    weight: weights[i]))
            }
        }
        return pairs
    }
}
