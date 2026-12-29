//
//  MLXPause.swift
//  claudia-cooks-ios
//

import Synchronization

//* tells a custom model to stop, since MLX has no gate between its GPU steps like Gemma's engine has
nonisolated final class MLXPause: Sendable {
    static let shared = MLXPause()

    private let state = Mutex(false)

    var isClosed: Bool {
        get { state.withLock { $0 } }
        set { state.withLock { $0 = newValue } }
    }

    func waitUntilOpen() async throws {
        while isClosed {
            try await Task.sleep(for: .milliseconds(200))
        }
    }
}
