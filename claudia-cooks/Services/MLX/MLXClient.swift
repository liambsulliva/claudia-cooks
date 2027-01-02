//
//  MLXClient.swift
//  claudia-cooks
//

import Foundation
import HuggingFace
import MLXLLM
import MLXLMCommon

struct MLXClient: RecipeInferenceBackend, Sendable {
    nonisolated let backendKind: ModelBackendKind = .mlx
    private let configuration: MLXConfiguration
    private let modelCache: MLXModelCache

    init(
        configuration: MLXConfiguration = .shared,
        modelCache: MLXModelCache = .shared
    ) {
        self.configuration = configuration
        self.modelCache = modelCache
    }

    var preferredModelName: String? {
        MLXModelPreferenceStore.preferredModelName
    }

    var activeModel: String {
        preferredModelName ?? TurboFieldfareModelStore.modelIdentifier
    }

    func availability() async -> MLXAvailability {
        if await resolvedGenerationModel() != nil {
            return .ready
        }

        return .modelNotDownloaded(missingModel: activeModel)
    }

    func downloadModel(
        _ modelName: String,
        progressHandler: (@Sendable (MLXModelDownloadProgress) -> Void)? = nil
    ) async throws {
        try await modelCache.download(
            modelName: modelName,
            configuration: configuration,
            progressHandler: progressHandler
        )
        progressHandler?(.loading)
    }

    func loadModel(_ modelName: String) async throws {
        await InferenceActivityTracker.shared.begin()
        defer {
            Task { await InferenceActivityTracker.shared.end() }
        }

        _ = try await modelCache.container(modelName: modelName, configuration: configuration)
    }

    func isModelDownloaded(_ modelName: String) async -> Bool {
        await modelCache.isModelDownloaded(
            modelName: modelName,
            configuration: configuration
        )
    }

    func downloadedModels(in modelNames: [String]) async -> Set<String> {
        var downloaded: Set<String> = []

        for modelName in modelNames {
            if await isModelDownloaded(modelName) {
                downloaded.insert(modelName)
            }
        }

        return downloaded
    }

    @discardableResult
    func removeDownloadedModel(_ modelName: String) async throws -> Bool {
        try await modelCache.removeModel(
            modelName: modelName,
            configuration: configuration
        )
    }

    func generateRecipe(
        framework: RecipeFramework,
        selections: RecipeSelections,
        onPartialResponse: (@Sendable (GeneratedRecipe) -> Void)? = nil
    ) async throws -> GeneratedRecipe {
        await InferenceActivityTracker.shared.begin()
        defer {
            Task { await InferenceActivityTracker.shared.end() }
        }

        guard let modelName = await resolvedGenerationModel() else {
            throw MLXClientError.modelNotFound(activeModel)
        }

        // read once, so a click on the dock while this recipe is written is for the next one
        let includeMacros = MacroCalculationsPreferenceStore.isEnabled
        let container = try await modelCache.container(
            modelName: modelName,
            configuration: configuration
        )

        var recipe = GeneratedRecipe(
            title: "Generating recipe…",
            summary: "",
            macros: nil,
            ingredients: [],
            steps: [],
            tips: []
        )

        let language = RecipeGenerationLanguagePreferenceStore.language(for: selections)
        recipe.language = language
        let titleSummaryResponse = try await streamChatResponse(
            container: container,
            instructions: titleSummarySystemPrompt(for: framework, language: language),
            userMessage: titleSummaryUserPrompt(framework: framework, selections: selections),
            maxTokens: 180,
            isWorthShowing: { text in
                RecipeResponseParser.recipe(from: text, expecting: .title, isComplete: false)?.hasMinimumTitleSummaryContent == true
            }
        ) { partialText in
            guard let partial = RecipeResponseParser.recipe(from: partialText, expecting: .title, isComplete: false) else {
                return
            }

            if partial.hasMinimumTitleSummaryContent {
                recipe.title = partial.title
                recipe.summary = partial.summary
            }
            onPartialResponse?(recipe)
        }

        guard let titleSummaryRecipe = RecipeResponseParser.recipe(from: titleSummaryResponse, expecting: .title),
              titleSummaryRecipe.hasMinimumTitleSummaryContent else {
            throw MLXClientError.invalidRecipePayload
        }

        recipe.title = titleSummaryRecipe.title
        recipe.summary = titleSummaryRecipe.summary
        onPartialResponse?(recipe)

        let ingredientsResponse = try await streamChatResponse(
            container: container,
            instructions: ingredientsSystemPrompt(for: framework, language: language),
            userMessage: ingredientsUserPrompt(
                framework: framework,
                selections: selections,
                language: language,
                title: recipe.title,
                summary: recipe.summary
            ),
            maxTokens: 420
        ) { partialText in
            guard let partial = RecipeResponseParser.recipe(from: partialText, expecting: .ingredients, isComplete: false) else {
                return
            }

            if !partial.ingredientEntries.isEmpty {
                recipe.applyStructuredIngredientEntries(partial.ingredientEntries)
                recipe.write(in: language)
            }
            onPartialResponse?(recipe)
        }

        guard let ingredientsRecipe = RecipeResponseParser.recipe(from: ingredientsResponse, expecting: .ingredients),
              ingredientsRecipe.hasMinimumIngredientsListContent else {
            throw MLXClientError.invalidRecipePayload
        }

        recipe.applyStructuredIngredientEntries(ingredientsRecipe.ingredientEntries)
        recipe.write(in: language)
        let servings = ingredientsRecipe.macros?.servings.flatMap { $0 > 0 ? $0 : nil }
        onPartialResponse?(recipe)

        let instructionsResponse = try await streamChatResponse(
            container: container,
            instructions: instructionsSystemPrompt(for: framework, language: language),
            userMessage: instructionsUserPrompt(
                framework: framework,
                selections: selections,
                ingredients: recipe.ingredients,
                title: recipe.title,
                summary: recipe.summary
            ),
            maxTokens: 760
        ) { partialText in
            guard let partial = RecipeResponseParser.recipe(from: partialText, expecting: .steps, isComplete: false) else {
                return
            }

            recipe.steps = partial.steps
            recipe.extras = partial.extras
            recipe.tips = partial.tips
            onPartialResponse?(recipe)
        }

        guard let instructionsRecipe = RecipeResponseParser.recipe(from: instructionsResponse, expecting: .steps),
              instructionsRecipe.hasMinimumInstructionsContent else {
            throw MLXClientError.invalidRecipePayload
        }

        recipe.steps = instructionsRecipe.steps
        recipe.extras = instructionsRecipe.extras
        recipe.tips = instructionsRecipe.tips
        onPartialResponse?(recipe)

        if includeMacros {
            if let calculated = RecipeMacroCalculator.calculate(for: recipe, servings: servings) {
                recipe.macros = calculated
                onPartialResponse?(recipe)
            } else if let macrosResponse = try? await streamChatResponse(
                container: container,
                instructions: macrosSystemPrompt(for: framework),
                userMessage: macrosUserPrompt(
                    framework: framework,
                    selections: selections,
                    ingredients: recipe.ingredients,
                    servings: servings,
                    title: recipe.title,
                    summary: recipe.summary
                ),
                maxTokens: 140
            ) { partialText in
                guard let partial = RecipeResponseParser.recipe(from: partialText, expecting: .nutrition, isComplete: false),
                      let partialMacros = partial.macros else {
                    return
                }

                var merged = recipe.macros ?? RecipeMacros()
                merged.merge(partialMacros)
                recipe.macros = merged
                onPartialResponse?(recipe)
            },
               let macrosRecipe = RecipeResponseParser.recipe(from: macrosResponse, expecting: .nutrition),
               let macros = macrosRecipe.macros,
               macros.hasNutrition {
                recipe.macros = RecipeMacroCalculator.resolvedMacros(for: recipe, servings: servings ?? macros.servings) ?? macros
            }
        }
        recipe.macros = RecipeMacroCalculator.finalMacros(
            for: recipe, includeMacros: includeMacros, servings: recipe.macros?.servings ?? servings
        )

        try Task.checkCancellation()
        guard recipe.hasMinimumRecipeContent else {
            throw MLXClientError.invalidRecipePayload
        }

        onPartialResponse?(recipe)
        return recipe
    }

    func editRecipe(
        _ recipe: GeneratedRecipe,
        framework: RecipeFramework,
        editPrompt: String
    ) async throws -> RecipeEditPatchResult {
        await InferenceActivityTracker.shared.begin()
        defer {
            Task { await InferenceActivityTracker.shared.end() }
        }

        guard let modelName = await resolvedGenerationModel() else {
            throw MLXClientError.modelNotFound(activeModel)
        }

        let container = try await modelCache.container(
            modelName: modelName,
            configuration: configuration
        )
        #if os(iOS)
        //! nothing of an edit shows before it is done, so one the phone stopped is written again from its start
        while true {
            if let patch = try await MLXPause.shared.whileOpen({
                try await writeEdit(of: recipe, framework: framework, editPrompt: editPrompt, container: container)
            }) { return patch }
        }
        #else
        return try await writeEdit(of: recipe, framework: framework, editPrompt: editPrompt, container: container)
        #endif
    }

    private func writeEdit(
        of recipe: GeneratedRecipe,
        framework: RecipeFramework,
        editPrompt: String,
        container: ModelContainer
    ) async throws -> RecipeEditPatchResult {
        let language = RecipeGenerationLanguagePreferenceStore.language(forEditing: recipe, request: editPrompt)
        let shownRecipe = sanitizePromptText(RecipeEditReply.labelled(recipe))
        let toolCallFormat = await modelCache.toolCallFormat
        await container.update { $0.configuration.toolCallFormat = toolCallFormat }
        let session = ChatSession(
            container,
            instructions: recipeEditSystemPrompt(language: language),
            generateParameters: GenerateParameters(
                //* a call writes its line in full, so an edit of every line needs about a token for each character of the recipe
                maxTokens: max(700, shownRecipe.utf8.count),
                temperature: 0.1,
                topP: 0.9,
                repetitionPenalty: 1.05
            ),
            additionalContext: ["enable_thinking": false],
            tools: recipeEditToolSchemas
        )

        let toolCalls = try await editCalls(
            from: session,
            to: recipeEditUserPrompt(shownRecipe: shownRecipe, framework: framework, editPrompt: editPrompt),
            editing: recipe
        )
        guard !toolCalls.isEmpty else {
            throw MLXClientError.invalidRecipeEditPayload
        }

        let asksForLanguage = language.requested(in: editPrompt) != nil
        let patch = RecipeEditToolCallApplier.apply(toolCalls, to: recipe, in: language, asksForLanguage: asksForLanguage)
        guard !patch.changes.isEmpty else { return patch }
        guard patch.recipe.hasMinimumRecipeContent else {
            throw MLXClientError.invalidRecipeEditPayload
        }

        // a translation renames every food, so none of them is left over
        guard !asksForLanguage, let leftovers = RecipeEditLeftovers(before: recipe, after: patch.recipe) else {
            return patch
        }
        do {
            let request = sanitizePromptText(leftovers.request(asking: RecipeEditLeftovers.toolReply))
            return patch.fixing(leftovers, with: try await editCalls(from: session, to: request, editing: patch.recipe), in: language)
        } catch {
            try Task.checkCancellation()
            return patch
        }
    }

    private func editCalls(from session: ChatSession, to prompt: String, editing recipe: GeneratedRecipe) async throws -> [RecipeEditToolCall] {
        var response = ""
        var toolCalls: [RecipeEditToolCall] = []
        for try await generation in session.streamDetails(to: prompt, images: [], videos: []) {
            switch generation {
            case .chunk(let text):
                if response.isEmpty, !text.isEmpty { ModelTextSignal.onFirstText?() }
                response += text
            case .toolCall(let toolCall):
                if response.isEmpty, toolCalls.isEmpty { ModelTextSignal.onFirstText?() }
                if let editToolCall = recipeEditToolCall(from: toolCall) {
                    toolCalls.append(editToolCall)
                }
            case .info:
                break
            }
        }
        try Task.checkCancellation()

        return toolCalls.isEmpty ? RecipeResponseParser.edits(from: response, to: recipe) : toolCalls
    }

    func writeIdleText(
        _ request: IdleModelRequest,
        onPartialText: (@Sendable (String) -> Void)?
    ) async throws -> String {
        guard let modelName = await resolvedGenerationModel() else {
            throw MLXClientError.modelNotFound(activeModel)
        }

        let container = try await modelCache.container(
            modelName: modelName,
            configuration: configuration
        )

        return try await streamChatResponse(
            container: container,
            instructions: request.systemPrompt,
            userMessage: sanitizePromptText(request.userPrompt),
            maxTokens: request.maxCompletionTokens,
            onPartialText: onPartialText
        )
    }

    func summarizeRecipePreferenceCache(_ cacheText: String) async throws -> String {
        guard let modelName = await resolvedGenerationModel() else {
            throw MLXClientError.modelNotFound(activeModel)
        }

        let container = try await modelCache.container(
            modelName: modelName,
            configuration: configuration
        )

        let response = try await streamChatResponse(
            container: container,
            instructions: recipePreferenceCacheSummarySystemPrompt,
            userMessage: recipePreferenceCacheSummaryUserPrompt(cacheText),
            maxTokens: 180
        )

        let trimmed = response.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "- No stable preferences inferred yet." : trimmed
    }

    private func streamChatResponse(
        container: ModelContainer,
        instructions: String,
        userMessage: String,
        maxTokens: Int,
        isWorthShowing: @Sendable (String) -> Bool = { _ in true },
        onPartialText: (@Sendable (String) -> Void)? = nil
    ) async throws -> String {
        while true {
            #if os(iOS)
            try await MLXPause.shared.waitUntilOpen()
            #endif
            if let response = try await completeResponse(
                container: container,
                instructions: instructions,
                userMessage: userMessage,
                maxTokens: maxTokens,
                isWorthShowing: isWorthShowing,
                onPartialText: onPartialText
            ) {
                return response
            }
        }
    }

    //* nil when the phone app left the screen partway, so this part has to be written again
    //! runs away from the main thread, which only gets the few updates the page shows
    @concurrent
    private nonisolated func completeResponse(
        container: ModelContainer,
        instructions: String,
        userMessage: String,
        maxTokens: Int,
        isWorthShowing: @MainActor @Sendable (String) -> Bool,
        onPartialText: (@MainActor @Sendable (String) -> Void)?
    ) async throws -> String? {
        //! with Llama's format MLX holds back text that starts with a brace, and drops it when the last brace is missing
        await container.update { $0.configuration.toolCallFormat = .json }
        let session = ChatSession(
            container,
            instructions: instructions,
            generateParameters: GenerateParameters(
                maxTokens: maxTokens,
                temperature: 0.1,
                topP: 0.9,
                repetitionPenalty: 1.05
            ),
            additionalContext: ["enable_thinking": false]
        )

        var response = ""
        var lastPartialInstant: ContinuousClock.Instant?
        for try await chunk in session.streamResponse(to: userMessage) {
            #if os(iOS)
            if MLXPause.shared.isClosed { return nil }
            #endif
            if response.isEmpty, !chunk.isEmpty { ModelTextSignal.onFirstText?() }
            response += chunk
            if let onPartialText {
                let now = ContinuousClock.now
                // the wait between updates starts with the first text the page can show
                if let lastPartialInstant, now - lastPartialInstant < .milliseconds(120) { continue }
                let isFirst = lastPartialInstant == nil
                let isShown = await MainActor.run { [response] in
                    StreamPace.measure {
                        guard !isFirst || isWorthShowing(response) else { return false }
                        onPartialText(response)
                        return true
                    }
                }
                if isShown { lastPartialInstant = .now }
            }
        }
        //! a cancelled stream ends without throwing, so its text may be cut short
        try Task.checkCancellation()

        return response
    }

    private func resolvedGenerationModel() async -> String? {
        await isModelAvailable(activeModel) ? activeModel : nil
    }

    private func isModelAvailable(_ modelName: String) async -> Bool {
        guard !TurboFieldfareModelStore.isTurboFieldfareModel(modelName) else {
            return false
        }

        return await modelCache.isModelDownloaded(
            modelName: modelName,
            configuration: configuration
        )
    }

    private func sanitizePromptText(_ text: String) -> String {
        text
            .replacingOccurrences(of: "<", with: "(")
            .replacingOccurrences(of: ">", with: ")")
    }

    private var preferredMeasurementSystem: CookingMeasurementSystem? {
        CookingMeasurementPreferenceStore.preferredSystem
    }

    private var measurementSystemPromptSuffix: String {
        guard let preferredMeasurementSystem else {
            return ""
        }

        return "\n\(preferredMeasurementSystem.systemPromptInstruction)"
    }

    private func ingredientTranslationSuffix(_ language: RecipeGenerationLanguage) -> String {
        language.ingredientTranslationNote.map { "\n\($0)" } ?? ""
    }

    private var ingredientQuantityExampleHint: String {
        preferredMeasurementSystem?.ingredientQuantityExampleHint
            ?? "e.g. \"2\", \"1 tbsp\", \"200 g\""
    }

    private func titleSummarySystemPrompt(for framework: RecipeFramework, language: RecipeGenerationLanguage) -> String {
        """
        \(language.promptOpening)
        You are a practical cooking assistant for home cooks.
        \(framework.mlxCategoryGuidance)
        Write a concise recipe title and one-sentence summary for a \(framework.title.lowercased()) dish (\(framework.dishExamples)) from the user's selections.
        The title should sound like a real dish in this category, not a generic list of ingredients.
        Use only the selected ingredients plus common pantry staples such as salt, pepper, oil, water, and vinegar ONLY if applicable.
        Do not invent unavailable specialty ingredients.\(measurementSystemPromptSuffix)
        Reply with a single JSON object only. No markdown, no code fences, no commentary, no thinking tags.
        \(language.jsonReminder)
        Required keys: title, summary.
        Example shape:
        {"title":"Garlic Herb Chicken","summary":"A quick skillet dinner with crisp skin and fresh herbs."}
        """
    }

    private func ingredientsSystemPrompt(for framework: RecipeFramework, language: RecipeGenerationLanguage) -> String {
        """
        \(language.promptOpening)
        You are a practical cooking assistant for home cooks.
        \(framework.mlxCategoryGuidance)
        Generate the ingredient list for a concise \(framework.title.lowercased()) dish (\(framework.dishExamples)) from the user's selections.
        List amounts appropriate to the dish style (e.g. enough broth for soup, enough bread for handhelds, enough starch for a bowl).
        Use only the selected ingredients plus common pantry staples such as salt, pepper, olive or vegetable oil, water, and vinegar ONLY if applicable.
        \(RecipeFramework.oilRule)
        Do not invent unavailable specialty ingredients.\(ingredientTranslationSuffix(language))\(measurementSystemPromptSuffix)
        Reply with a single JSON object only. No markdown, no code fences, no commentary, no thinking tags.
        \(language.jsonReminder)
        Required keys: servings, ingredients.
        servings is a whole number, the portions these amounts make. Prefer 2 to 4 unless the dish clearly serves more or less.
        ingredients must be a JSON array of objects. Each object requires "name" (ingredient only, no amount, no variant, e.g. "\(language.ingredientNameFieldExample)").
        Include "quantity" (\(ingredientQuantityExampleHint)) and ensure that measurements are included when applicable to the ingredient.
        Include "variant" only when a catalog ingredient has multiple types and you need to disambiguate which type you used (e.g. "\(language.ingredientVariantFieldExample)"); omit it otherwise.
        The app concatenates quantity, variant, and name for markdown in a natural order (e.g. quantity "2" + variant "\(language.ingredientVariantFieldExample)" + name "\(language.ingredientNameFieldExample)").
        Example shape:
        \(language.ingredientJSONExample(measurementSystem: preferredMeasurementSystem))
        """
    }

    private func macrosSystemPrompt(for framework: RecipeFramework) -> String {
        """
        You are a practical cooking assistant for home cooks.
        \(framework.mlxCategoryGuidance)
        Estimate nutrition for a \(framework.title.lowercased()) dish (\(framework.dishExamples)) from its title, summary, and ingredient list.
        Use realistic home-cook portion sizes. Prefer yields of 2–4 servings unless the dish clearly serves more or less.
        Return approximate per-serving values as whole numbers (round calories to the nearest 5 when helpful).
        Reply with a single JSON object only. No markdown, no code fences, no commentary, no thinking tags.
        Required keys: servings, calories, protein_g, carbs_g, fat_g.
        Example shape:
        {"servings":4,"calories":520,"protein_g":38,"carbs_g":42,"fat_g":22}
        """
    }

    private func instructionsSystemPrompt(for framework: RecipeFramework, language: RecipeGenerationLanguage) -> String {
        """
        \(language.promptOpening)
        You are a practical cooking assistant for home cooks.
        \(framework.mlxCategoryGuidance)
        Write clear, safe, realistic cooking instructions for a \(framework.title.lowercased()) dish (\(framework.dishExamples)).
        Steps must follow the techniques and sequencing best suited to this category (e.g. assembly order for handhelds, simmer stages for soups, high-heat workflow for sautés).
        Use the provided ingredient list exactly; do not add new ingredients beyond common pantry staples already listed.
        When mentioning amounts in steps, use the same measurement units as the ingredient list.\(measurementSystemPromptSuffix)
        Reply with a single JSON object only. No markdown, no code fences, no commentary, no thinking tags.
        \(language.jsonReminder)
        Include 3 to 6 steps. Group the actions that belong together into one step, as a short paragraph of 2 to 4 sentences. Omit tips when unnecessary. extras is an array of strings, one per line below.
        \(RecipeFigure.guidance(for: framework, example: language.sectionExample))
        steps and tips must be JSON arrays of strings.
        Example shape:
        {"steps":["Pat the chicken dry and season it on both sides. Heat the oil in a skillet until it shimmers.","Sear the chicken until golden on both sides. Move the skillet to the oven and roast until the chicken is cooked through.","Rest the chicken on a board. Slice it and spoon the pan juices over the top."],"tips":["Rest before slicing."],"extras":["\(language.sectionExample)"]}
        """
    }

    private func recipeEditSystemPrompt(language: RecipeGenerationLanguage) -> String {
        """
        \(language.promptOpening)
        You edit generated recipes by calling recipe patch tools.
        Use tool calls only. Do not reply with a full rewritten recipe, markdown, commentary, or thinking tags.

        Supported tool call names:
        set_title, set_summary,
        add_ingredient, replace_ingredient, remove_ingredient,
        add_step, replace_step, remove_step,
        add_tip, replace_tip, remove_tip,
        add_section, replace_section, remove_section,
        scale_servings, set_units.

        The recipe shows each line under a label: T is the title, S the summary, I an ingredient, P a step, K a tip, X an optional section and N the nutrition.
        The number in a label is the line's "index", so I2 is index 2 of the ingredients, counted as the recipe shows it before any of your edits. An add goes right after the line its index names.
        For additions and replacements, put the new text in "to", without its label. Write an ingredient as quantity | name | note, the way the recipe shows it, one ingredient for each call.
        Optional sections have no index. Name each one by its "heading" as the recipe shows it, even when you write the section in another language.
        When a food is swapped, call a replace tool for each line that names it, from the title to the tips, and write that line again naming the new food. Never remove a line for a swap.
        When a food is taken out, remove its ingredient line, and replace each other line that names it with the same text without that food.
        Leave every line the request does not touch as it is, and never remove a step, tip or section that does not name the food.
        For example, for "mushrooms instead of ham" in a recipe that names ham in T, S, I2 and P1, call set_title, set_summary, replace_ingredient with index 2 and replace_step with index 1, each naming mushrooms in place of ham.
        For "no peas" in a recipe that names peas in T, S, I3 and P3, call set_title, set_summary, remove_ingredient with index 3 and replace_step with index 3, each without peas.
        To change only the serving count or the unit system, call scale_servings or set_units alone. The app recalculates every amount, so never write the new amounts yourself.
        To write the recipe in another language, replace the title, the summary and every ingredient, step, tip and section.
        Answer a vague request with two or three small improvements.
        Return only the smallest set of tool calls needed to satisfy the user's edit request.\(ingredientTranslationSuffix(language))\(measurementSystemPromptSuffix)
        \(language.jsonReminder)
        """
    }

    private var recipeEditToolSchemas: [ToolSpec] {
        let indexProperty = [
            "type": "integer",
            "description": "The number in the line's label, such as 2 for I2 or P2."
        ] as [String: any Sendable]
        let toProperty = [
            "type": "string",
            "description": "The new text to add or replace with."
        ] as [String: any Sendable]
        let ingredientProperty = [
            "type": "string",
            "description": "One ingredient as quantity | name | note, such as 2 | carrots | diced."
        ] as [String: any Sendable]
        let headingProperty = [
            "type": "string",
            "description": "The section's heading as the recipe shows it now, such as Storage, even when the new text is in another language."
        ] as [String: any Sendable]
        let sectionTextProperty = [
            "type": "string",
            "description": "The section's text without its heading, as plain text on one line."
        ] as [String: any Sendable]

        return [
            recipeEditToolSchema(
                name: "set_title",
                description: "Replace the recipe title.",
                properties: ["to": toProperty],
                required: ["to"]
            ),
            recipeEditToolSchema(
                name: "set_summary",
                description: "Replace the recipe summary.",
                properties: ["to": toProperty],
                required: ["to"]
            ),
            recipeEditToolSchema(
                name: "add_ingredient",
                description: "Add an ingredient line after the ingredient at index.",
                properties: ["index": indexProperty, "to": ingredientProperty],
                required: ["to"]
            ),
            recipeEditToolSchema(
                name: "replace_ingredient",
                description: "Replace an existing ingredient line.",
                properties: ["index": indexProperty, "to": ingredientProperty],
                required: ["index", "to"]
            ),
            recipeEditToolSchema(
                name: "remove_ingredient",
                description: "Remove an ingredient line.",
                properties: ["index": indexProperty],
                required: ["index"]
            ),
            recipeEditToolSchema(
                name: "add_step",
                description: "Add a recipe step.",
                properties: ["index": indexProperty, "to": toProperty],
                required: ["to"]
            ),
            recipeEditToolSchema(
                name: "replace_step",
                description: "Replace an existing recipe step.",
                properties: ["index": indexProperty, "to": toProperty],
                required: ["index", "to"]
            ),
            recipeEditToolSchema(
                name: "remove_step",
                description: "Remove a recipe step.",
                properties: ["index": indexProperty],
                required: ["index"]
            ),
            recipeEditToolSchema(
                name: "add_tip",
                description: "Add a recipe tip.",
                properties: ["index": indexProperty, "to": toProperty],
                required: ["to"]
            ),
            recipeEditToolSchema(
                name: "replace_tip",
                description: "Replace an existing recipe tip.",
                properties: ["index": indexProperty, "to": toProperty],
                required: ["index", "to"]
            ),
            recipeEditToolSchema(
                name: "remove_tip",
                description: "Remove a recipe tip.",
                properties: ["index": indexProperty],
                required: ["index"]
            ),
            recipeEditToolSchema(
                name: "add_section",
                description: "Add an optional section, such as Storage or Equipment.",
                properties: ["heading": headingProperty, "to": sectionTextProperty],
                required: ["heading", "to"]
            ),
            recipeEditToolSchema(
                name: "replace_section",
                description: "Replace the text of an optional section, found by its heading.",
                properties: ["heading": headingProperty, "to": sectionTextProperty],
                required: ["heading", "to"]
            ),
            recipeEditToolSchema(
                name: "remove_section",
                description: "Remove an optional section.",
                properties: ["heading": headingProperty],
                required: ["heading"]
            ),
            recipeEditToolSchema(
                name: "scale_servings",
                description: "Scale the whole recipe to a new serving count.",
                properties: ["servings": ["type": "integer", "description": "The new number of servings."] as [String: any Sendable]],
                required: ["servings"]
            ),
            recipeEditToolSchema(
                name: "set_units",
                description: "Show the whole recipe in metric or US units.",
                properties: [
                    "system": ["type": "string", "enum": ["metric", "US"], "description": "The unit system to show."] as [String: any Sendable]
                ],
                required: ["system"]
            )
        ]
    }

    private func recipeEditToolSchema(
        name: String,
        description: String,
        properties: [String: any Sendable],
        required: [String]
    ) -> ToolSpec {
        [
            "type": "function",
            "function": [
                "name": name,
                "description": description,
                "parameters": [
                    "type": "object",
                    "properties": properties,
                    "required": required
                ] as [String: any Sendable]
            ] as [String: any Sendable]
        ] as ToolSpec
    }

    private func sharedPromptSections(
        framework: RecipeFramework,
        selections: RecipeSelections,
        includePreferences: Bool = true
    ) -> (sections: [String], ingredientLines: String, customPrompt: String) {
        let ingredientLines = selections.promptLines(for: framework.applicableCategories)
            .joined(separator: "\n")
        let customPrompt = sanitizePromptText(selections.normalizedCustomPrompt)

        var sections = ["Framework: \(sanitizePromptText(framework.title))"]

        if !customPrompt.isEmpty {
            sections.append("User request:\n\(customPrompt)")
        }

        if !ingredientLines.isEmpty {
            sections.append(sanitizePromptText(ingredientLines))
        }

        if includePreferences, let preferenceContext = RecipePreferenceCache.promptContext() {
            sections.append(
                """
                Soft user preferences:
                \(sanitizePromptText(preferenceContext))
                """
            )
        }

        return (sections, ingredientLines, customPrompt)
    }

    private func titleSummaryUserPrompt(framework: RecipeFramework, selections: RecipeSelections) -> String {
        let context = sharedPromptSections(framework: framework, selections: selections)

        let ingredientInstruction = context.ingredientLines.isEmpty
            ? ""
            : "\nBase the title and summary on the selected ingredients, plus common pantry staples only when needed."

        let customInstruction = context.customPrompt.isEmpty
            ? ""
            : "\nHonor the user's request while keeping the recipe practical for home cooks."

        return sanitizePromptText(
            """
            \(context.sections.joined(separator: "\n\n"))

            Generate the recipe title and summary.\(ingredientInstruction)\(customInstruction)
            Return one JSON object with keys title and summary only.
            Start with { and end with }. Do not wrap the JSON in markdown.
            """
        )
    }

    private func ingredientsUserPrompt(
        framework: RecipeFramework,
        selections: RecipeSelections,
        language: RecipeGenerationLanguage,
        title: String,
        summary: String
    ) -> String {
        let context = sharedPromptSections(framework: framework, selections: selections)

        let ingredientInstruction = context.ingredientLines.isEmpty
            ? ""
            : "\nUse only the selected ingredients, plus common pantry staples such as salt, pepper, olive or vegetable oil, water, and vinegar ONLY when applicable."

        let variantInstruction = variantSelectionPromptLines(
            for: selections,
            categories: framework.applicableCategories,
            language: language
        )

        let customInstruction = context.customPrompt.isEmpty
            ? ""
            : "\nHonor the user's request while keeping the recipe practical for home cooks."

        return sanitizePromptText(
            """
            \(context.sections.joined(separator: "\n\n"))

            Recipe title: \(sanitizePromptText(title))
            Summary: \(sanitizePromptText(summary))

            Generate the ingredient list for this recipe.\(ingredientInstruction)\(variantInstruction)\(ingredientTranslationSuffix(language))\(customInstruction)
            Return one JSON object with keys servings and ingredients only.
            Each ingredient is an object with "name" (no amount), optional "quantity", and optional "variant" (only for typed catalog items).
            Start with { and end with }. Do not wrap the JSON in markdown.
            """
        )
    }

    private func variantSelectionPromptLines(
        for selections: RecipeSelections,
        categories: [IngredientCategory],
        language: RecipeGenerationLanguage
    ) -> String {
        let lines = categories.flatMap { category -> [String] in
            selections.selectedOptions[category, default: []].compactMap { selection -> String? in
                guard let variant = IngredientSelectionLabel.variantLabel(from: selection) else {
                    return nil
                }

                let base = IngredientSelectionLabel.baseOption(from: selection)
                return "- \(sanitizePromptText(base)): user chose variant \"\(sanitizePromptText(variant))\""
            }
        }

        guard !lines.isEmpty else {
            return ""
        }

        let variantLanguageClause = language == .english
            ? "set \"variant\" on that ingredient object to match the user's chosen type:"
            : "set \"variant\" on that ingredient object to the \(language.promptLanguageName) equivalent of the user's chosen type (translate from the English labels below):"

        return """

        When an ingredient below has a chosen variant, \(variantLanguageClause)
        \(lines.joined(separator: "\n"))
        """
    }

    private func macrosUserPrompt(
        framework: RecipeFramework,
        selections: RecipeSelections,
        ingredients: [String],
        servings: Int?,
        title: String,
        summary: String
    ) -> String {
        let context = sharedPromptSections(
            framework: framework,
            selections: selections,
            includePreferences: false
        )
        let ingredientList = ingredients
            .map { "- \(sanitizePromptText($0))" }
            .joined(separator: "\n")

        return """
        \(context.sections.joined(separator: "\n\n"))

        Recipe title: \(sanitizePromptText(title))
        Summary: \(sanitizePromptText(summary))

        Ingredients:
        \(ingredientList)\(servings.map { "\n\nThis recipe makes \($0) servings." } ?? "")

        Estimate per-serving nutrition for this recipe.
        Return one JSON object with keys servings, calories, protein_g, carbs_g, and fat_g only.
        Start with { and end with }. Do not wrap the JSON in markdown.
        """
    }

    private func instructionsUserPrompt(
        framework: RecipeFramework,
        selections: RecipeSelections,
        ingredients: [String],
        title: String,
        summary: String
    ) -> String {
        let context = sharedPromptSections(framework: framework, selections: selections)
        let ingredientList = ingredients
            .map { "- \(sanitizePromptText($0))" }
            .joined(separator: "\n")

        let customInstruction = context.customPrompt.isEmpty
            ? ""
            : "\nHonor the user's request while keeping the steps practical for home cooks."

        return sanitizePromptText(
            """
            \(context.sections.joined(separator: "\n\n"))

            Recipe title: \(sanitizePromptText(title))
            Summary: \(sanitizePromptText(summary))

            Ingredients:
            \(ingredientList)

            Write 3 to 6 paragraph steps and any tips for this recipe.\(customInstruction)
            Return one JSON object with steps and optional tips and extras.
            Start with { and end with }. Do not wrap the JSON in markdown.
            """
        )
    }

    //* each line under its label, so the model has nothing to count, and no list of the lines that name each food, which a small model reads as lines to remove
    private func recipeEditUserPrompt(
        shownRecipe: String,
        framework: RecipeFramework,
        editPrompt: String
    ) -> String {
        """
        Framework: \(sanitizePromptText(framework.title))

        \(RecipeEditPrompt.request(sanitizePromptText(editPrompt), recipe: shownRecipe))

        Call the smallest set of recipe edit tools needed to satisfy the request. Do not include unchanged content.
        """
    }

    private var recipePreferenceCacheSummarySystemPrompt: String {
        """
        Summarize a private recipe edit cache into at most 4 short markdown bullets of durable cooking preferences.
        Capture substitutions, preferred or avoided ingredients, and style tendencies only when evidence is clear.
        Return markdown bullets starting with "- " under 450 characters total. If evidence is weak, return: - No stable preferences inferred yet.
        """
    }

    private func recipePreferenceCacheSummaryUserPrompt(_ cacheText: String) -> String {
        sanitizePromptText(
            """
            Summarize this recipe preference cache into at most 4 concise preferences:

            \(cacheText)
            """
        )
    }

    private func recipeEditToolCall(from toolCall: ToolCall) -> RecipeEditToolCall? {
        guard let name = RecipeEditToolCall.canonicalName(toolCall.function.name) else {
            return nil
        }
        let arguments = ModelValue.object(toolCall.function.arguments.map { ModelValue.Member(key: $0.key, value: modelValue($0.value)) })
        return RecipeEditToolCall(name: name, arguments: RecipeEditToolArguments(reading: arguments, for: name))
    }

    private func modelValue(_ value: JSONValue) -> ModelValue {
        switch value {
        case .string(let string): .string(string)
        case .int(let int): .number(String(int))
        case .double(let double): .number(String(double))
        case .bool(let bool): .bool(bool)
        case .array(let items): .array(items.map(modelValue))
        case .object(let members): .object(members.map { ModelValue.Member(key: $0.key, value: modelValue($0.value)) })
        default: .null
        }
    }
}

enum MLXAvailability: Sendable, Equatable {
    case ready
    case modelNotDownloaded(missingModel: String)
}

enum MLXClientError: LocalizedError {
    case invalidModelIdentifier(String)
    case modelNotFound(String)
    case invalidRecipePayload
    case invalidRecipeEditPayload
    case invalidCategoryPayload

    var errorDescription: String? {
        switch self {
        case .invalidModelIdentifier(let model):
            "MLX model identifier is invalid: \(model)"
        case .modelNotFound(let model):
            "\(model) is not downloaded yet. Open Settings > Models to download it."
        case .invalidRecipePayload:
            "The recipe JSON from MLX could not be decoded. Try generating again."
        case .invalidRecipeEditPayload:
            "The recipe edit from MLX could not be applied. Try a more specific edit request."
        case .invalidCategoryPayload:
            "MLX could not classify one or more ingredients. Try again after the model finishes loading."
        }
    }
}
