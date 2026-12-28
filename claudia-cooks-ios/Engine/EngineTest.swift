//
//  EngineTest.swift
//  claudia-cooks-ios
//

#if DEBUG
import Foundation
import TurboFieldfare
import TurboFieldfareServerCore

//* launched with "-engineTest 3", writes that many recipes in a row and prints how fast each one was
@MainActor
enum EngineTest {
    private static let requests: [(RecipeFramework, String)] = [
        (.soups, "lentil soup with carrots and garlic for 4"),
        (.bowls, "high protein turkey pasta with spinach and mushrooms for 4"),
        (.sautes, "chicken and vegetable rice stir-fry for 4"),
    ]

    static func runIfAsked() async {
        let count = UserDefaults.standard.integer(forKey: "engineTest")
        guard count > 0 else { return }

        report("start slots=\(TurboFieldfareServerController.expertCacheSlots) free=\(os_proc_available_memory() >> 20) MiB")
        await writeGreedyText()
        for index in 0..<count {
            let (framework, prompt) = requests[index % requests.count]
            let started = ContinuousClock.now
            do {
                let recipe = try await RecipeGenerationService().generateRecipe(
                    framework: framework, selections: RecipeSelections(customPrompt: prompt)
                )
                let seconds = (ContinuousClock.now - started) / .seconds(1)
                report("recipe \(index + 1) seconds=\(seconds) title=\(recipe.title) \(EngineLog.shared.lastLine)")
            } catch {
                report("recipe \(index + 1) failed: \(error)")
            }
        }
        report("done")
    }

    //* the same text every time, to compare with the Mac's
    private static func writeGreedyText() async {
        let request = ValidatedChatRequest(
            messages: [.init(role: .user, content: "Write a short recipe for tomato soup.")],
            tools: [], stream: true, includeUsage: true,
            generationConfig: GenerationConfig(maxNewTokens: 64, temperature: 0, topK: 64, topP: 0.95),
            maximumCompletionTokens: 64
        )
        do {
            let session = try await TurboFieldfareServerController.shared.ensureRunning()
            let (texts, continuation) = AsyncStream.makeStream(of: String.self)
            let reply = Task.detached {
                defer { continuation.finish() }
                return try await session.generate(request) { event in
                    if case .content(let text) = event { continuation.yield(text) }
                }
            }
            var text = ""
            for await part in texts { text += part }
            _ = try await reply.value
            report("greedy \(text.debugDescription)")
        } catch {
            report("greedy failed: \(error)")
        }
    }

    private static func report(_ line: String) {
        print("engine-test \(line)")
    }
}
#endif
