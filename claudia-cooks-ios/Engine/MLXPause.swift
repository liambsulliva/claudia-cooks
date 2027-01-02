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

    //* nil when the app left the screen before the work was done
    //! MLX says nothing while it writes a tool call, so the pause is watched from beside the work
    func whileOpen<Value: Sendable>(_ work: @escaping @MainActor @Sendable () async throws -> Value) async throws -> Value? {
        try await waitUntilOpen()
        return try await withThrowingTaskGroup(of: Value?.self) { group in
            group.addTask { try await work() }
            group.addTask {
                while !self.isClosed { try await Task.sleep(for: .milliseconds(50)) }
                return nil
            }
            defer { group.cancelAll() }
            return try await group.next() ?? nil
        }
    }
}
