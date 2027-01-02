#!/bin/sh
# checks that work on a custom model stops when the phone app leaves the screen, and can start over once it is back
set -eu
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation

let pause = MLXPause()
var starts = 0, ends = 0, stops = 0
func wait(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }
func edit() -> Task<String, Error> {
    Task {
        while true {
            if let text = try await pause.whileOpen({
                starts += 1
                do { try await Task.sleep(for: .milliseconds(300)) } catch { stops += 1; throw error }
                ends += 1
                return "edit"
            }) { return text }
        }
    }
}

// the app leaves the screen twice, and the edit comes back once
let interrupted = edit()
await wait(100)
pause.isClosed = true
await wait(150)
precondition(starts == 1 && stops == 1 && ends == 0, "the edit went on in the background")
await wait(400)
precondition(starts == 1, "the edit started again in the background")
pause.isClosed = false
for _ in 0..<400 where starts == 1 { await wait(5) }
pause.isClosed = true
for _ in 0..<400 where stops == 1 { await wait(5) }
pause.isClosed = false
let text = try await interrupted.value
precondition(text == "edit" && starts == 3 && stops == 2 && ends == 1, "\(starts) starts, \(stops) stops, \(ends) ends")

// one that was sent from the background waits
pause.isClosed = true
let held = edit()
await wait(300)
precondition(starts == 3)
held.cancel()
let result = await held.result
guard case .failure(let error) = result, error is CancellationError else { preconditionFailure("a stopped edit came back") }

// a stop while it is written ends it for good
pause.isClosed = false
let stopped = edit()
await wait(100)
stopped.cancel()
guard case .failure(let error) = await stopped.result, error is CancellationError else { preconditionFailure("a stopped edit came back") }
await wait(300)
precondition(starts == 4 && ends == 1)
print("an edit of a custom model stops off screen, starts over and comes back once")
SWIFT
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    claudia-cooks-ios/Engine/MLXPause.swift "$out/main.swift" -o "$out/test"
"$out/test"
