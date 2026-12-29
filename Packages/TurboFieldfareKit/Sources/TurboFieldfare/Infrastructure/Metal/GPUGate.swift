import Foundation
import Metal

/// Holds GPU work back while the app is off screen. iOS fails any command
/// buffer an app submits from the background, and a failed buffer costs the
/// whole KV cache, so the runner waits here between buffers and carries on from
/// the same token when the gate opens again. macOS never closes it.
public final class GPUGate: @unchecked Sendable {
    public static let shared = GPUGate()

    private let condition = NSCondition()
    private var isClosed = false
    private var inFlight = 0

    public init() {}

    /// Blocks until the gate is open, then submits the buffer.
    func commit(_ commandBuffer: MTLCommandBuffer) {
        condition.lock()
        while isClosed { condition.wait() }
        inFlight += 1
        condition.unlock()
        commandBuffer.addCompletedHandler { [self] _ in
            condition.lock()
            inFlight -= 1
            condition.broadcast()
            condition.unlock()
        }
        commandBuffer.commit()
    }

    /// Stops new submissions and waits for the ones already on the GPU.
    /// Returns false when they outlast `timeout`.
    @discardableResult
    public func close(timeout: TimeInterval = 3) -> Bool {
        condition.lock()
        defer { condition.unlock() }
        isClosed = true
        let deadline = Date(timeIntervalSinceNow: timeout)
        while inFlight > 0 {
            guard condition.wait(until: deadline) else { return inFlight == 0 }
        }
        return true
    }

    public func open() {
        condition.lock()
        isClosed = false
        condition.broadcast()
        condition.unlock()
    }
}
