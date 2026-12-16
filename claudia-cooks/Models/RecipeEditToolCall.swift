//
//  RecipeEditToolCall.swift
//  claudia-cooks
//

import Foundation

struct RecipeEditPatchResult: Equatable, Sendable {
    var recipe: GeneratedRecipe
    var changes: [RecipeEditAppliedChange]
}

struct RecipeEditAppliedChange: Equatable, Sendable {
    var section: RecipeEditSection
    var index: Int?
    var before: String?
    var after: String?
    var ingredientEntry: GeneratedIngredient?
    var macros: RecipeMacros?
}

enum RecipeEditSection: String, Sendable {
    case title
    case summary
    case layers
    case ingredients
    case steps
    case tips
    case macros
}

struct RecipeEditToolCall: Equatable, Sendable {
    var name: String
    var arguments: RecipeEditToolArguments

    init(name: String, arguments: RecipeEditToolArguments) {
        self.name = name
        self.arguments = arguments
    }

    //* every call in the reply, whether it came as one object, a list, an envelope or one object per line
    static func decodeAssistantResponse(_ text: String) -> [RecipeEditToolCall]? {
        let calls = ModelValue.values(in: ModelText.cleaned(text)).flatMap { calls(in: $0, depth: 0) }
        return calls.isEmpty ? nil : calls
    }

    private static let argumentKeys = ["arguments", "args", "parameters", "params", "input"]

    private static func calls(in value: ModelValue, depth: Int) -> [RecipeEditToolCall] {
        guard depth < 6 else { return [] }
        if let items = value.items { return items.flatMap { calls(in: $0, depth: depth + 1) } }
        guard let members = value.members else { return [] }

        let holder = value["function"]?.members == nil ? value : value["function"] ?? value
        let verb = holder["name", "tool", "toolname", "function", "action", "operation", "op", "type", "command"]?.text
        let target = holder["target", "section", "field", "list", "kind"]?.text
        if let name = canonicalName([verb, target].compactMap { $0 }.joined(separator: " ")) {
            let held = holder[argumentKeys] ?? value[argumentKeys]
            // arguments sometimes come as JSON inside a string
            let arguments = held?.text.flatMap { ModelValue.values(in: $0).first } ?? held ?? holder
            return [RecipeEditToolCall(name: name, arguments: RecipeEditToolArguments(reading: arguments, for: name))]
        }

        let nested = members.flatMap { member -> [RecipeEditToolCall] in
            // a call keyed by its own name, as in {"set_title": {"to": "Bowl"}}
            if member.value.members != nil, let name = canonicalName(member.key) {
                return [RecipeEditToolCall(name: name, arguments: RecipeEditToolArguments(reading: member.value, for: name))]
            }
            return calls(in: member.value, depth: depth + 1)
        }
        guard nested.isEmpty else { return nested }
        return members.compactMap { member in
            guard let text = member.value.text, let field = RecipeFieldLabel.field(named: member.key), field == .title || field == .summary else {
                return nil
            }
            return RecipeEditToolCall(name: field == .title ? "set_title" : "set_summary", arguments: RecipeEditToolArguments(to: text))
        }
    }

    //* one name for each edit, so "editStep", "update_step" and "set instruction" are all replace_step
    static func canonicalName(_ name: String) -> String? {
        var words: [String] = []
        for character in name.split(separator: ".").last ?? "" {
            if character.isUppercase, words.last?.last?.isLowercase == true || words.isEmpty { words.append("") }
            if character.isLetter {
                if words.isEmpty { words.append("") }
                words[words.count - 1].append(character)
            } else if words.last?.isEmpty == false {
                words.append("")
            }
        }
        words = words.filter { !$0.isEmpty }
        guard words.count <= 5, let verb = words.lazy.compactMap(RecipeEditLineReader.Verb.init(word:)).first else { return nil }
        let targets = words.filter { RecipeEditLineReader.Verb(word: $0) == nil }.compactMap(RecipeEditLineReader.Target.init(word:))
        guard let target = targets.first else { return nil }
        if target.isList { return "\(verb.rawValue)_\(target.rawValue)" }
        return verb == .remove ? nil : "set_\(target.rawValue)"
    }
}

struct RecipeEditToolArguments: Equatable, Sendable {
    var index: Int?
    var from: String?
    var to: String?
    var text: String?
    var value: String?
    var title: String?
    var summary: String?
    var ingredientEntry: GeneratedIngredient?
    var macros: RecipeMacros?

    init(
        index: Int? = nil,
        from: String? = nil,
        to: String? = nil,
        text: String? = nil,
        value: String? = nil,
        title: String? = nil,
        summary: String? = nil,
        ingredientEntry: GeneratedIngredient? = nil,
        macros: RecipeMacros? = nil
    ) {
        self.index = index
        self.from = from
        self.to = to
        self.text = text
        self.value = value
        self.title = title
        self.summary = summary
        self.ingredientEntry = ingredientEntry
        self.macros = macros
    }

    private static let indexKeys = [
        "index", "position", "line", "linenumber", "number", "stepnumber", "stepindex", "ingredientindex", "ingredientnumber",
        "tipindex", "tipnumber", "step", "ingredient", "tip", "at", "after", "id", "i", "n"
    ]
    private static let newKeys = [
        "to", "newtext", "newvalue", "new", "after", "replacement", "updated", "with", "content", "instruction", "step", "tip", "note",
        "ingredient", "item", "entry", "description"
    ]
    private static let indexText = ModelPattern(#"^\s*(?:[ipk]|step|ingredient|tip|line)?\s*#?(\d{1,3})\s*$"#)

    init(reading value: ModelValue, for name: String) {
        func wholeNumber(_ value: ModelValue?) -> Int? {
            value?.text.flatMap { Int($0) ?? Self.indexText.groups(in: $0)?[1].flatMap { Int($0) } }
        }
        func words(_ keys: [String]) -> String? {
            keys.lazy.compactMap { key in value[key].flatMap { wholeNumber($0) == nil ? $0.text : nil } }.first
        }

        index = Self.indexKeys.lazy.compactMap { wholeNumber(value[$0]) }.first
        from = words(["from", "oldtext", "oldvalue", "old", "before", "original", "previous", "current"])
        to = words(Self.newKeys)
        text = words(["text"])
        self.value = words(["value"])
        title = words(["title"])
        summary = words(["summary"])

        if name.hasSuffix("ingredient"), !name.hasPrefix("remove") {
            let nested = ["ingredient", "to", "new", "value", "item", "entry", "text"].lazy
                .compactMap { value[$0] }.first { $0.members != nil }
            ingredientEntry = GeneratedRecipe.ingredientEntry(from: nested ?? value)
                ?? (to ?? text ?? self.value).flatMap { $0.contains("|") ? RecipeLineFormatParser.parseIngredientColumns($0) : nil }
            if let ingredientEntry { to = ingredientEntry.displayLine }
        }
        if name == "set_macros" {
            macros = RecipeMacros.reading(value["macros", "nutrition", "to", "value"] ?? value) ?? RecipeMacros.reading(value)
        }
    }
}

enum RecipeEditToolCallApplier {
    private enum ListMutation {
        case replace(text: String, entry: GeneratedIngredient?)
        case remove
    }

    private struct PendingInsert {
        let anchorAfterOneBased: Int?
        let text: String
        let entry: GeneratedIngredient?
    }

    //* resolves all list ops against the pre-patch snapshot and builds each list in one pass
    static func apply(
        _ toolCalls: [RecipeEditToolCall],
        to recipe: GeneratedRecipe
    ) -> RecipeEditPatchResult {
        var editedRecipe = recipe
        if editedRecipe.ingredientEntries.isEmpty, !editedRecipe.ingredients.isEmpty {
            editedRecipe.syncEntriesFromIngredients()
        }

        var changes: [RecipeEditAppliedChange] = []
        var ingredientCalls: [RecipeEditToolCall] = []
        var stepCalls: [RecipeEditToolCall] = []
        var tipCalls: [RecipeEditToolCall] = []

        for call in toolCalls {
            let name = normalizedToolName(call.name)
            switch name {
            case "settitle", "updatetitle", "replacetitle":
                applyTextEdit(
                    section: .title,
                    currentValue: &editedRecipe.title,
                    arguments: call.arguments,
                    preferredValue: call.arguments.title,
                    changes: &changes
                )
            case "setsummary", "updatesummary", "replacesummary":
                applyTextEdit(
                    section: .summary,
                    currentValue: &editedRecipe.summary,
                    arguments: call.arguments,
                    preferredValue: call.arguments.summary,
                    changes: &changes
                )
            case "setlayers", "updatelayers", "replacelayers":
                var layers = editedRecipe.layersLine ?? ""
                let value = newText(from: call.arguments)
                applyTextEdit(
                    section: .layers,
                    currentValue: &layers,
                    arguments: call.arguments,
                    preferredValue: value.flatMap { RecipeLayers.body(of: $0) } ?? value,
                    changes: &changes
                )
                editedRecipe.layersLine = layers
            case "setmacros", "updatemacros", "replacemacros":
                applyMacrosEdit(
                    currentMacros: &editedRecipe.macros,
                    arguments: call.arguments,
                    changes: &changes
                )
            case "addingredient", "replaceingredient", "updateingredient", "removeingredient", "deleteingredient":
                ingredientCalls.append(call)
            case "addstep", "replacestep", "updatestep", "removestep", "deletestep":
                stepCalls.append(call)
            case "addtip", "replacetip", "updatetip", "removetip", "deletetip":
                tipCalls.append(call)
            default:
                continue
            }
        }

        if !ingredientCalls.isEmpty {
            applySnapshotIngredientEdits(
                ingredientCalls,
                to: &editedRecipe,
                changes: &changes
            )
        }

        if !stepCalls.isEmpty {
            applySnapshotListEdits(
                stepCalls,
                section: .steps,
                values: &editedRecipe.steps,
                changes: &changes
            )
        }

        if !tipCalls.isEmpty {
            applySnapshotListEdits(
                tipCalls,
                section: .tips,
                values: &editedRecipe.tips,
                changes: &changes
            )
        }

        return RecipeEditPatchResult(recipe: editedRecipe, changes: changes)
    }

    private static func applySnapshotIngredientEdits(
        _ calls: [RecipeEditToolCall],
        to recipe: inout GeneratedRecipe,
        changes: inout [RecipeEditAppliedChange]
    ) {
        let originalEntries = recipe.ingredientEntries
        let originalLines = originalEntries.map(\.displayLine)

        var mutations: [Int: ListMutation] = [:]
        var conflictedIndices = Set<Int>()
        var inserts: [PendingInsert] = []

        for call in calls {
            let name = normalizedToolName(call.name)
            if name == "addingredient" {
                guard let text = newText(from: call.arguments) else {
                    continue
                }
                let entry = call.arguments.ingredientEntry ?? GeneratedIngredient.fromIngredientLine(text)
                inserts.append(PendingInsert(anchorAfterOneBased: call.arguments.index, text: entry.displayLine, entry: entry))
            } else if name == "replaceingredient" || name == "updateingredient" {
                guard let text = newText(from: call.arguments),
                      let targetIndex = resolvedIndex(arguments: call.arguments, in: originalLines) else {
                    continue
                }
                if mutations[targetIndex] != nil {
                    conflictedIndices.insert(targetIndex)
                    continue
                }
                let entry = call.arguments.ingredientEntry ?? GeneratedIngredient.fromIngredientLine(text)
                if originalLines[targetIndex] != entry.displayLine || originalEntries[targetIndex] != entry {
                    mutations[targetIndex] = .replace(text: entry.displayLine, entry: entry)
                }
            } else if name == "removeingredient" || name == "deleteingredient" {
                guard let targetIndex = resolvedIndex(arguments: call.arguments, in: originalLines) else {
                    continue
                }
                if mutations[targetIndex] != nil {
                    conflictedIndices.insert(targetIndex)
                    continue
                }
                mutations[targetIndex] = .remove
            }
        }

        for index in conflictedIndices {
            mutations.removeValue(forKey: index)
        }

        var resultEntries: [GeneratedIngredient] = []

        for insert in inserts where insert.anchorAfterOneBased == 0 {
            let entry = insert.entry ?? GeneratedIngredient.fromIngredientLine(insert.text)
            resultEntries.append(entry)
            changes.append(
                RecipeEditAppliedChange(
                    section: .ingredients,
                    index: 0,
                    before: nil,
                    after: entry.displayLine,
                    ingredientEntry: entry
                )
            )
        }

        for (index, originalEntry) in originalEntries.enumerated() {
            let originalLine = originalEntry.displayLine
            switch mutations[index] {
            case .none:
                resultEntries.append(originalEntry)
            case .some(.replace(let text, let entry)):
                let nextEntry = entry ?? GeneratedIngredient.fromIngredientLine(text)
                resultEntries.append(nextEntry)
                changes.append(
                    RecipeEditAppliedChange(
                        section: .ingredients,
                        index: index,
                        before: originalLine,
                        after: nextEntry.displayLine,
                        ingredientEntry: nextEntry
                    )
                )
            case .some(.remove):
                changes.append(
                    RecipeEditAppliedChange(
                        section: .ingredients,
                        index: index,
                        before: originalLine,
                        after: nil
                    )
                )
            }

            let oneBased = index + 1
            for insert in inserts where insert.anchorAfterOneBased == oneBased {
                let entry = insert.entry ?? GeneratedIngredient.fromIngredientLine(insert.text)
                resultEntries.append(entry)
                changes.append(
                    RecipeEditAppliedChange(
                        section: .ingredients,
                        index: oneBased,
                        before: nil,
                        after: entry.displayLine,
                        ingredientEntry: entry
                    )
                )
            }
        }

        let maxAnchor = originalEntries.count
        for insert in inserts where insert.anchorAfterOneBased == nil || (insert.anchorAfterOneBased ?? 0) > maxAnchor {
            let entry = insert.entry ?? GeneratedIngredient.fromIngredientLine(insert.text)
            resultEntries.append(entry)
            changes.append(
                RecipeEditAppliedChange(
                    section: .ingredients,
                    index: maxAnchor,
                    before: nil,
                    after: entry.displayLine,
                    ingredientEntry: entry
                )
            )
        }

        recipe.applyStructuredIngredientEntries(resultEntries)
    }

    private static func applySnapshotListEdits(
        _ calls: [RecipeEditToolCall],
        section: RecipeEditSection,
        values: inout [String],
        changes: inout [RecipeEditAppliedChange]
    ) {
        let original = values
        var mutations: [Int: ListMutation] = [:]
        var conflictedIndices = Set<Int>()
        var inserts: [PendingInsert] = []

        for call in calls {
            let name = normalizedToolName(call.name)
            if name.hasPrefix("add") {
                guard let text = newText(from: call.arguments) else {
                    continue
                }
                inserts.append(PendingInsert(anchorAfterOneBased: call.arguments.index, text: text, entry: nil))
            } else if name.hasPrefix("replace") || name.hasPrefix("update") {
                guard let text = newText(from: call.arguments),
                      let targetIndex = resolvedIndex(arguments: call.arguments, in: original) else {
                    continue
                }
                if mutations[targetIndex] != nil {
                    conflictedIndices.insert(targetIndex)
                    continue
                }
                if original[targetIndex] != text {
                    mutations[targetIndex] = .replace(text: text, entry: nil)
                }
            } else if name.hasPrefix("remove") || name.hasPrefix("delete") {
                guard let targetIndex = resolvedIndex(arguments: call.arguments, in: original) else {
                    continue
                }
                if mutations[targetIndex] != nil {
                    conflictedIndices.insert(targetIndex)
                    continue
                }
                mutations[targetIndex] = .remove
            }
        }

        for index in conflictedIndices {
            mutations.removeValue(forKey: index)
        }

        var result: [String] = []

        for insert in inserts where insert.anchorAfterOneBased == 0 {
            result.append(insert.text)
            changes.append(
                RecipeEditAppliedChange(
                    section: section,
                    index: 0,
                    before: nil,
                    after: insert.text
                )
            )
        }

        for (index, originalLine) in original.enumerated() {
            switch mutations[index] {
            case .none:
                result.append(originalLine)
            case .some(.replace(let text, _)):
                result.append(text)
                changes.append(
                    RecipeEditAppliedChange(
                        section: section,
                        index: index,
                        before: originalLine,
                        after: text
                    )
                )
            case .some(.remove):
                changes.append(
                    RecipeEditAppliedChange(
                        section: section,
                        index: index,
                        before: originalLine,
                        after: nil
                    )
                )
            }

            let oneBased = index + 1
            for insert in inserts where insert.anchorAfterOneBased == oneBased {
                result.append(insert.text)
                changes.append(
                    RecipeEditAppliedChange(
                        section: section,
                        index: oneBased,
                        before: nil,
                        after: insert.text
                    )
                )
            }
        }

        let maxAnchor = original.count
        for insert in inserts where insert.anchorAfterOneBased == nil || (insert.anchorAfterOneBased ?? 0) > maxAnchor {
            result.append(insert.text)
            changes.append(
                RecipeEditAppliedChange(
                    section: section,
                    index: maxAnchor,
                    before: nil,
                    after: insert.text
                )
            )
        }

        values = result
    }

    private static func applyMacrosEdit(
        currentMacros: inout RecipeMacros?,
        arguments: RecipeEditToolArguments,
        changes: inout [RecipeEditAppliedChange]
    ) {
        guard let written = arguments.macros ?? newText(from: arguments).flatMap({ RecipeLineFormatParser.parseMacrosLine($0) }) else {
            return
        }
        // "set N: 480 kcal" leaves the other numbers as they are
        var nextMacros = currentMacros ?? RecipeMacros()
        nextMacros.merge(written)
        guard nextMacros.hasNutrition, nextMacros != currentMacros else {
            return
        }

        let beforeText = currentMacros.map { RecipeLineFormatParser.formatMacrosSummary($0) }
        let afterText = RecipeLineFormatParser.formatMacrosSummary(nextMacros)
        currentMacros = nextMacros
        changes.append(
            RecipeEditAppliedChange(
                section: .macros,
                index: nil,
                before: beforeText,
                after: afterText,
                macros: nextMacros
            )
        )
    }

    private static func applyTextEdit(
        section: RecipeEditSection,
        currentValue: inout String,
        arguments: RecipeEditToolArguments,
        preferredValue: String?,
        changes: inout [RecipeEditAppliedChange]
    ) {
        guard let newValue = preferredValue ?? newText(from: arguments),
              newValue != currentValue else {
            return
        }

        let oldValue = currentValue
        currentValue = newValue
        changes.append(
            RecipeEditAppliedChange(
                section: section,
                index: nil,
                before: oldValue,
                after: newValue
            )
        )
    }

    private static func resolvedIndex(
        arguments: RecipeEditToolArguments,
        in values: [String]
    ) -> Int? {
        resolvedIndex(index: arguments.index, matching: arguments.from, in: values)
    }

    private static func resolvedIndex(
        index: Int?,
        matching oldValue: String?,
        in values: [String]
    ) -> Int? {
        // two lines can read the same, so check the index first
        if let oldValue, let index, values.indices.contains(index - 1),
           normalizedRecipeText(values[index - 1]) == normalizedRecipeText(oldValue) {
            return index - 1
        }

        if let oldValue,
           let matchingIndex = values.firstIndex(where: { normalizedRecipeText($0) == normalizedRecipeText(oldValue) }) {
            return matchingIndex
        }

        if let index {
            let zeroBasedIndex = index > 0 ? index - 1 : index
            if values.indices.contains(zeroBasedIndex) {
                return zeroBasedIndex
            }
        }

        return nil
    }

    private static func newText(from arguments: RecipeEditToolArguments) -> String? {
        arguments.to ?? arguments.text ?? arguments.value
    }

    private static func normalizedToolName(_ name: String) -> String {
        ModelText.squashed(RecipeEditToolCall.canonicalName(name) ?? name)
    }

    private static func normalizedRecipeText(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .lowercased()
    }
}
