#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation

enum MLXModelPreferenceStore { static var preferredModelName: String? }

final class MLXClient {
    func downloadModel(_ name: String, progressHandler: (@Sendable (MLXModelDownloadProgress) -> Void)?) async throws {}
    func loadModel(_ name: String) async throws {}
}

final class ModelTurnQueue {
    static let shared = ModelTurnQueue()
    func run(_ work: () async throws -> Void) async throws { try await work() }
}

// takes a moment to let go of the model folder after it is cancelled, like the real one
enum TurboFieldfareModelStore {
    static var running = 0
    static var starts = 0
    static var finish = false
    static func isTurboFieldfareModel(_ name: String) -> Bool { true }
    static func installModel(progressHandler: (@Sendable (MLXModelDownloadProgress) -> Void)?) async throws {
        precondition(running == 0, "two downloads wrote the model at once")
        running += 1
        starts += 1
        defer { running -= 1 }
        let start = starts
        while !finish {
            if Task.isCancelled {
                await Task.detached { try? await Task.sleep(for: .milliseconds(150)) }.value
                progressHandler?(MLXModelDownloadProgress(status: "late \(start)", fraction: 0.9))
                throw URLError(.cancelled)
            }
            progressHandler?(MLXModelDownloadProgress(status: "download \(start)", fraction: 0.5))
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
}

func settle(_ milliseconds: Int = 50) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }

DispatchQueue.global().asyncAfter(deadline: .now() + 30) { fatalError("timed out") }
let downloads = ModelInstallCoordinator()
var completed = 0

downloads.startDownload(modelName: "gemma") { completed += 1 }
await settle()
precondition(downloads.downloadProgress?.status == "download 1")

// a resume right after a pause waits for the first one, and keeps its own state
downloads.cancelDownload()
precondition(!downloads.isDownloading)
downloads.startDownload(modelName: "gemma") { completed += 1 }
await settle(400)
precondition(TurboFieldfareModelStore.starts == 2 && downloads.isDownloading, "the resumed download looks stopped")
precondition(downloads.downloadProgress?.status == "download 2" && downloads.downloadError == nil)

// a pause on its own shows no error
downloads.cancelDownload()
await settle(300)
precondition(!downloads.isDownloading && downloads.downloadProgress == nil && downloads.downloadError == nil && completed == 0)

downloads.startDownload(modelName: "gemma") { completed += 1 }
await settle()
TurboFieldfareModelStore.finish = true
await settle(100)
precondition(completed == 1 && !downloads.isDownloading && downloads.downloadProgress == nil)

// 100% means that all of it is here
precondition(MLXModelDownloadProgress(status: "", fraction: 0.997).percentComplete == 99)
precondition(MLXModelDownloadProgress(status: "", fraction: 1).percentComplete == 100)
print("a paused model download resumes, finishes once and shows no stale state")
exit(0)
SWIFT
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    Services/ModelInstallCoordinator.swift Services/MLX/MLXModelDownloadProgress.swift "$out/main.swift" -o "$out/test"
"$out/test"
