#!/bin/sh
# the phone never drops the engine while a request runs or waits, gives the memory back once it ends,
# and loads the next model only after the last one has left memory
set -eu
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

# the real queue, controller and unload steps, around a session with no model in it
{
    cat <<'SWIFT'
import Foundation
import Synchronization

public enum ServerRequestError: Error { case queueFull }
public enum PromptCacheMode: Sendable { case singlePrefix }

public actor ServerModelSession {
    public nonisolated(unsafe) static var loads = 0
    public nonisolated static let alive = Mutex(0)
    public nonisolated(unsafe) static var slowLoad: Gate?
    init() { Self.alive.withLock { $0 += 1 } }
    deinit { Self.alive.withLock { $0 -= 1 } }
    private let turns = ServerCoordinator(queueLimit: 64)
    public nonisolated var isIdle: Bool { turns.isIdle }

    public static func load(
        modelDirectory: URL, maxContext: Int, promptCacheMode: PromptCacheMode, runtimeConfiguration: Int
    ) async throws -> ServerModelSession {
        loads += 1
        await slowLoad?.wait()
        precondition(alive.withLock { $0 } == 0, "a session was loaded next to another one")
        return ServerModelSession()
    }

    // like a prompt held at the GPU gate, it doesn't notice that it was cancelled
    public func generate(until gate: Gate) async throws {
        try await turns.run { await gate.wait() }
    }
}

public actor Gate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    public private(set) var arrivals = 0
    public init() {}
    public func wait() async {
        arrivals += 1
        if !isOpen { await withCheckedContinuation { waiting.append($0) } }
    }
    public func open() {
        isOpen = true
        waiting.forEach { $0.resume() }
        waiting = []
    }
}
SWIFT
    awk '/^public actor ServerCoordinator/,/^}/' Packages/TurboFieldfareKit/Sources/TurboFieldfareServer/Core/ServerInference.swift
} > "$out/core.swift"

cat > "$out/engine.swift" <<'SWIFT'
public enum RuntimeConfiguration {
    public enum phone { public static let expertCacheSlots = 24 }
}
SWIFT

{
    echo 'import Foundation'
    awk '/^actor InferenceActivityTracker/,/^}/' claudia-cooks/Services/Inference/RecipeInferenceBackend.swift
    echo 'enum Unload {'
    awk '/private static func (freeMemory|hasIdleModel)/,/^    }/' claudia-cooks-ios/Engine/EnginePause.swift | sed 's/private static/static/'
    echo '}'
} > "$out/app.swift"
# the session above takes no settings
sed 's/runtimeConfiguration: \.phone/runtimeConfiguration: 0/' claudia-cooks-ios/Engine/OnDeviceEngineController.swift > "$out/controller.swift"

cat > "$out/main.swift" <<'SWIFT'
import Foundation
import TurboFieldfareServerCore

nonisolated enum TurboFieldfareError: Error { case unsupportedHardware, modelNotInstalled, serverStartFailed(String) }
nonisolated enum TurboFieldfareModelStore {
    static let isHardwareSupported = true
    static let modelDirectoryURL = URL(fileURLWithPath: "/dev/null")
    static let recommendedMaxContext = 8192
    static func isInstalled() -> Bool { true }
}
actor MLXModelCache {
    static let shared = MLXModelCache()
    let isLoaded = false
    func unload() {}
}
final class EngineLog {
    static let shared = EngineLog()
    func requestBegan() {}
    func modelLoaded(in seconds: Double) {}
}
final class TurboFieldfareBackend {
    static let shared = TurboFieldfareBackend()
    var isReadingAhead = false
    var unloads = 0
    func engineDidUnload() { unloads += 1 }
}

func until(_ what: String, _ condition: () async -> Bool) async {
    for _ in 0..<500 {
        if await condition() { return }
        try? await Task.sleep(for: .milliseconds(10))
    }
    preconditionFailure(what)
}

let engine = TurboFieldfareServerController.shared
let backend = TurboFieldfareBackend.shared
func asksForTime(_ expected: Bool, _ what: String) async {
    let isAsking = await Unload.hasIdleModel()
    precondition(isAsking == expected, what)
}

// leaving the app only asks for background time when there is a model it can let go of
await asksForTime(false, "no model is loaded")

// a cancelled warm-up is still held at the gate, and a second request waits behind it
// top level variables last to the end, so they are cleared by hand to let a session leave memory
var first: ServerModelSession! = try await engine.ensureRunning()
let gate = Gate(), nextGate = Gate()
let warmUp = Task.detached { [first] in try? await first!.generate(until: gate) }
await until("the warm-up never started") { await gate.arrivals == 1 }
warmUp.cancel()
let next = Task.detached { [first] in try? await first!.generate(until: nextGate) }
try await Task.sleep(for: .milliseconds(100))
let isDroppedEarly = await engine.stopIfIdle()
precondition(!isDroppedEarly, "the engine was dropped under a cancelled warm-up")
let warning = Task { await Unload.freeMemoryWhenIdle() }
try await Task.sleep(for: .milliseconds(1200))
let isSame = try await engine.ensureRunning() === first
precondition(isSame && ServerModelSession.loads == 1 && backend.unloads == 0, "a second engine was loaded next to the first")

// the waiting request keeps the engine too, once the warm-up is gone
await gate.open()
await until("the next request never got its turn") { await nextGate.arrivals == 1 }
try await Task.sleep(for: .milliseconds(1200))
let isStillLoaded = await engine.isLoaded
precondition(isStillLoaded && backend.unloads == 0, "the engine was dropped under the next request")

// the memory warning isn't forgotten
first = nil
await nextGate.open()
await until("the memory was never given back") { await !engine.isLoaded }
await warning.value
_ = await (warmUp.value, next.value)
precondition(backend.unloads == 1)

// a request cancelled while it waits is counted out again
var second: ServerModelSession! = try await engine.ensureRunning()
let held = Gate(), never = Gate()
let running = Task.detached { [second] in try? await second!.generate(until: held) }
await until("the request never started") { await held.arrivals == 1 }
let waiting = Task.detached { [second] in try? await second!.generate(until: never) }
try await Task.sleep(for: .milliseconds(100))
waiting.cancel()
_ = await waiting.value
precondition(!second.isIdle, "the running request was counted out with the waiting one")
await held.open()
_ = await running.value
precondition(second.isIdle, "a finished request still counts")
second = nil

// a recipe being written keeps the engine, and coming back to the app calls the unload off
await InferenceActivityTracker.shared.begin()
let calledOff = Task { await Unload.freeMemoryWhenIdle() }
try await Task.sleep(for: .milliseconds(200))
calledOff.cancel()
await calledOff.value
await asksForTime(false, "a held recipe keeps the model anyway")
await InferenceActivityTracker.shared.end()
await asksForTime(true, "an idle model can go")
backend.isReadingAhead = true
await asksForTime(false, "a held prompt keeps the model anyway")
backend.isReadingAhead = false
let isKept = await engine.isLoaded
precondition(isKept && backend.unloads == 1, "an unload that was called off still ran")
let isDropped = await engine.stopIfIdle()
precondition(isDropped, "an idle engine was kept")

func sessionsInMemory() -> Int { ServerModelSession.alive.withLock { $0 } }
func startRequest(until gate: Gate) async throws -> Task<Void, Never> {
    let session = try await engine.ensureRunning()
    let request = Task.detached { _ = try? await session.generate(until: gate) }
    await until("the request never started") { await gate.arrivals == 1 }
    return request
}
var stops = 0
func switchModel() -> Task<Void, Never> {
    Task {
        await engine.stop()
        precondition(sessionsInMemory() == 0, "the other model would load next to Gemma")
        stops += 1
    }
}

// another model waits for a cancelled prompt, also when it is picked twice
let prompt = Gate()
let stopped = try await startRequest(until: prompt)
stopped.cancel()
let toOther = switchModel(), again = switchModel()
try await Task.sleep(for: .milliseconds(300))
precondition(stops == 0, "the other model didn't wait for the cancelled prompt")
await prompt.open()
await toOther.value
await again.value

// so does Gemma, when the user goes straight back to it
let secondPrompt = Gate()
let stoppedAgain = try await startRequest(until: secondPrompt)
stoppedAgain.cancel()
let away = Task { await engine.stop() }
try await Task.sleep(for: .milliseconds(100))
let loads = ServerModelSession.loads
let back = Task { _ = try await engine.ensureRunning() }
try await Task.sleep(for: .milliseconds(300))
precondition(ServerModelSession.loads == loads, "Gemma was loaded again before its cancelled prompt ended")
await secondPrompt.open()
await away.value
try await back.value
precondition(ServerModelSession.loads == loads + 1 && sessionsInMemory() == 1)

// with nothing running there is nothing to wait for
let idleStop = ContinuousClock.now
await switchModel().value
precondition(ContinuousClock.now - idleStop < .seconds(1), "an idle engine held up the other model")

// a load that was stopped still finishes, and the other model waits for that too
let slowLoad = Gate()
ServerModelSession.slowLoad = slowLoad
let unwanted = Task { _ = try await engine.ensureRunning() }
await until("the load never started") { await slowLoad.arrivals == 1 }
let duringLoad = switchModel()
try await Task.sleep(for: .milliseconds(300))
precondition(stops == 3, "the other model didn't wait for the stopped load")
let loadEnded = ContinuousClock.now
await slowLoad.open()
await duringLoad.value
precondition(ContinuousClock.now - loadEnded < .seconds(1), "the stopped load was held on to")
do {
    try await unwanted.value
    preconditionFailure("a stopped load was used anyway")
} catch is CancellationError {}

// a session that is never released can't block the next model for good
var leaked: ServerModelSession! = try await engine.ensureRunning()
let leakedStop = ContinuousClock.now
await engine.stop()
precondition(ContinuousClock.now - leakedStop < .seconds(10))
precondition(leaked.isIdle)
leaked = nil
print("Engine unload checks passed")
SWIFT

swiftc -swift-version 6 -parse-as-library -emit-library -static -emit-module -module-name TurboFieldfareServerCore \
    -emit-module-path "$out/TurboFieldfareServerCore.swiftmodule" -o "$out/libTurboFieldfareServerCore.a" "$out/core.swift"
swiftc -parse-as-library -emit-library -static -emit-module -module-name TurboFieldfare \
    -emit-module-path "$out/TurboFieldfare.swiftmodule" -o "$out/libTurboFieldfare.a" "$out/engine.swift"
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    -I "$out" -L "$out" -lTurboFieldfareServerCore -lTurboFieldfare \
    "$out/controller.swift" "$out/app.swift" "$out/main.swift" -o "$out/test"
"$out/test"
