//
//  TurboFieldfareBackend.swift
//  claudia-cooks
//

import CryptoKit
import Foundation
import OSLog
#if os(iOS)
import TurboFieldfare
import TurboFieldfareServerCore

typealias ModelConnection = ServerModelSession
#else
//* where the engine takes its requests, the helper's address on the Mac
typealias ModelConnection = URL
#endif

@MainActor
final class TurboFieldfareBackend: RecipeInferenceBackend {
    static let shared = TurboFieldfareBackend()

    nonisolated let backendKind: ModelBackendKind = .turboFieldfare

    private struct ChatMessage: Encodable, Equatable, Sendable {
        let role: String
        let content: String
    }

    //* the chat the edits of one recipe share
    private struct ContinuationState: Sendable {
        var messages: [ChatMessage]
        var recipeHash: String
        var editTurnCount: Int
        //* what the conversation already holds, so the next edit still fits the context
        var tokenCount: Int
        //* the language its first message asks for, which a translated recipe no longer has
        let language: RecipeGenerationLanguage
        let framework: RecipeFramework
    }

    private struct PrefixCacheKey: Equatable {
        let framework: RecipeFramework
        let language: RecipeGenerationLanguage
        let measurementSystem: CookingMeasurementSystem?
        let macroPromptMode: RecipeMacroCalculator.MacroPromptMode
        let preferences: String?
        let ingredientPrefix: String?

        var instructions: PrefixCacheKey {
            PrefixCacheKey(
                framework: framework, language: language, measurementSystem: measurementSystem,
                macroPromptMode: macroPromptMode, preferences: preferences, ingredientPrefix: nil
            )
        }
    }

    //* a prompt the server reads before anyone asks for it
    private enum WarmPrompt {
        case recipe(PrefixCacheKey)
        case edit([ChatMessage])

        //* the page can word a recipe a little differently from the reply it came from, so most of an edit prompt is enough
        func covers(_ wanted: WarmPrompt) -> Bool {
            switch (self, wanted) {
            case (.recipe(let read), .recipe(let wanted)):
                return read == wanted
            case (.edit(let read), .edit(let wanted)):
                let text = read.map(\.content).joined(separator: "\n")
                let shared = text.commonPrefix(with: wanted.map(\.content).joined(separator: "\n"), options: .literal)
                return shared.utf8.count * 4 >= text.utf8.count * 3
            default:
                return false
            }
        }

        //* recipes with the same instructions differ only in their ingredients, which come last
        func sharesStart(with wanted: WarmPrompt) -> Bool {
            guard case .recipe(let read) = self, case .recipe(let wanted) = wanted else { return false }
            return read.instructions == wanted.instructions
        }
    }

    private let serverController: TurboFieldfareServerController
    private let logger = Logger(subsystem: "com.liambsullivan.claudia-cooks", category: "TurboFieldfareBackend")
    private var continuationState: ContinuationState?
    private var lastPromptExceededBudget = false
    //* the prompt the server's cache starts with
    private var warmedPrompt: WarmPrompt?
    private var warmedPrefixKey: PrefixCacheKey? {
        if case .recipe(let key) = warmedPrompt { key } else { nil }
    }
    private var prewarmTask: Task<Void, Never>?
    //* what the warm-up in flight has sent, nil while it still waits to start
    private var promptBeingRead: WarmPrompt?
    private var readingTask: Task<Void, Never>?
    #if os(iOS)
    //! a phone reads a prompt in one piece, so stopping it saves no time and drops the start the next prompt shares
    static var letsReadsFinish = true
    //* a warm-up that was stopped or lost while the app was off screen
    private var owesWarmUp = false
    #else
    static var letsReadsFinish = false
    #endif
    //* the recipe whose edits are warm, with the prompt it was written from
    private var recipeReadyToEdit: (recipe: GeneratedRecipe, key: PrefixCacheKey)?
    private var prewarmGeneration = 0
    private var activeIdleWrites = 0
    //* true while the prompt field is being typed in
    var isPromptActive = false
    #if os(iOS)
    //* whether prompts are read before anyone taps the prompt field
    static var readsUnasked: () -> Bool = { false }
    #else
    static var readsUnasked: () -> Bool = { !PowerSource.isOnBattery }
    #endif
    private var lastPrewarmedFramework: RecipeFramework?
    private var lastPrewarmedSelections: RecipeSelections?

    var hasPendingPrewarm: Bool { prewarmTask != nil }
    var hasWarmedPrefix: Bool { warmedPrefixKey != nil }
    var currentPrewarmGeneration: Int { prewarmGeneration }

    func cancelPendingPrewarm() {
        prewarmGeneration &+= 1
        prewarmTask?.cancel()
        prewarmTask = nil
        readingTask?.cancel()
        readingTask = nil
        promptBeingRead = nil
    }

    #if os(iOS)
    var isReadingAhead: Bool { promptBeingRead != nil }

    //* a prompt already being read waits at the GPU gate instead
    func pauseWarmUps() {
        guard hasPendingPrewarm, !isReadingAhead else { return }
        cancelPendingPrewarm()
        owesWarmUp = true
    }

    func engineDidUnload() {
        cancelPendingPrewarm()
        warmedPrompt = nil
        owesWarmUp = true
    }

    func resumeWarmUps() {
        guard owesWarmUp else { return }
        owesWarmUp = false
        restoreWarmPrefix()
    }
    #endif

    private func sharesStartBeingRead(_ prompt: WarmPrompt) -> Bool {
        Self.letsReadsFinish && promptBeingRead?.sharesStart(with: prompt) == true
    }

    //* a warm-up already reading this prompt gets to finish, since stopping it drops what the server has read
    private func finishWarmUp(reading prompt: WarmPrompt) async throws {
        if let promptBeingRead, promptBeingRead.covers(prompt) || sharesStartBeingRead(prompt), let readingTask {
            await withTaskCancellationHandler {
                await readingTask.value
            } onCancel: {
                readingTask.cancel()
            }
            try Task.checkCancellation()
        }
        cancelPendingPrewarm()
    }

    func shouldCommitPrewarm(generation: Int, isCancelled: Bool = Task.isCancelled) -> Bool {
        !isCancelled && prewarmGeneration == generation && activeIdleWrites == 0
    }

    private static let maxContinuationEditTurns = 4
    private static let maxPromptTokenBudget = 768
    private static let maxRecipeTokens = 900

    init(serverController: TurboFieldfareServerController = .shared) {
        self.serverController = serverController
    }

    func availability() async -> MLXAvailability {
        guard TurboFieldfareModelStore.isHardwareSupported else {
            return .modelNotDownloaded(missingModel: TurboFieldfareModelStore.modelIdentifier)
        }

        if TurboFieldfareModelStore.isInstalled() {
            return .ready
        }

        return .modelNotDownloaded(missingModel: TurboFieldfareModelStore.modelIdentifier)
    }

    func invalidateContinuation() {
        continuationState = nil
    }

    //* the helper restarts with the new setting, so nothing it has read is left
    func fastReadingDidChange() {
        cancelPendingPrewarm()
        continuationState = nil
        warmedPrompt = nil
        restoreWarmPrefix()
    }

    //* boots the helper and caches the framework system prompt and selected ingredients in KV memory
    func prewarmGenerationPrefix(
        for framework: RecipeFramework,
        selections: RecipeSelections? = nil
    ) {
        guard TurboFieldfareModelStore.isHardwareSupported,
              TurboFieldfareModelStore.isInstalled() else {
            return
        }

        lastPrewarmedFramework = framework
        lastPrewarmedSelections = selections
        let key = prefixKey(framework: framework, selections: selections)

        if warmedPrefixKey == key {
            return
        }
        if case .recipe(let keyBeingRead) = promptBeingRead, keyBeingRead == key {
            return
        }

        // keep an active recipe's edit KV prefix intact while staying on the same framework
        if continuationState?.framework == framework || recipeReadyToEdit?.key == key {
            return
        }

        recipeReadyToEdit = nil
        warmUp(
            .recipe(key),
            messages: [
                ChatMessage(role: "system", content: Self.generationSystemPrompt(for: key)),
                ChatMessage(role: "user", content: key.ingredientPrefix ?? ".")
            ],
            after: key.ingredientPrefix == nil ? .milliseconds(250) : .milliseconds(500)
        )
    }

    //* reads everything an edit of this recipe sends ahead of the typed request
    private func prewarmEditPrompt(for recipe: GeneratedRecipe, writtenFrom key: PrefixCacheKey) {
        recipeReadyToEdit = (recipe, key)
        guard continuationState?.recipeHash != Self.recipeHash(for: recipe) else { return }
        let language = RecipeGenerationLanguagePreferenceStore.language(forEditing: recipe, request: "")
        let messages = Self.freshEditMessages(for: recipe, language: language, request: "")
        let prompt = WarmPrompt.edit(messages)
        guard warmedPrompt?.covers(prompt) != true, promptBeingRead?.covers(prompt) != true else { return }
        warmUp(prompt, messages: messages, after: .milliseconds(250))
    }

    func prewarmEditPrompt(for recipe: GeneratedRecipe, framework: RecipeFramework, selections: RecipeSelections) {
        guard TurboFieldfareModelStore.isHardwareSupported, TurboFieldfareModelStore.isInstalled() else { return }
        prewarmEditPrompt(for: recipe, writtenFrom: prefixKey(framework: framework, selections: selections))
    }

    private func warmUp(_ prompt: WarmPrompt, messages: [ChatMessage], after debounceDelay: Duration) {
        #if os(iOS)
        guard EnginePause.shared.allowsWarmUps else { return cancelPendingPrewarm() }
        #endif
        guard isPromptActive || Self.readsUnasked() else {
            if !sharesStartBeingRead(prompt) { cancelPendingPrewarm() }
            return
        }
        let earlierRead = sharesStartBeingRead(prompt) ? readingTask : nil
        if earlierRead == nil {
            cancelPendingPrewarm()
        } else {
            prewarmGeneration &+= 1
            if prewarmTask != readingTask { prewarmTask?.cancel() }
        }
        let generation = prewarmGeneration
        prewarmTask = Task { [weak self] in
            defer {
                if let self, self.prewarmGeneration == generation {
                    self.prewarmTask = nil
                    self.promptBeingRead = nil
                    self.readingTask = nil
                }
            }

            do {
                try await Task.sleep(for: debounceDelay)
            } catch {
                return
            }
            await earlierRead?.value

            guard let self, self.shouldCommitPrewarm(generation: generation) else {
                return
            }
            guard await !InferenceActivityTracker.shared.isBusy else {
                return
            }

            do {
                let connection = try await self.serverController.ensureRunning()
                guard await !InferenceActivityTracker.shared.isBusy,
                      self.shouldCommitPrewarm(generation: generation) else {
                    return
                }

                self.promptBeingRead = prompt
                self.readingTask = self.prewarmTask
                //! the server drops its cached prefix when a request is cancelled
                self.warmedPrompt = nil
                _ = try await self.streamChatCompletion(
                    connection: connection,
                    messages: messages,
                    maxCompletionTokens: 1,
                    temperature: 0.0,
                    onAccumulatedText: nil
                )
                guard self.shouldCommitPrewarm(generation: generation),
                      await !InferenceActivityTracker.shared.isBusy else {
                    return
                }
                self.warmedPrompt = prompt
                await self.serverController.markHealthy()
            } catch {
                // warmup is best-effort and never blocks user actions
            }
        }
    }

    private func prefixKey(framework: RecipeFramework, selections: RecipeSelections?) -> PrefixCacheKey {
        let language = RecipeGenerationLanguagePreferenceStore.language(for: selections)
        return PrefixCacheKey(
            framework: framework,
            language: language,
            measurementSystem: CookingMeasurementPreferenceStore.preferredSystem,
            macroPromptMode: RecipeMacroCalculator.promptMode(includeMacros: MacroCalculationsPreferenceStore.isEnabled),
            preferences: lastPromptExceededBudget ? nil : RecipePreferenceCache.promptContext(),
            ingredientPrefix: selections.flatMap {
                Self.prewarmIngredientPrefix(framework: framework, selections: $0, language: language)
            }
        )
    }

    func generateRecipe(
        framework: RecipeFramework,
        selections: RecipeSelections,
        onPartialResponse: (@Sendable (GeneratedRecipe) -> Void)?
    ) async throws -> GeneratedRecipe {
        let includeMacros = MacroCalculationsPreferenceStore.isEnabled
        let key = prefixKey(framework: framework, selections: selections)
        let language = key.language
        try await finishWarmUp(reading: .recipe(key))
        recipeReadyToEdit = nil

        await InferenceActivityTracker.shared.begin()
        defer {
            Task { await InferenceActivityTracker.shared.end() }
        }

        let connection = try await serverController.ensureRunning()
        let requestMessages = [
            ChatMessage(role: "system", content: Self.generationSystemPrompt(for: key)),
            ChatMessage(
                role: "user",
                content: Self.generationUserPrompt(framework: framework, selections: selections, language: language)
            )
        ]

        //! the server drops its cached prefix when a request is cancelled
        warmedPrompt = nil
        var pace = StreamPace(wait: .milliseconds(40))
        let completion = try await streamChatCompletion(
            connection: connection,
            messages: requestMessages,
            maxCompletionTokens: Self.maxRecipeTokens,
            temperature: 0.65
        ) { accumulated in
            guard let onPartialResponse else {
                return
            }

            pace.read {
                guard var partial = RecipeResponseParser.recipe(from: accumulated, isComplete: false) else { return }
                partial.write(in: language)
                onPartialResponse(partial)
            }
        }

        await serverController.markHealthy()
        warmedPrompt = .recipe(key)
        lastPromptExceededBudget = completion.metrics.promptTokens > Self.maxPromptTokenBudget
        logMetrics(completion.metrics, phase: "generate")

        guard var recipe = RecipeResponseParser.recipe(from: completion.content),
              recipe.hasMinimumRecipeContent else {
            continuationState = nil
            throw TurboFieldfareError.invalidRecipePayload
        }

        recipe.syncIngredientsFromEntries()
        recipe.write(in: language)

        //! prefer deterministic USDA totals when coverage is high, falling back to the model's N: estimate
        let servings = recipe.macros?.servings ?? RecipeMacros.parseServings(fromLineFormat: completion.content)
        recipe.macros = RecipeMacroCalculator.finalMacros(for: recipe, includeMacros: includeMacros, servings: servings)

        onPartialResponse?(recipe)

        continuationState = nil
        prewarmEditPrompt(for: recipe, writtenFrom: key)
        return recipe
    }

    func editRecipe(
        _ recipe: GeneratedRecipe,
        framework: RecipeFramework,
        editPrompt: String
    ) async throws -> RecipeEditPatchResult {
        try await editRecipe(recipe, framework: framework, editPrompt: editPrompt, onPartialPatch: nil)
    }

    func editRecipe(
        _ recipe: GeneratedRecipe,
        framework: RecipeFramework,
        editPrompt: String,
        onPartialPatch: (@Sendable (RecipeEditPatchResult) -> Void)?
    ) async throws -> RecipeEditPatchResult {
        let language = RecipeGenerationLanguagePreferenceStore.language(forEditing: recipe, request: editPrompt)
        try await finishWarmUp(reading: .edit(Self.freshEditMessages(for: recipe, language: language, request: "")))
        warmedPrompt = nil

        await InferenceActivityTracker.shared.begin()
        defer {
            Task { await InferenceActivityTracker.shared.end() }
        }

        let connection = try await serverController.ensureRunning()
        let currentHash = Self.recipeHash(for: recipe)
        let asksForLanguage = language.requested(in: editPrompt) != nil

        let shownRecipe = Self.sanitizeUntrustedInput(RecipeEditPrompt.shown(recipe))
        // an edit can be a whole recipe when it changes everything, and one typed by hand can be longer than the model writes
        let maxEditTokens = max(Self.maxRecipeTokens, shownRecipe.utf8.count / 2)

        let canContinue = continuationState.map { state in
            // the prompt of an edit is a recipe at most, with its instructions
            let needed = state.tokenCount + 2 * maxEditTokens
            return state.recipeHash == currentHash && state.language == language && state.editTurnCount < Self.maxContinuationEditTurns
                && needed <= TurboFieldfareModelStore.recommendedMaxContext
        } ?? false

        //* read before the request, since the state may belong to another recipe once it returns
        let continuedTurnCount = continuationState?.editTurnCount ?? 0

        //! store raw assistant text byte-for-byte without sanitization for KV reuse
        let earlierMessages = canContinue ? continuationState?.messages : nil
        let requestMessages = earlierMessages.map {
            $0 + [ChatMessage(role: "user", content: RecipeEditPrompt.request(Self.sanitizeUntrustedInput(editPrompt), recipe: shownRecipe))]
        } ?? Self.freshEditMessages(for: recipe, language: language, request: editPrompt)

        var lastParsedPrefixCount = 0
        var lastEmittedChanges: [RecipeEditAppliedChange] = []
        var lastEmitInstant: ContinuousClock.Instant?
        let completion = try await streamChatCompletion(
            connection: connection,
            messages: requestMessages,
            maxCompletionTokens: maxEditTokens,
            temperature: 0.2
        ) { accumulated in
            guard let onPartialPatch,
                  let completePrefix = Self.completeEditLinesPrefix(from: accumulated),
                  completePrefix.count > lastParsedPrefixCount else {
                return
            }

            let now = ContinuousClock.now
            if let lastEmitInstant, now - lastEmitInstant < .milliseconds(60) {
                return
            }

            lastParsedPrefixCount = completePrefix.count
            guard let partialPatch = Self.partialEditPatch(
                fromCompleteLines: completePrefix, applyingTo: recipe, in: language, asksForLanguage: asksForLanguage
            ),
                  partialPatch.changes != lastEmittedChanges else {
                return
            }

            lastEmittedChanges = partialPatch.changes
            lastEmitInstant = now
            onPartialPatch(partialPatch)
        }

        await serverController.markHealthy()
        logMetrics(completion.metrics, phase: canContinue ? "edit_continuation" : "edit_fresh")

        //! a reply that changed nothing leaves a conversation the model would only repeat, so the next edit starts over
        continuationState = nil
        let reply = completion.isCutOff ? RecipeEditReply.finishedPart(of: completion.content) : completion.content
        let calls = RecipeResponseParser.edits(from: reply, to: recipe)
        guard !calls.isEmpty else {
            throw TurboFieldfareError.invalidRecipeEditPayload
        }

        let patch = RecipeEditToolCallApplier.apply(calls, to: recipe, in: language, asksForLanguage: asksForLanguage)
        guard !patch.changes.isEmpty else {
            return patch
        }
        guard patch.recipe.hasMinimumRecipeContent else {
            throw TurboFieldfareError.invalidRecipeEditPayload
        }

        guard !completion.isCutOff else {
            return patch
        }
        var fixed = patch
        var messages = requestMessages + [ChatMessage(role: "assistant", content: completion.content)]
        var tokenCount = completion.metrics.promptTokens + completion.metrics.completionTokens
        // a translation renames every food, so none of them is left over
        if !asksForLanguage, let leftovers = RecipeEditLeftovers(before: recipe, after: patch.recipe) {
            onPartialPatch?(patch)
            if let retry = try await fixLeftovers(leftovers, in: patch, language: language, after: messages, tokenCount: tokenCount, connection: connection) {
                (fixed, messages, tokenCount) = (retry.patch, retry.messages, retry.tokenCount)
            }
        }
        let nextTurnCount = canContinue ? continuedTurnCount + 1 : 1
        continuationState = ContinuationState(
            messages: messages,
            recipeHash: Self.recipeHash(for: fixed.recipe),
            editTurnCount: nextTurnCount,
            tokenCount: tokenCount,
            language: language,
            framework: framework
        )
        recipeReadyToEdit?.recipe = fixed.recipe

        return fixed
    }

    //* asks once more about the lines an edit left behind, and gives nil when the edit has to stand as it is
    private func fixLeftovers(
        _ leftovers: RecipeEditLeftovers,
        in patch: RecipeEditPatchResult,
        language: RecipeGenerationLanguage,
        after messages: [ChatMessage],
        tokenCount: Int,
        connection: ModelConnection
    ) async throws -> (patch: RecipeEditPatchResult, messages: [ChatMessage], tokenCount: Int)? {
        let request = Self.sanitizeUntrustedInput(leftovers.request(asking: RecipeEditLeftovers.lineReply))
        let maxTokens = max(200, request.utf8.count)
        guard tokenCount + 2 * maxTokens <= TurboFieldfareModelStore.recommendedMaxContext else { return nil }

        let messages = messages + [ChatMessage(role: "user", content: request)]
        let completion: StreamedCompletion
        do {
            completion = try await streamChatCompletion(
                connection: connection, messages: messages, maxCompletionTokens: maxTokens, temperature: 0.2
            )
        } catch {
            try Task.checkCancellation()
            logger.error("The leftover check failed, so the edit stands: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        logMetrics(completion.metrics, phase: "edit_leftovers")
        guard !completion.isCutOff else { return nil }
        return (
            patch.fixing(leftovers, with: RecipeResponseParser.edits(from: completion.content, to: patch.recipe), in: language),
            messages + [ChatMessage(role: "assistant", content: completion.content)],
            completion.metrics.promptTokens + completion.metrics.completionTokens
        )
    }

    func writeIdleText(
        _ request: IdleModelRequest,
        onPartialText: (@Sendable (String) -> Void)?
    ) async throws -> String {
        //! cancel any in-flight warm-up so a modal or background write never races the helper
        cancelPendingPrewarm()
        activeIdleWrites += 1
        defer { activeIdleWrites -= 1 }

        //! the server keeps one cached prefix and this prompt takes it, so the next edit starts from a fresh prompt
        continuationState = nil
        warmedPrompt = nil

        let connection = try await serverController.ensureRunning()

        let completion = try await streamChatCompletion(
            connection: connection,
            messages: [
                ChatMessage(role: "system", content: request.systemPrompt),
                ChatMessage(role: "user", content: Self.sanitizeUntrustedInput(request.userPrompt))
            ],
            maxCompletionTokens: request.maxCompletionTokens,
            temperature: request.temperature
        ) { accumulated in
            onPartialText?(accumulated)
        }

        await serverController.markHealthy()
        logMetrics(completion.metrics, phase: "idle_text")
        return completion.content
    }

    //* puts the last warm prompt back in the server's cache once background writing has given the model back
    func restoreWarmPrefix() {
        if let recipeReadyToEdit {
            prewarmEditPrompt(for: recipeReadyToEdit.recipe, writtenFrom: recipeReadyToEdit.key)
            return
        }
        guard let lastPrewarmedFramework else {
            return
        }
        prewarmGenerationPrefix(for: lastPrewarmedFramework, selections: lastPrewarmedSelections)
    }

    func summarizePreferenceCache(_ cacheText: String) async throws -> String {
        cancelPendingPrewarm()
        let connection = try await serverController.ensureRunning()
        let messages = [
            ChatMessage(
                role: "system",
                content: """
                Summarize private recipe edit logs into at most 4 short markdown bullets of durable cooking preferences (substitutions, preferred or avoided ingredients, style tendencies).
                Return markdown bullets only starting with "- ", under 450 characters total. If evidence is weak, return: - No stable preferences inferred yet.
                """
            ),
            ChatMessage(
                role: "user",
                content: Self.sanitizeUntrustedInput(cacheText)
            )
        ]

        let completion = try await streamChatCompletion(
            connection: connection,
            messages: messages,
            maxCompletionTokens: 180,
            temperature: 0.1
        )
        continuationState = nil
        warmedPrompt = nil
        let trimmed = completion.content.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "- No stable preferences inferred yet." : trimmed
    }

    // MARK: - Prompt builders

    private static func generationSystemPrompt(for key: PrefixCacheKey) -> String {
        generationSystemPrompt(
            framework: key.framework,
            language: key.language,
            measurementSystem: key.measurementSystem,
            macroPromptMode: key.macroPromptMode,
            preferences: key.preferences
        )
    }

    //* the first edit of a recipe, with the typed request at the very end so the rest can be read early
    private static func freshEditMessages(
        for recipe: GeneratedRecipe,
        language: RecipeGenerationLanguage,
        request: String
    ) -> [ChatMessage] {
        let rules = RecipeEditPrompt.rules(
            language: language,
            measurementSystem: CookingMeasurementPreferenceStore.preferredSystem
        )
        let examples = RecipeEditPrompt.examples(includeMacros: MacroCalculationsPreferenceStore.isEnabled).flatMap {
            [ChatMessage(role: "user", content: $0.request), ChatMessage(role: "assistant", content: $0.reply)]
        }
        let edit = RecipeEditPrompt.request(
            sanitizeUntrustedInput(request),
            recipe: sanitizeUntrustedInput(RecipeEditPrompt.shown(recipe))
        )
        return [ChatMessage(role: "system", content: rules)] + examples + [ChatMessage(role: "user", content: edit)]
    }

    static func generationSystemPrompt(
        framework: RecipeFramework,
        language: RecipeGenerationLanguage,
        measurementSystem: CookingMeasurementSystem?,
        macroPromptMode: RecipeMacroCalculator.MacroPromptMode,
        preferences: String?
    ) -> String {
        let unitLine: String? = measurementSystem.map { system in
            switch system {
            case .metric:
                "Units: metric only (g, kg, ml, l, °C)."
            case .usCustomary:
                "Units: US customary only (cups, tbsp, tsp, oz, lb, °F)."
            }
        }
        let macroLine: String = switch macroPromptMode {
        case .servingsOnly:
            "\nN: 4 servings"
        case .full:
            "\nN: 4 servings, 520 kcal, 38 P, 42 C, 22 F"
        }
        let prefBlock: String? = preferences.map {
            "Soft user preferences:\n\(Self.sanitizeUntrustedInput($0))"
        }

        return [
            language.promptOpening,
            "Practical home-cook recipe writer. Use only selected ingredients plus basic pantry staples (salt, pepper, olive or vegetable oil, water, vinegar) when needed.",
            RecipeFramework.oilRule,
            RecipeFramework.sharedCookingSkillGuardrail,
            framework.cookingSkill(for: measurementSystem ?? (language == .english ? nil : .metric)),
            unitLine,
            prefBlock,
            """
            \(RecipeFramework.stepRule) Omit S or K if unnecessary. Use these markers:
            T: Dish Title
            S: One-sentence summary.
            I:
            \(language.ingredientLinesExample(measurementSystem: measurementSystem))
            P:
            1. Short paragraph of related actions.
            K:
            1. Concise tip.\(macroLine)
            \(RecipeFigure.guidance(for: framework, example: language.sectionExample))
            Prefix each optional section line with X: as in X: \(language.sectionExample), and never the N: line.
            \(language.lineFormatReminder)
            """
        ]
        .compactMap { $0 }
        .joined(separator: "\n")
    }

    static func generationUserPrompt(
        framework: RecipeFramework,
        selections: RecipeSelections,
        language: RecipeGenerationLanguage
    ) -> String {
        var sections = ["Framework: \(Self.sanitizeUntrustedInput(framework.title))"]

        let ingredientLines = selections.promptLines(for: framework.applicableCategories)
            .map { Self.sanitizeUntrustedInput($0) }
            .joined(separator: "\n")
        if !ingredientLines.isEmpty {
            sections.append(ingredientLines)
        }

        let variantHints = variantSelectionHints(for: selections, categories: framework.applicableCategories)
        if !variantHints.isEmpty {
            let translateNote = language == .english ? "" : " (translate variant into \(language.promptLanguageName))"
            sections.append("Chosen variants\(translateNote): \(variantHints)")
        }

        //! keep the typed request last so selected ingredients form a cacheable KV prefix
        let customPrompt = Self.sanitizeUntrustedInput(selections.normalizedCustomPrompt)
        if !customPrompt.isEmpty {
            sections.append("Request: \(customPrompt)")
        }

        return sections.joined(separator: "\n\n")
    }

    //* returns the stable framework + ingredient prefix to prewarm while the user picks tags, or nil when empty
    static func prewarmIngredientPrefix(
        framework: RecipeFramework,
        selections: RecipeSelections,
        language: RecipeGenerationLanguage
    ) -> String? {
        guard !selections.ingredientMakeup.isEmpty else {
            return nil
        }

        var ingredientOnly = selections
        ingredientOnly.customPrompt = ""
        return generationUserPrompt(framework: framework, selections: ingredientOnly, language: language)
    }

    //* returns only completed newline-terminated edit lines so half-streamed lines are never applied
    static func completeEditLinesPrefix(from accumulated: String) -> String? {
        guard let lastNewline = accumulated.lastIndex(where: \.isNewline) else {
            return nil
        }
        let prefix = String(accumulated[..<lastNewline])
        return prefix.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : prefix
    }

    static func partialEditPatch(
        fromCompleteLines completeLines: String,
        applyingTo recipe: GeneratedRecipe,
        in language: RecipeGenerationLanguage = .english,
        asksForLanguage: Bool = false
    ) -> RecipeEditPatchResult? {
        let calls = RecipeLineFormatParser.parseEditLines(completeLines)
        guard !calls.isEmpty else {
            return nil
        }
        let patch = RecipeEditToolCallApplier.apply(calls, to: recipe, in: language, asksForLanguage: asksForLanguage, isComplete: false)
        guard !patch.changes.isEmpty, patch.recipe.hasMinimumRecipeContent else {
            return nil
        }
        return patch
    }

    private static func variantSelectionHints(
        for selections: RecipeSelections,
        categories: [IngredientCategory]
    ) -> String {
        categories.flatMap { category -> [String] in
            selections.selectedOptions[category, default: []].compactMap { selection in
                guard let variant = IngredientSelectionLabel.variantLabel(from: selection) else {
                    return nil
                }
                let base = Self.sanitizeUntrustedInput(IngredientSelectionLabel.baseOption(from: selection))
                let cleanVariant = Self.sanitizeUntrustedInput(variant)
                return "\(base)=\(cleanVariant)"
            }
        }
        .joined(separator: ", ")
    }

    // MARK: - Model connection

    private struct StreamedCompletion: Sendable {
        let content: String
        //* the reply reached its token cap before it was done
        let isCutOff: Bool
        let metrics: InferenceMetrics
    }

    #if os(iOS)
    //* the engine runs inside the app here, since iOS has no helper processes
    private func streamChatCompletion(
        connection: ModelConnection,
        messages: [ChatMessage],
        maxCompletionTokens: Int,
        temperature: Double,
        onAccumulatedText: ((String) -> Void)? = nil
    ) async throws -> StreamedCompletion {
        let request = ValidatedChatRequest(
            messages: messages.map { GFTokenizer.Message(role: .init(rawValue: $0.role) ?? .user, content: $0.content) },
            tools: [],
            stream: true,
            includeUsage: true,
            generationConfig: GenerationConfig(
                maxNewTokens: maxCompletionTokens, temperature: Float(temperature), topK: 64, topP: 0.95
            ),
            maximumCompletionTokens: maxCompletionTokens
        )
        let started = ContinuousClock.now
        let (texts, continuation) = AsyncStream.makeStream(of: String.self)
        let reply = Task.detached(priority: .userInitiated) {
            defer { continuation.finish() }
            return try await connection.generate(request) { event in
                if case .content(let text) = event { continuation.yield(text) }
            }
        }

        return try await withTaskCancellationHandler {
            var accumulated = ""
            var ttftMilliseconds: Int?
            for await text in texts where !text.isEmpty {
                if ttftMilliseconds == nil {
                    ttftMilliseconds = Self.milliseconds(since: started)
                    ModelTextSignal.onFirstText?()
                }
                accumulated += text
                onAccumulatedText?(accumulated)
            }
            let completion: ServerCompletion
            do {
                completion = try await reply.value
            } catch {
                try Task.checkCancellation()
                throw TurboFieldfareError.engineFailed(String(describing: error))
            }
            try Task.checkCancellation()
            EngineLog.shared.record(completion, ttftMilliseconds: ttftMilliseconds)
            return StreamedCompletion(
                content: accumulated,
                isCutOff: completion.finishReason == "length",
                metrics: InferenceMetrics(
                    backend: .turboFieldfare,
                    modelID: TurboFieldfareModelStore.serverModelID,
                    promptTokens: completion.usage.promptTokens,
                    cachedTokens: completion.usage.promptTokensDetails.cachedTokens,
                    completionTokens: completion.usage.completionTokens,
                    ttftMilliseconds: ttftMilliseconds,
                    wallMilliseconds: Self.milliseconds(since: started)
                )
            )
        } onCancel: {
            reply.cancel()
        }
    }
    #else
    private struct ChatCompletionRequest: Encodable, Sendable {
        struct StreamOptions: Encodable, Sendable {
            let include_usage: Bool
        }

        let model: String
        let messages: [ChatMessage]
        let max_completion_tokens: Int
        let temperature: Double
        let top_p: Double
        let top_k: Int
        let stream: Bool
        let stream_options: StreamOptions
    }

    private struct SSEChunk: Decodable {
        struct Choice: Decodable {
            struct Delta: Decodable {
                let content: String?
            }
            let delta: Delta?
            let finish_reason: String?
        }

        struct Usage: Decodable {
            struct PromptDetails: Decodable {
                let cached_tokens: Int?
            }
            let prompt_tokens: Int?
            let completion_tokens: Int?
            let prompt_tokens_details: PromptDetails?
        }

        let choices: [Choice]?
        let usage: Usage?
    }

    private func streamChatCompletion(
        connection: ModelConnection,
        messages: [ChatMessage],
        maxCompletionTokens: Int,
        temperature: Double,
        onAccumulatedText: ((String) -> Void)? = nil
    ) async throws -> StreamedCompletion {
        let endpoint = connection.appendingPathComponent("v1/chat/completions")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 300

        let payload = ChatCompletionRequest(
            model: TurboFieldfareModelStore.serverModelID,
            messages: messages,
            max_completion_tokens: maxCompletionTokens,
            temperature: temperature,
            top_p: 0.95,
            top_k: 64,
            stream: true,
            stream_options: .init(include_usage: true)
        )
        request.httpBody = try JSONEncoder().encode(payload)

        let started = ContinuousClock.now
        let (bytes, response) = try await URLSession.shared.bytes(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw TurboFieldfareError.httpError(statusCode: 0, message: "Invalid HTTP response.")
        }

        if httpResponse.statusCode != 200 {
            var errorBody = ""
            for try await line in bytes.lines {
                errorBody += line
                if errorBody.count > 400 { break }
            }
            throw TurboFieldfareError.httpError(statusCode: httpResponse.statusCode, message: errorBody)
        }

        var accumulated = ""
        var ttftMilliseconds: Int?
        var promptTokens = 0
        var cachedTokens = 0
        var completionTokens = 0
        var isCutOff = false
        let decoder = JSONDecoder()

        for try await rawLine in bytes.lines {
            try Task.checkCancellation()

            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.hasPrefix("data:") else {
                continue
            }

            let dataText = line.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
            if dataText == "[DONE]" {
                break
            }

            guard let data = dataText.data(using: .utf8),
                  let chunk = try? decoder.decode(SSEChunk.self, from: data) else {
                continue
            }

            if let usage = chunk.usage {
                promptTokens = usage.prompt_tokens ?? promptTokens
                cachedTokens = usage.prompt_tokens_details?.cached_tokens ?? cachedTokens
                completionTokens = usage.completion_tokens ?? completionTokens
            }

            if chunk.choices?.first?.finish_reason == "length" {
                isCutOff = true
            }

            if let delta = chunk.choices?.first?.delta?.content, !delta.isEmpty {
                if ttftMilliseconds == nil {
                    ttftMilliseconds = Self.milliseconds(since: started)
                    ModelTextSignal.onFirstText?()
                }
                accumulated += delta
                onAccumulatedText?(accumulated)
            }
        }

        try Task.checkCancellation()

        let wallMilliseconds = Self.milliseconds(since: started)
        let metrics = InferenceMetrics(
            backend: .turboFieldfare,
            modelID: TurboFieldfareModelStore.serverModelID,
            promptTokens: promptTokens,
            cachedTokens: cachedTokens,
            completionTokens: completionTokens,
            ttftMilliseconds: ttftMilliseconds,
            wallMilliseconds: wallMilliseconds
        )

        return StreamedCompletion(content: accumulated, isCutOff: isCutOff, metrics: metrics)
    }
    #endif

    private func logMetrics(_ metrics: InferenceMetrics, phase: String) {
        let ttft = metrics.ttftMilliseconds.map(String.init) ?? "n/a"
        logger.info(
            "phase=\(phase) prompt=\(metrics.promptTokens) cached=\(metrics.cachedTokens) completion=\(metrics.completionTokens) ttft_ms=\(ttft) wall_ms=\(metrics.wallMilliseconds)"
        )
    }

    //* strips angle brackets once so user text cannot forge Gemma control markers
    nonisolated static func sanitizeUntrustedInput(_ text: String) -> String {
        text
            .replacingOccurrences(of: "<", with: "(")
            .replacingOccurrences(of: ">", with: ")")
    }

    private static func milliseconds(since start: ContinuousClock.Instant) -> Int {
        let duration = ContinuousClock.now - start
        let seconds = Double(duration.components.seconds)
        let attoseconds = Double(duration.components.attoseconds) / 1e18
        return Int(((seconds + attoseconds) * 1000).rounded())
    }

    private static func recipeHash(for recipe: GeneratedRecipe) -> String {
        let canonical = RecipeLineFormatParser.formatRecipe(recipe)
        let digest = SHA256.hash(data: Data(canonical.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
