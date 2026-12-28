//
//  TurboFieldfareServerController.swift
//  claudia-cooks
//

import AppKit
import Darwin
import Foundation
import OSLog
import os

actor TurboFieldfareServerController {
    static let shared = TurboFieldfareServerController()

    private let logger = Logger(subsystem: "com.liambsullivan.claudia-cooks", category: "TurboFieldfareServer")
    //* the helper's process id, readable while the app quits, when nothing can wait for the actor
    private nonisolated static let runningHelper = OSAllocatedUnfairLock<pid_t?>(initialState: nil)
    private var process: Process?
    private var activePort: Int?
    private var readsFast = false
    private var startupTask: Task<URL, Error>?
    private var lastHealthyAt: ContinuousClock.Instant?
    private var terminationObserverInstalled = false

    func ensureRunning() async throws -> URL {
        installTerminationObserverIfNeeded()

        if let startupTask {
            return try await startupTask.value
        }

        // the helper takes its settings when it starts
        if process != nil, readsFast != FastReadingPreferenceStore.isEnabled {
            stopProcess()
        }

        if let process, process.isRunning, let port = activePort {
            let baseURL = URL(string: "http://127.0.0.1:\(port)")!
            if let lastHealthyAt, ContinuousClock.now - lastHealthyAt < .seconds(15) {
                return baseURL
            }
            if await isHealthy(at: baseURL) {
                self.lastHealthyAt = ContinuousClock.now
                return baseURL
            }
            //! a cancelled health check fails too, and must not kill a healthy server
            try Task.checkCancellation()
            stopProcess()
        }

        let task = Task<URL, Error> {
            try await self.launchServer()
        }
        startupTask = task

        do {
            let url = try await task.value
            if startupTask == task { startupTask = nil }
            self.lastHealthyAt = ContinuousClock.now
            return url
        } catch {
            if startupTask == task { startupTask = nil }
            throw error
        }
    }

    func markHealthy() {
        lastHealthyAt = ContinuousClock.now
    }

    func markUnhealthy() {
        lastHealthyAt = nil
    }

    func stop() {
        startupTask?.cancel()
        startupTask = nil
        lastHealthyAt = nil
        stopProcess()
    }

    private func installTerminationObserverIfNeeded() {
        guard !terminationObserverInstalled else {
            return
        }
        terminationObserverInstalled = true

        Task { @MainActor in
            NotificationCenter.default.addObserver(
                forName: NSApplication.willTerminateNotification,
                object: nil,
                queue: .main
            ) { _ in
                //! the app exits as soon as this returns, so the helper has to be killed here and not in a task
                Self.killHelper()
            }
        }
    }

    private nonisolated static func killHelper() {
        runningHelper.withLock { pid in
            if let pid { kill(pid, SIGKILL) }
            pid = nil
        }
        try? FileManager.default.removeItem(at: TurboFieldfareModelStore.pidFileURL)
    }

    nonisolated static let expandedCacheMemoryFloorBytes: UInt64 = 16 * 1024 * 1024 * 1024

    nonisolated static func serverArguments(
        modelPath: String,
        port: Int,
        maxContext: Int,
        physicalMemoryBytes: UInt64 = ProcessInfo.processInfo.physicalMemory,
        readsFast: Bool = false
    ) -> [String] {
        var arguments = [
            "--model", modelPath,
            "--port", String(port),
            "--model-id", TurboFieldfareModelStore.serverModelID,
            "--max-context", String(maxContext),
            "--prompt-cache-mode", "single-prefix",
            "--prefill-chunk-tokens", readsFast ? "1024" : "256",
            "--rdadvise", "bounded"
        ]

        //! fast reading uses experts in place, and more slots only take memory from the file cache it reads through
        if readsFast {
            return arguments + ["--fast-prefill", "on", "--expert-cache-slots", "16"]
        }

        //! keep 8 GB Macs at 16 expert cache slots and off speculative early reads
        if physicalMemoryBytes >= expandedCacheMemoryFloorBytes {
            arguments += [
                "--expert-cache-slots", "32",
                "--early-expert-read", "router"
            ]
        }

        return arguments
    }

    private func launchServer() async throws -> URL {
        guard TurboFieldfareModelStore.isHardwareSupported else {
            throw TurboFieldfareError.unsupportedHardware
        }

        let modelURL = TurboFieldfareModelStore.modelDirectoryURL
        guard TurboFieldfareModelStore.isInstalled(at: modelURL) else {
            throw TurboFieldfareError.modelNotInstalled
        }

        guard let helperURL = helperBinaryURL() else {
            throw TurboFieldfareError.helperBinaryMissing
        }

        //! unload MLX before starting TurboFieldfare so both never share 8 GB RAM
        await MLXModelCache.shared.unload()
        // the model can be switched while the other one unloads
        try Task.checkCancellation()
        cleanupStalePidIfNeeded()

        let port = try allocateFreeLoopbackPort()
        let maxContext = TurboFieldfareModelStore.recommendedMaxContext

        let readsFast = FastReadingPreferenceStore.isEnabled
        self.readsFast = readsFast
        let child = Process()
        child.executableURL = helperURL
        child.arguments = Self.serverArguments(
            modelPath: modelURL.path,
            port: port,
            maxContext: maxContext,
            readsFast: readsFast
        )

        let errorPipe = Pipe()
        let outputPipe = Pipe()
        child.standardError = errorPipe
        child.standardOutput = outputPipe

        let logCollector = ServerStartupLogCollector()
        errorPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let line = String(data: data, encoding: .utf8) else {
                return
            }
            logCollector.append(line)
        }
        outputPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let line = String(data: data, encoding: .utf8) else {
                return
            }
            logCollector.append(line)
        }

        child.terminationHandler = { ended in
            let endedID = ended.processIdentifier
            Self.runningHelper.withLock { if $0 == endedID { $0 = nil } }
        }
        try child.run()
        let childID = child.processIdentifier
        Self.runningHelper.withLock { $0 = childID }
        self.process = child
        self.activePort = port
        writePidFile(pid: child.processIdentifier)

        let baseURL = URL(string: "http://127.0.0.1:\(port)")!
        let deadline = ContinuousClock.now + .seconds(120)

        while ContinuousClock.now < deadline {
            try Task.checkCancellation()

            if !child.isRunning {
                let tail = logCollector.summary()
                stopProcess()
                throw TurboFieldfareError.serverStartFailed(
                    tail.isEmpty ? "Exited with status \(child.terminationStatus)." : tail
                )
            }

            if await isHealthy(at: baseURL) {
                logger.info("TurboFieldfareServer ready on port \(port) maxContext=\(maxContext)")
                return baseURL
            }

            try await Task.sleep(for: .milliseconds(250))
        }

        let tail = logCollector.summary()
        stopProcess()
        throw TurboFieldfareError.serverStartFailed(
            tail.isEmpty ? "Timed out waiting for health check." : tail
        )
    }

    private func stopProcess() {
        if let process {
            if process.isRunning {
                process.terminate()
                let deadline = Date().addingTimeInterval(2.0)
                while process.isRunning && Date() < deadline {
                    Thread.sleep(forTimeInterval: 0.05)
                }
                if process.isRunning {
                    kill(process.processIdentifier, SIGKILL)
                }
            }
            (process.standardError as? Pipe)?.fileHandleForReading.readabilityHandler = nil
            (process.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        }
        process = nil
        activePort = nil
        lastHealthyAt = nil
        removePidFile()
    }

    private func helperBinaryURL() -> URL? {
        guard let executableDirectory = Bundle.main.executableURL?.deletingLastPathComponent() else {
            return nil
        }

        let candidate = executableDirectory.appendingPathComponent("TurboFieldfareServer", isDirectory: false)
        if FileManager.default.isExecutableFile(atPath: candidate.path) {
            return candidate
        }

        return nil
    }

    private func isHealthy(at baseURL: URL) async -> Bool {
        let healthURL = baseURL.appendingPathComponent("health")
        var request = URLRequest(url: healthURL)
        request.timeoutInterval = 2

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    private func allocateFreeLoopbackPort() throws -> Int {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw TurboFieldfareError.serverStartFailed("Could not create socket.")
        }
        defer { close(fd) }

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else {
            throw TurboFieldfareError.serverStartFailed("Could not bind loopback port.")
        }

        var boundAddr = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameResult = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                getsockname(fd, sockPtr, &len)
            }
        }
        guard nameResult == 0 else {
            throw TurboFieldfareError.serverStartFailed("Could not read bound loopback port.")
        }

        let port = Int(UInt16(bigEndian: boundAddr.sin_port))
        guard (1...65535).contains(port) else {
            throw TurboFieldfareError.serverStartFailed("Allocated invalid port \(port).")
        }
        return port
    }

    private func writePidFile(pid: Int32) {
        let pidURL = TurboFieldfareModelStore.pidFileURL
        try? FileManager.default.createDirectory(
            at: pidURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? "\(pid)\n".write(to: pidURL, atomically: true, encoding: .utf8)
    }

    private func removePidFile() {
        try? FileManager.default.removeItem(at: TurboFieldfareModelStore.pidFileURL)
    }

    private func cleanupStalePidIfNeeded() {
        let pidURL = TurboFieldfareModelStore.pidFileURL
        guard let raw = try? String(contentsOf: pidURL, encoding: .utf8),
              let pid = Int32(raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              pid > 1 else {
            return
        }

        //! only terminate if the stale process still exists under this user
        if kill(pid, 0) == 0 {
            _ = kill(pid, SIGTERM)
        }
        removePidFile()
    }
}

private final class ServerStartupLogCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []

    func append(_ chunk: String) {
        lock.lock()
        defer { lock.unlock() }
        for line in chunk.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                lines.append(trimmed)
                if lines.count > 20 {
                    lines.removeFirst()
                }
            }
        }
    }

    func summary() -> String {
        lock.lock()
        defer { lock.unlock() }
        return lines.suffix(6).joined(separator: " | ")
    }
}
