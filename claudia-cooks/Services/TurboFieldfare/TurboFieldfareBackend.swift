//
//  TurboFieldfareBackend.swift
//  claudia-cooks
//

import CryptoKit
import Foundation
import OSLog

@MainActor
final class TurboFieldfareBackend: RecipeInferenceBackend {
    static let shared = TurboFieldfareBackend()

    nonisolated let backendKind: ModelBackendKind = .turboFieldfare

    private struct ChatMessage: Encodable, Equatable, Sendable {
        let role: String
        let content: String
    }

    private struct ContinuationState: Sendable {
        var messages: [ChatMessage]
        var recipeHash: String
        var editTurnCount: Int
        //* what the conversation already holds, so the next edit still fits the context
        var tokenCount: Int
        //* edit lines moved the numbers of the lines the conversation shows
        var hasMovedLines = false
    }

    private struct PrefixCacheKey: Equatable {
        let framework: RecipeFramework
        let language: RecipeGenerationLanguage
        let measurementSystem: CookingMeasurementSystem?
        let macroPromptMode: RecipeMacroCalculator.MacroPromptMode
        let preferences: String?
        let ingredientPrefix: String?
    }

    private let serverController: TurboFieldfareServerController
    private let logger = Logger(subsystem: "com.liambsullivan.claudia-cooks", category: "TurboFieldfareBackend")
    private var continuationState: ContinuationState?
    private var lastPromptExceededBudget = false
    private var warmedPrefixKey: PrefixCacheKey?
    private var prewarmTask: Task<Void, Never>?
    private var prewarmGeneration = 0
    private var activeIdleWrites = 0
    private var lastPrewarmedFramework: RecipeFramework?
    private var lastPrewarmedSelections: RecipeSelections?

    var hasPendingPrewarm: Bool { prewarmTask != nil }
    var hasWarmedPrefix: Bool { warmedPrefixKey != nil }
    var currentPrewarmGeneration: Int { prewarmGeneration }

    func cancelPendingPrewarm() {
        prewarmGeneration &+= 1
        prewarmTask?.cancel()
        prewarmTask = nil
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
        let includeMacros = MacroCalculationsPreferenceStore.isEnabled
        let macroPromptMode = RecipeMacroCalculator.promptMode(
            includeMacros: includeMacros,
            framework: framework,
            selections: selections
        )
        let language = RecipeGenerationLanguagePreferenceStore.preferredLanguage
        let measurementSystem = CookingMeasurementPreferenceStore.preferredSystem
        let preferences = lastPromptExceededBudget ? nil : RecipePreferenceCache.promptContext()
        let ingredientPrefix = selections.flatMap {
            Self.prewarmIngredientPrefix(framework: framework, selections: $0, language: language)
        }
        let key = PrefixCacheKey(
            framework: framework,
            language: language,
            measurementSystem: measurementSystem,
            macroPromptMode: macroPromptMode,
            preferences: preferences,
            ingredientPrefix: ingredientPrefix
        )

        if warmedPrefixKey == key {
            return
        }

        // keep an active recipe's edit KV prefix intact while staying on the same framework
        if continuationState != nil, warmedPrefixKey?.framework == framework {
            return
        }

        let debounceDelay: Duration = ingredientPrefix == nil ? .milliseconds(250) : .milliseconds(500)
        cancelPendingPrewarm()
        let generation = prewarmGeneration
        prewarmTask = Task { [weak self] in
            defer {
                if let self, self.prewarmGeneration == generation {
                    self.prewarmTask = nil
                }
            }

            do {
                try await Task.sleep(for: debounceDelay)
            } catch {
                return
            }

            guard let self, self.shouldCommitPrewarm(generation: generation) else {
                return
            }
            guard await !InferenceActivityTracker.shared.isBusy else {
                return
            }

            do {
                let baseURL = try await self.serverController.ensureRunning()
                guard self.shouldCommitPrewarm(generation: generation),
                      await !InferenceActivityTracker.shared.isBusy else {
                    return
                }

                let systemPrompt = Self.generationSystemPrompt(
                    framework: framework,
                    language: language,
                    measurementSystem: measurementSystem,
                    macroPromptMode: macroPromptMode,
                    preferences: preferences
                )
                let messages = [
                    ChatMessage(role: "system", content: systemPrompt),
                    ChatMessage(role: "user", content: ingredientPrefix ?? ".")
                ]
                _ = try await self.streamChatCompletion(
                    baseURL: baseURL,
                    messages: messages,
                    maxCompletionTokens: 1,
                    temperature: 0.0,
                    onAccumulatedText: nil
                )
                guard self.shouldCommitPrewarm(generation: generation),
                      await !InferenceActivityTracker.shared.isBusy else {
                    return
                }
                self.warmedPrefixKey = key
                await self.serverController.markHealthy()
            } catch {
                // warmup is best-effort and never blocks user actions
            }
        }
    }

    func generateRecipe(
        framework: RecipeFramework,
        selections: RecipeSelections,
        onPartialResponse: (@Sendable (GeneratedRecipe) -> Void)?
    ) async throws -> GeneratedRecipe {
        cancelPendingPrewarm()

        await InferenceActivityTracker.shared.begin()
        defer {
            Task { await InferenceActivityTracker.shared.end() }
        }

        let baseURL = try await serverController.ensureRunning()
        let includeMacros = MacroCalculationsPreferenceStore.isEnabled
        let macroPromptMode = RecipeMacroCalculator.promptMode(
            includeMacros: includeMacros,
            framework: framework,
            selections: selections
        )
        let language = RecipeGenerationLanguagePreferenceStore.preferredLanguage
        let measurementSystem = CookingMeasurementPreferenceStore.preferredSystem
        let preferences = lastPromptExceededBudget ? nil : RecipePreferenceCache.promptContext()

        let systemPrompt = Self.generationSystemPrompt(
            framework: framework,
            language: language,
            measurementSystem: measurementSystem,
            macroPromptMode: macroPromptMode,
            preferences: preferences
        )
        let userPrompt = Self.generationUserPrompt(
            framework: framework,
            selections: selections,
            language: language
        )
        let ingredientPrefix = Self.prewarmIngredientPrefix(
            framework: framework,
            selections: selections,
            language: language
        )
        let requestMessages = [
            ChatMessage(role: "system", content: systemPrompt),
            ChatMessage(role: "user", content: userPrompt)
        ]

        //! the server drops its cached prefix when a request is cancelled
        warmedPrefixKey = nil
        var didEmitFirstPartial = false
        var lastParseInstant: ContinuousClock.Instant?
        let completion = try await streamChatCompletion(
            baseURL: baseURL,
            messages: requestMessages,
            maxCompletionTokens: Self.maxRecipeTokens,
            temperature: 0.65
        ) { accumulated in
            guard let onPartialResponse else {
                return
            }

            let now = ContinuousClock.now
            if didEmitFirstPartial,
               let lastParseInstant,
               now - lastParseInstant < .milliseconds(40) {
                return
            }

            if let partial = RecipeResponseParser.recipe(from: accumulated, isComplete: false) {
                didEmitFirstPartial = true
                lastParseInstant = now
                onPartialResponse(partial)
            }
        }

        await serverController.markHealthy()
        warmedPrefixKey = PrefixCacheKey(
            framework: framework,
            language: language,
            measurementSystem: measurementSystem,
            macroPromptMode: macroPromptMode,
            preferences: preferences,
            ingredientPrefix: ingredientPrefix
        )
        lastPromptExceededBudget = completion.metrics.promptTokens > Self.maxPromptTokenBudget
        logMetrics(completion.metrics, phase: "generate")

        guard var recipe = RecipeResponseParser.recipe(from: completion.content),
              recipe.hasMinimumRecipeContent else {
            continuationState = nil
            throw TurboFieldfareError.invalidRecipePayload
        }

        recipe.syncIngredientsFromEntries()

        //! prefer deterministic USDA totals when coverage is high, falling back to the model's N: estimate
        if includeMacros {
            let servings = recipe.macros?.servings ?? RecipeMacros.parseServings(fromLineFormat: completion.content)
            recipe.macros = RecipeMacroCalculator.resolvedMacros(for: recipe, servings: servings)
        } else {
            recipe.macros = nil
        }

        onPartialResponse?(recipe)

        //! store raw assistant text byte-for-byte without sanitization for KV reuse
        continuationState = ContinuationState(
            messages: requestMessages + [ChatMessage(role: "assistant", content: completion.content)],
            recipeHash: Self.recipeHash(for: recipe),
            editTurnCount: 0,
            tokenCount: completion.metrics.promptTokens + completion.metrics.completionTokens
        )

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
        //* a warm-up that follows background writing must not hold an edit up
        cancelPendingPrewarm()

        await InferenceActivityTracker.shared.begin()
        defer {
            Task { await InferenceActivityTracker.shared.end() }
        }

        let baseURL = try await serverController.ensureRunning()
        let language = RecipeGenerationLanguagePreferenceStore.preferredLanguage
        let measurementSystem = CookingMeasurementPreferenceStore.preferredSystem
        let includeMacros = MacroCalculationsPreferenceStore.isEnabled
        let sanitizedEdit = Self.sanitizeUntrustedInput(editPrompt)
        let currentHash = Self.recipeHash(for: recipe)

        let formattedRecipe = Self.sanitizeUntrustedInput(RecipeEditReply.labelled(recipe))
        // an edit can be a whole recipe when it changes everything, and one typed by hand can be longer than the model writes
        let maxEditTokens = max(Self.maxRecipeTokens, formattedRecipe.utf8.count / 2)

        let canContinue = continuationState.map { state in
            // the prompt of an edit is a recipe at most, with its instructions
            let needed = state.tokenCount + 2 * maxEditTokens
            return state.recipeHash == currentHash && state.editTurnCount < Self.maxContinuationEditTurns
                && needed <= TurboFieldfareModelStore.recommendedMaxContext
        } ?? false

        //* read before the request, since the state may belong to another recipe once it returns
        let continuedTurnCount = continuationState?.editTurnCount ?? 0

        let requestMessages: [ChatMessage]
        if canContinue, let state = continuationState {
            let userTurn = continuationEditUserPrompt(
                editPrompt: sanitizedEdit,
                turnIndex: state.editTurnCount,
                movedRecipe: state.editTurnCount == 0 || state.hasMovedLines ? formattedRecipe : nil,
                language: language,
                measurementSystem: measurementSystem,
                includeMacros: includeMacros
            )
            requestMessages = state.messages + [ChatMessage(role: "user", content: userTurn)]
        } else {
            let systemPrompt = freshEditSystemPrompt(
                language: language,
                measurementSystem: measurementSystem,
                includeMacros: includeMacros
            )
            let userTurn = """
            Framework: \(Self.sanitizeUntrustedInput(framework.title))

            Current recipe:
            \(formattedRecipe)

            Edit request: \(sanitizedEdit)
            Edit lines only:
            """
            requestMessages = [
                ChatMessage(role: "system", content: systemPrompt),
                ChatMessage(role: "user", content: userTurn)
            ]
        }

        var lastParsedPrefixCount = 0
        var lastEmittedChanges: [RecipeEditAppliedChange] = []
        var lastEmitInstant: ContinuousClock.Instant?
        let completion = try await streamChatCompletion(
            baseURL: baseURL,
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
            guard let partialPatch = Self.partialEditPatch(fromCompleteLines: completePrefix, applyingTo: recipe),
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

        let patch = RecipeEditToolCallApplier.apply(calls, to: recipe)
        guard !patch.changes.isEmpty else {
            return patch
        }
        guard patch.recipe.hasMinimumRecipeContent else {
            throw TurboFieldfareError.invalidRecipeEditPayload
        }

        guard !completion.isCutOff else {
            return patch
        }
        let nextTurnCount = canContinue ? continuedTurnCount + 1 : 1
        continuationState = ContinuationState(
            messages: requestMessages + [ChatMessage(role: "assistant", content: completion.content)],
            recipeHash: Self.recipeHash(for: patch.recipe),
            editTurnCount: nextTurnCount,
            tokenCount: completion.metrics.promptTokens + completion.metrics.completionTokens,
            hasMovedLines: !RecipeEditReply.isRewrite(reply) && calls.contains { $0.name.hasPrefix("add_") || $0.name.hasPrefix("remove_") }
        )

        return patch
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
        warmedPrefixKey = nil

        let baseURL = try await serverController.ensureRunning()

        let completion = try await streamChatCompletion(
            baseURL: baseURL,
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

    //* puts the generation prompt back in the server's cache once background writing has given the model back
    func restoreWarmPrefix() {
        guard let lastPrewarmedFramework else {
            return
        }
        prewarmGenerationPrefix(for: lastPrewarmedFramework, selections: lastPrewarmedSelections)
    }

    func summarizePreferenceCache(_ cacheText: String) async throws -> String {
        cancelPendingPrewarm()
        let baseURL = try await serverController.ensureRunning()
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
            baseURL: baseURL,
            messages: messages,
            maxCompletionTokens: 180,
            temperature: 0.1
        )
        continuationState = nil
        warmedPrefixKey = nil
        let trimmed = completion.content.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "- No stable preferences inferred yet." : trimmed
    }

    // MARK: - Prompt builders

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
        let langLine: String? = language == .english
            ? nil
            : "Language: write all recipe text, ingredient names, and variants in \(language.promptLanguageName). Keep section markers T:, S:, I:, P:, K:, N: in English."
        let macroLine: String = switch macroPromptMode {
        case .off:
            ""
        case .servingsOnly:
            "\nN: 4 servings"
        case .full:
            "\nN: 4 servings, 520 kcal, 38 P, 42 C, 22 F"
        }
        let exampleIngredients = measurementSystem == .metric
            ? """
            1. 450 g | chicken | breast
            2. 30 ml | olive oil
            """
            : """
            1. 1 lb | chicken | breast
            2. 2 tbsp | olive oil
            """
        let prefBlock: String? = preferences.map {
            "Soft user preferences:\n\(Self.sanitizeUntrustedInput($0))"
        }

        return [
            "Practical home-cook recipe writer. Use only selected ingredients plus basic pantry staples (salt, pepper, oil, water, vinegar) when needed.",
            RecipeFramework.sharedCookingSkillGuardrail,
            framework.cookingSkill(for: measurementSystem),
            unitLine,
            langLine,
            prefBlock,
            """
            Adapt the number of steps to the dish. Omit S or K if unnecessary. Use these markers:
            T: Dish Title
            S: One-sentence summary.
            I:
            \(exampleIngredients)
            P:
            1. Concise cooking step.
            K:
            1. Concise tip.\(macroLine)
            \(RecipeFigure.guidance(for: framework))
            Prefix each of these lines with X: as in X: Storage: Chill overnight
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
        applyingTo recipe: GeneratedRecipe
    ) -> RecipeEditPatchResult? {
        let calls = RecipeLineFormatParser.parseEditLines(completeLines)
        guard !calls.isEmpty else {
            return nil
        }
        let patch = RecipeEditToolCallApplier.apply(calls, to: recipe)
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

    //! worked examples, since the model copies the labels of a bare list of commands into its reply
    private func editLinesGrammar(includeMacros: Bool) -> String {
        let nutrition = includeMacros ? "\nN: 1 servings, 240 kcal, 5 P, 30 C, 12 F" : ""
        let scaledNutrition = includeMacros ? "\nset N: 4 servings, 240 kcal, 5 P, 30 C, 12 F" : ""
        let macroRule = includeMacros ? " Set N, per serving, only when the ingredients or servings change." : ""
        return """
        Reply with edit lines only, one for each line that changes. Never repeat a line that stays the same. The commands are set (T, S, N, X), replace, add and remove. Every label means the line as the recipe shows it, even after an add or a remove, and gets one command at most. An add goes right after its label. When a food goes, fix every title, summary, step and tip that names it.\(macroRule)

        Example recipe:
        T: Tomato Toast
        S: Crisp buttered toast with ripe tomato.
        I1: 2 slices | bread
        I2: 1 tbsp | butter | softened
        I3: 1 | tomato | sliced
        P1: Toast the bread until golden.
        P2: Spread with butter.
        P3: Top with tomato and serve.
        K1: Butter the toast while it is hot.\(nutrition)

        Edit request: no butter, use olive oil
        set S: Crisp toast with olive oil and ripe tomato.
        replace I2: 1 tbsp | olive oil
        replace P2: Drizzle with olive oil.
        replace K1: Add the oil while the toast is hot.

        Edit request: add basil
        add I3: 4 leaves | basil | torn
        replace P3: Top with tomato and basil and serve.

        Edit request: leave out the tomato
        set T: Butter Toast
        set S: Crisp buttered toast.
        remove I3
        replace P3: Serve.

        Edit request: make it for 4
        replace I1: 8 slices | bread
        replace I2: 4 tbsp | butter | softened
        replace I3: 4 | tomato | sliced\(scaledNutrition)

        Edit request: call it Breakfast Toast and say how to store it
        set T: Breakfast Toast
        set X: Storage: Best eaten right away.
        """
    }

    private func continuationEditUserPrompt(
        editPrompt: String,
        turnIndex: Int,
        movedRecipe: String?,
        language: RecipeGenerationLanguage,
        measurementSystem: CookingMeasurementSystem?,
        includeMacros: Bool
    ) -> String {
        var sections = movedRecipe.map { ["Current recipe:\n\($0)"] } ?? []
        if turnIndex == 0 {
            sections.append(editLinesGrammar(includeMacros: includeMacros))
            sections.append(language.editLineReminder)
        }
        if let measurementSystem {
            sections.append("Use \(Self.editUnits(measurementSystem)), unless the request asks for others.")
        }
        //! the request comes last, with the rule the model forgets first
        sections.append("Edit request: \(editPrompt)\nEdit lines only:")
        return sections.joined(separator: "\n")
    }

    private static func editUnits(_ system: CookingMeasurementSystem) -> String {
        system == .metric ? "metric units" : "US customary units"
    }

    private func freshEditSystemPrompt(
        language: RecipeGenerationLanguage,
        measurementSystem: CookingMeasurementSystem?,
        includeMacros: Bool
    ) -> String {
        var lines = [language.promptOpening, "Minimal recipe patch editor."]
        if let measurementSystem {
            lines.append("Use \(Self.editUnits(measurementSystem)), unless the request asks for others.")
        }
        lines.append(editLinesGrammar(includeMacros: includeMacros))
        lines.append(language.editLineReminder)
        return lines.joined(separator: "\n")
    }

    // MARK: - HTTP SSE client

    private struct StreamedCompletion: Sendable {
        let content: String
        //* the reply reached its token cap before it was done
        let isCutOff: Bool
        let metrics: InferenceMetrics
    }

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
        baseURL: URL,
        messages: [ChatMessage],
        maxCompletionTokens: Int,
        temperature: Double,
        onAccumulatedText: ((String) -> Void)? = nil
    ) async throws -> StreamedCompletion {
        let endpoint = baseURL.appendingPathComponent("v1/chat/completions")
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
