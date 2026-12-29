//
//  RecipeSelections.swift
//  claudia-cooks
//
//

import Foundation

enum DishFocusState: Equatable, Sendable {
    case comfortable
    case busy
    case atLimit

    var label: String {
        switch self {
        case .comfortable: "Dish focus: comfortable"
        case .busy: "Dish focus: busy"
        case .atLimit: "Dish focus: at limit"
        }
    }
}

struct ActiveIngredientItem: Identifiable, Hashable, Sendable {
    let category: IngredientCategory
    let label: String
    let rawValue: String
    let isCustom: Bool

    var id: String {
        "\(category.rawValue)|\(isCustom ? "custom" : "opt")|\(rawValue.lowercased())"
    }
}

struct RecipeSelections: Equatable {
    static let maxTotalIngredients = 14
    static let maxCustomItemsPerCategory = 2
    static let maxCustomItemLength = 36
    static let maxGenerationPromptLength = 220
    static let maxEditPromptLength = 180

    var selectedOptions: [IngredientCategory: Set<String>] = [:]
    var otherText: [IngredientCategory: String] = [:]
    var customPrompt: String = ""

    var normalizedCustomPrompt: String {
        customPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasGenerationInput: Bool {
        !ingredientMakeup.isEmpty || !normalizedCustomPrompt.isEmpty
    }

    var canGenerate: Bool {
        hasGenerationInput
    }

    var isEmpty: Bool {
        IngredientCategory.allCases.allSatisfy { category in
            selectedItems(for: category).isEmpty
        }
    }

    var totalSelectionCount: Int {
        IngredientCategory.allCases.reduce(0) { partial, category in
            partial + selectionCount(for: category)
        }
    }

    var isAtTotalCap: Bool {
        totalSelectionCount >= Self.maxTotalIngredients
    }

    var dishLoadFraction: Double {
        min(Double(totalSelectionCount) / Double(Self.maxTotalIngredients), 1.0)
    }

    var dishFocusState: DishFocusState {
        if totalSelectionCount >= Self.maxTotalIngredients {
            return .atLimit
        }
        if dishLoadFraction > 0.8 {
            return .busy
        }
        return .comfortable
    }

    func selectionCount(for category: IngredientCategory) -> Int {
        selectedItems(for: category).count
    }

    func isAtCategoryCap(_ category: IngredientCategory) -> Bool {
        selectionCount(for: category) >= category.maxSelectionCount
    }

    func canSelectMore(in category: IngredientCategory) -> Bool {
        !isAtTotalCap && !isAtCategoryCap(category)
    }

    //* a full category still lets a type go, or take the place of its plain ingredient
    func canToggle(base: String, variant: String, in category: IngredientCategory) -> Bool {
        let state = selectionState(for: base, in: category)
        return state.isVariantSelected(variant) || state.isBaseSelected || canSelectMore(in: category)
    }

    //* picked ingredients that are kept on this Mac don't use up a custom slot
    func canAddCustomItem(in category: IngredientCategory, keeping kept: [String] = []) -> Bool {
        canSelectMore(in: category)
            && unkeptCustomItems(for: category, keeping: kept).count < Self.maxCustomItemsPerCategory
    }

    func unkeptCustomItems(for category: IngredientCategory, keeping kept: [String]) -> [String] {
        let keptKeys = Set(kept.map(Self.customItemKey))
        return customItems(for: category).filter { !keptKeys.contains(Self.customItemKey($0)) }
    }

    func hasCustomItem(_ item: String, in category: IngredientCategory) -> Bool {
        let key = Self.customItemKey(item)
        return customItems(for: category).contains { Self.customItemKey($0) == key }
    }

    //* two names are the same ingredient when only case or spacing differs
    static func customItemKey(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }

    func customItems(for category: IngredientCategory) -> [String] {
        let raw = otherText[category, default: ""]
        var seen = Set<String>()
        var items: [String] = []

        for piece in raw.split(separator: ",") {
            let cleaned = String(piece)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else {
                continue
            }
            let capped = String(cleaned.prefix(Self.maxCustomItemLength))
            let key = capped.lowercased()
            if seen.insert(key).inserted {
                items.append(capped)
            }
        }

        return items
    }

    func selectedItems(for category: IngredientCategory) -> [String] {
        var items = Array(selectedOptions[category, default: []]).sorted()
        items.append(contentsOf: customItems(for: category))
        return items
    }

    func activeIngredients(for categories: [IngredientCategory]) -> [ActiveIngredientItem] {
        var result: [ActiveIngredientItem] = []

        for category in categories {
            let options = Array(selectedOptions[category, default: []]).sorted()
            for option in options {
                result.append(
                    ActiveIngredientItem(
                        category: category,
                        label: Self.displayLabel(forOption: option),
                        rawValue: option,
                        isCustom: false
                    )
                )
            }

            for custom in customItems(for: category) {
                result.append(
                    ActiveIngredientItem(
                        category: category,
                        label: custom,
                        rawValue: custom,
                        isCustom: true
                    )
                )
            }
        }

        return result
    }

    func promptLines(for categories: [IngredientCategory]) -> [String] {
        categories.compactMap { category in
            let items = selectedItems(for: category)

            guard !items.isEmpty else {
                return nil
            }

            return "\(category.promptLabel): \(items.joined(separator: ", "))"
        }
    }

    mutating func toggle(_ option: String, in category: IngredientCategory) {
        var options = selectedOptions[category, default: []]
        let hasBase = options.contains(option)
        let hasVariants = options.contains {
            IngredientSelectionLabel.baseOption(from: $0) == option
                && IngredientSelectionLabel.variantLabel(from: $0) != nil
        }

        if hasBase || hasVariants {
            options = options.filter { IngredientSelectionLabel.baseOption(from: $0) != option }
            storeOptions(options, for: category)
            return
        }

        guard canSelectMore(in: category) else {
            return
        }

        options.insert(option)
        storeOptions(options, for: category)
    }

    mutating func toggle(base: String, variant: String, in category: IngredientCategory) {
        let key = IngredientSelectionLabel.disambiguated(base: base, variant: variant)
        var options = selectedOptions[category, default: []]

        if options.contains(key) {
            options.remove(key)
            storeOptions(options, for: category)
            return
        }

        guard canToggle(base: base, variant: variant, in: category) else {
            return
        }

        options.remove(base)
        options.insert(key)
        storeOptions(options, for: category)
    }

    //* a typed name as its chip stores it, without commas and cut to length
    static func customItemName(_ raw: String) -> String {
        String(raw.replacingOccurrences(of: ",", with: " ").trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxCustomItemLength))
    }

    @discardableResult
    mutating func addCustomItem(_ raw: String, in category: IngredientCategory, keeping kept: [String] = []) -> Bool {
        let capped = Self.customItemName(raw)
        guard !capped.isEmpty else {
            return false
        }

        guard !hasCustomItem(capped, in: category) else {
            return false
        }
        let keptName = kept.first { Self.customItemKey($0) == Self.customItemKey(capped) }
        guard keptName == nil ? canAddCustomItem(in: category, keeping: kept) : canSelectMore(in: category) else {
            return false
        }

        storeCustomItems(customItems(for: category) + [keptName ?? capped], for: category)
        return true
    }

    //* picks or unpicks a kept ingredient, and returns to the generated recipe's own wording once the picks match it again
    mutating func toggleKeptItem(_ item: String, in category: IngredientCategory, generated: RecipeSelections? = nil) {
        if hasCustomItem(item, in: category) {
            removeCustomItem(item, in: category)
        } else if canSelectMore(in: category) {
            storeCustomItems(customItems(for: category) + [item], for: category)
        } else {
            return
        }

        let picked = Set(customItems(for: category).map(Self.customItemKey))
        if let generated, picked == Set(generated.customItems(for: category).map(Self.customItemKey)) {
            otherText[category] = generated.otherText[category]
        }
    }

    mutating func removeCustomItem(_ item: String, in category: IngredientCategory) {
        let key = Self.customItemKey(item)
        let remaining = customItems(for: category).filter { Self.customItemKey($0) != key }
        storeCustomItems(remaining, for: category)
    }

    mutating func removeActiveIngredient(_ item: ActiveIngredientItem) {
        if item.isCustom {
            removeCustomItem(item.rawValue, in: item.category)
        } else {
            var options = selectedOptions[item.category, default: []]
            options.remove(item.rawValue)
            storeOptions(options, for: item.category)
        }
    }

    mutating func clearAllIngredients() {
        selectedOptions = [:]
        otherText = [:]
    }

    func selectionState(for base: String, in category: IngredientCategory) -> IngredientOptionSelectionState {
        let options = selectedOptions[category, default: []]
        let variants = options.compactMap { selection -> String? in
            guard IngredientSelectionLabel.baseOption(from: selection) == base else {
                return nil
            }
            return IngredientSelectionLabel.variantLabel(from: selection)
        }
        .sorted()

        return IngredientOptionSelectionState(
            isBaseSelected: options.contains(base),
            variants: variants
        )
    }

    func isOptionActive(_ base: String, in category: IngredientCategory) -> Bool {
        let state = selectionState(for: base, in: category)
        return state.isBaseSelected || !state.variants.isEmpty
    }

    mutating func setOtherText(_ text: String, for category: IngredientCategory) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            otherText.removeValue(forKey: category)
        } else {
            otherText[category] = text
        }
    }

    //* makes picks the catalogue doesn't list custom chips, and typed items it does list picks, so each has one chip
    mutating func matchCatalogue() {
        for category in IngredientCategory.allCases {
            let listed = IngredientCatalog.defaultOptionGroups(for: category).flatMap(\.options)
            let listedKeys = Set(listed.map(Self.customItemKey))
            let options = selectedOptions[category, default: []]
            let unlisted = options.filter { !listedKeys.contains(Self.customItemKey(IngredientSelectionLabel.baseOption(from: $0))) }
            let typed = customItems(for: category)
            let typedOptions = listed.filter { option in typed.contains { Self.customItemKey($0) == Self.customItemKey(option) } }
            guard !unlisted.isEmpty || !typedOptions.isEmpty else { continue }

            let bases = Set(options.map { Self.customItemKey(IngredientSelectionLabel.baseOption(from: $0)) })
            storeOptions(options.subtracting(unlisted).union(typedOptions.filter { !bases.contains(Self.customItemKey($0)) }), for: category)
            let typedKeys = Set(typedOptions.map(Self.customItemKey))
            let names = unlisted.sorted().map {
                Self.customItemName($0.replacingOccurrences(of: IngredientSelectionLabel.variantSeparator, with: " "))
            }
            storeCustomItems(typed.filter { !typedKeys.contains(Self.customItemKey($0)) } + names, for: category)
        }
    }

    private mutating func storeCustomItems(_ items: [String], for category: IngredientCategory) {
        if items.isEmpty {
            otherText.removeValue(forKey: category)
        } else {
            otherText[category] = items.joined(separator: ", ")
        }
    }

    private mutating func storeOptions(_ options: Set<String>, for category: IngredientCategory) {
        if options.isEmpty {
            selectedOptions.removeValue(forKey: category)
        } else {
            selectedOptions[category] = options
        }
    }

    private static func displayLabel(forOption option: String) -> String {
        if let variant = IngredientSelectionLabel.variantLabel(from: option) {
            return "\(IngredientSelectionLabel.baseOption(from: option)) (\(variant))"
        }
        return option
    }
}

struct IngredientOptionSelectionState: Equatable {
    var isBaseSelected: Bool
    var variants: [String]

    func isVariantSelected(_ variant: String) -> Bool {
        variants.contains(variant)
    }
}
