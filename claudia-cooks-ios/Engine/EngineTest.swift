//
//  EngineTest.swift
//  claudia-cooks-ios
//

import Foundation
import TurboFieldfare
import TurboFieldfareServerCore
import UIKit

//* launched with "-engineTest 1", writes the start of a recipe, prints how fast it was and quits
@MainActor
enum EngineTest {
    nonisolated static let isRunning = UserDefaults.standard.bool(forKey: "engineTest")
    private static let writtenTokens = 150
    //* the median recipe, from the port's plan
    private static let recipeTokens = 344.0
    private static let leastFreeMemoryMiB = 512

    static func runIfAsked() async {
        guard isRunning else { return }
        UIApplication.shared.isIdleTimerDisabled = true
        if UserDefaults.standard.bool(forKey: "engineDisk") {
            await Task.detached { measureStorage() }.value
            exit(0)
        }
        let setup = EngineSetup.chosen
        report("\(setup.rawValue) start, \(os_proc_available_memory() >> 20) MiB free, heat \(ProcessInfo.processInfo.thermalState.rawValue)")
        setup.save(recipeSeconds: nil)
        do {
            let text = try await write()
            guard let entry = EngineLog.shared.last, entry.completionTokens > 0 else { throw CancellationError() }
            let seconds = entry.prefillSeconds + recipeTokens * entry.decodeSeconds / Double(entry.completionTokens)
            let isRecipe = ["T:", "S:", "I:"].allSatisfy(text.contains)
            let passes = isRecipe && entry.lowestFreeMemoryMiB >= leastFreeMemoryMiB
            if passes { setup.save(recipeSeconds: seconds) }
            report(String(
                format: "%@ load %.1f s, read %d tokens in %.1f s, wrote %d at %.2f tokens/s, recipe %.0f s, least free %d MiB, footprint %d MiB, heat %d, %@",
                setup.rawValue, entry.loadSeconds ?? 0, entry.promptTokens, entry.prefillSeconds, entry.completionTokens,
                Double(entry.completionTokens) / entry.decodeSeconds, seconds, entry.lowestFreeMemoryMiB, entry.footprintMiB, entry.heat,
                passes ? "passed" : isRecipe ? "too little memory" : "not a recipe"
            ))
            if let session = try? await TurboFieldfareServerController.shared.ensureRunning() {
                report("\(setup.rawValue) \(await session.timings)")
            }
            report("\(setup.rawValue) text \(text.debugDescription)")
        } catch {
            report("\(setup.rawValue) failed: \(error)")
        }
        exit(0)
    }

    //* the same prompt and text every time, so setups can be compared
    private static func write() async throws -> String {
        let selections = RecipeSelections(customPrompt: "lentil soup with carrots and garlic for 4")
        let system = TurboFieldfareBackend.generationSystemPrompt(
            framework: .soups, language: .english, measurementSystem: .usCustomary, macroPromptMode: .servingsOnly, preferences: nil
        )
        let user = TurboFieldfareBackend.generationUserPrompt(framework: .soups, selections: selections, language: .english)
        let request = ValidatedChatRequest(
            messages: [.init(role: .system, content: system), .init(role: .user, content: user)],
            tools: [], stream: true, includeUsage: true,
            generationConfig: GenerationConfig(maxNewTokens: writtenTokens, temperature: 0, topK: 64, topP: 0.95),
            maximumCompletionTokens: writtenTokens
        )
        await InferenceActivityTracker.shared.begin()
        let session = try await TurboFieldfareServerController.shared.ensureRunning()
        let completion = try await Task.detached(priority: .userInitiated) {
            try await session.generate(request) { _ in }
        }.value
        EngineLog.shared.record(completion, ttftMilliseconds: nil)
        return completion.content
    }

    //* reads a part of Gemma past the file cache, in pieces of several sizes and with several reads at once
    nonisolated private static func measureStorage() {
        let folder = TurboFieldfareModelStore.modelDirectoryURL.appendingPathComponent("packed_experts")
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).sorted { $0.path < $1.path }
        for (index, (pieceKiB, count)) in [(3360, 1), (3360, 4), (848, 4), (848, 8), (848, 16), (256, 16)].enumerated() where index < files.count {
            let piece = pieceKiB * 1024, total = 384 * 1024 * 1024
            let file = open(files[index].path, O_RDONLY)
            guard file >= 0, fcntl(file, F_NOCACHE, 1) == 0 else { return report("storage failed: \(errno)") }
            defer { close(file) }
            let started = ContinuousClock.now
            let group = DispatchGroup()
            for worker in 0..<count {
                let thread = Thread {
                    var buffer: UnsafeMutableRawPointer?
                    posix_memalign(&buffer, 16 * 1024, piece)
                    for offset in stride(from: worker * piece, to: total, by: count * piece) { _ = pread(file, buffer, piece, off_t(offset)) }
                    free(buffer)
                    group.leave()
                }
                thread.qualityOfService = .userInitiated
                group.enter()
                thread.start()
            }
            group.wait()
            let seconds = (ContinuousClock.now - started) / .seconds(1)
            report(String(format: "storage %d KiB pieces, %d at once: %.2f GB/s", pieceKiB, count, Double(total) / seconds / 1e9))
        }
    }

    nonisolated private static func report(_ line: String) {
        print("engine-test \(line)")
        fflush(stdout)
    }
}
