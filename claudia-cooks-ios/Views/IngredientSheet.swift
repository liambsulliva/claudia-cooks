//
//  IngredientSheet.swift
//  claudia-cooks-ios
//

import SwiftUI

struct IngredientSheet: View {
    let viewModel: RecipeBuilderViewModel
    let isModelInUse: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        IngredientPicker(viewModel: viewModel)
            .contentMargins(.horizontal, 14, for: .scrollContent)
            .safeAreaInset(edge: .top, spacing: 0) {
                SheetTitle(title: "Ingredients", onDone: { dismiss() })
                    .background(Color.appBackground)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                PromptBar(viewModel: viewModel, isModelInUse: isModelInUse, showsMessage: false, tagRows: 1)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.appBackground)
            }
            .foregroundStyle(Color.appText)
            .tint(.appText)
            .presentationDetents(textSize.isAccessibilitySize ? [.large] : [.fraction(0.76), .large])
            .presentationDragIndicator(.visible)
            .presentationBackground(Color.appBackground)
    }
}

//* a card of chips for each category the framework uses
struct IngredientPicker: View {
    let viewModel: RecipeBuilderViewModel

    @Environment(RecipeLibraryStore.self) private var libraryStore
    @Environment(IngredientCatalogStore.self) private var ingredientCatalog
    @State private var libraryPairings = IngredientPairings()
    @State private var hasPairings = false
    //* false for the first frame, which only has room for one card on a phone
    @State private var showsEveryCard = false
    @AppStorage(ChipTip.seenKey) private var knowsMenus = false

    var body: some View {
        let suggestions = hasPairings ? suggestions : [:]

        ScrollView {
            // every card at once takes longer to build than the sheet takes to open
            LazyVStack(spacing: 10) {
                if !knowsMenus {
                    ChipTip { knowsMenus = true }
                        .transition(.opacity)
                }
                ForEach(viewModel.framework.applicableCategories.prefix(showsEveryCard ? .max : 1)) { category in
                    IngredientCard(category: category, viewModel: viewModel, suggestions: suggestions[category, default: []])
                }
            }
            .motion(value: knowsMenus)
            .padding(.bottom, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .task {
            await Task.yield()
            showsEveryCard = true
        }
        .task(id: pairingSource) {
            guard (try? await Task.sleep(for: .milliseconds(hasPairings ? 250 : 20))) != nil else { return }
            let source = pairingSource
            let graph = IngredientGraphBuilder.build(
                recipes: source.recipes, language: RecipeGenerationLanguagePreferenceStore.preferredLanguage
            )
            libraryPairings = IngredientPairings(recipes: Array(graph.nodeIDsByRecipe.values), catalogue: source.catalogue)
            hasPairings = true
        }
    }

    private var pairingSource: IngredientPairingSource {
        IngredientPairingSource(
            recipes: libraryStore.recipes, catalogue: IngredientCategory.allCases.flatMap(ingredientCatalog.options(in:))
        )
    }

    private var suggestions: [IngredientCategory: Set<String>] {
        let selections = viewModel.selections
        let shelves = viewModel.framework.applicableCategories.map { category in
            IngredientSuggestionShelf(
                category: category,
                options: ingredientCatalog.options(in: category),
                chosen: selections.selectedOptions[category, default: []].map(IngredientSelectionLabel.baseOption)
                    + selections.customItems(for: category),
                isAtCap: !selections.canSelectMore(in: category)
            )
        }
        return IngredientSuggestions.suggestions(for: shelves, library: libraryPairings).reduce(into: [:]) { result, suggestion in
            result[suggestion.category, default: []].insert(suggestion.option)
        }
    }
}

//* says once that a chip can be held, until its menu is used or the tip is closed
private struct ChipTip: View {
    static let seenKey = "knowsIngredientMenus"
    static func markSeen() { UserDefaults.standard.set(true, forKey: seenKey) }

    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Text("Hold an ingredient or tap its arrow for types and details.")
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 10)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.press)
            .accessibilityLabel("Close")
        }
        .foregroundStyle(Color.appInk)
        .padding(.leading, 14)
        .background(Color.appOn, in: .leaf(7, 24))
    }
}

private extension IngredientCatalogStore {
    func options(in category: IngredientCategory) -> [String] {
        optionGroups(for: category).flatMap(\.options)
    }
}

private struct IngredientCard: View {
    let category: IngredientCategory
    let viewModel: RecipeBuilderViewModel
    let suggestions: Set<String>

    @Environment(IngredientCatalogStore.self) private var ingredientCatalog
    @State private var isAddingCustom = false
    @State private var customDraft = ""
    @FocusState private var isCustomFieldFocused: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    private var selections: RecipeSelections { viewModel.selections }
    private var kept: [String] { ingredientCatalog.keptItems(for: category) }

    var body: some View {
        let canSelectMore = selections.canSelectMore(in: category)

        VStack(alignment: .leading, spacing: 10) {
            let header = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
            header {
                Heading(category.title, size: 19)
                    .accessibilityAddTraits(.isHeader)
                if !textSize.isAccessibilitySize { Spacer(minLength: 8) }
                Text("\(selections.selectionCount(for: category)) of \(category.maxSelectionCount)")
                    .font(.subheadline.weight(.medium).monospacedDigit())
                    .foregroundStyle(Color.appSecondaryText)
                    .contentTransition(.numericText(value: Double(selections.selectionCount(for: category))))
                    .motion(value: selections.selectionCount(for: category))
            }

            FlowLayout {
                ForEach(ingredientCatalog.options(in: category), id: \.self) { option in
                    IngredientChip(
                        name: option,
                        category: category,
                        state: selections.selectionState(for: option, in: category),
                        variants: ingredientCatalog.variants(for: option) ?? [],
                        isSuggested: suggestions.contains(option),
                        canSelectMore: canSelectMore,
                        onToggle: { viewModel.toggle(option, in: category) },
                        canToggleVariant: { selections.canToggle(base: option, variant: $0, in: category) },
                        onToggleVariant: { viewModel.toggleVariant($0, for: option, in: category) }
                    )
                }
                ForEach(kept, id: \.self) { item in
                    IngredientChip(
                        name: item,
                        category: category,
                        state: IngredientOptionSelectionState(isBaseSelected: selections.hasCustomItem(item, in: category), variants: []),
                        canSelectMore: canSelectMore,
                        onToggle: { viewModel.toggleKeptIngredient(item, in: category) },
                        onRemove: {
                            ingredientCatalog.removeKept(item, in: category)
                            viewModel.removeCustomIngredient(item, in: category)
                        }
                    )
                }
                ForEach(selections.unkeptCustomItems(for: category, keeping: kept), id: \.self) { item in
                    IngredientChip(
                        name: item,
                        category: category,
                        state: IngredientOptionSelectionState(isBaseSelected: true, variants: []),
                        canSelectMore: canSelectMore,
                        onToggle: { viewModel.removeCustomIngredient(item, in: category) }
                    )
                }
                if isAddingCustom {
                    customField
                } else if selections.canAddCustomItem(in: category, keeping: kept) {
                    customButton
                }
            }
            // a picked chip can grow, and the ones after it slide along
            .motion(value: selections.selectedOptions[category])
            .motion(value: selections.customItems(for: category))
            .motion(value: kept)
            .motion(value: isAddingCustom)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.appCard(for: category), in: .leaf(7, 24))
    }

    private var customButton: some View {
        Button {
            isAddingCustom = true
            isCustomFieldFocused = true
        } label: {
            Label("Custom", systemImage: "plus")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.appSecondaryText)
                .padding(.horizontal, 13)
                .frame(minHeight: 44)
                .overlay {
                    UnevenRoundedRectangle.leaf(4, 16)
                        .strokeBorder(Color.appText.opacity(0.38), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }
                .contentShape(.leaf(4, 16))
        }
        .buttonStyle(.press)
    }

    private var customField: some View {
        let title = "Add \(category.title.lowercased())"

        return TextField(title, text: $customDraft, prompt: Text(textSize.isAccessibilitySize ? "Custom" : title).foregroundStyle(Color.appSecondaryText))
            .font(.subheadline)
            .focused($isCustomFieldFocused)
            .submitLabel(.done)
            .onSubmit(commitCustom)
            .onChange(of: isCustomFieldFocused) { _, isFocused in
                if !isFocused, isAddingCustom { commitCustom() }
            }
            .padding(.horizontal, 13)
            .frame(maxWidth: textSize.isAccessibilitySize ? .infinity : 200)
            .frame(minHeight: 44)
            .background(Color.appInset, in: .leaf(4, 16))
            .overlay { UnevenRoundedRectangle.leaf(4, 16).strokeBorder(category.signColor, lineWidth: 1.5) }
    }

    private func commitCustom() {
        let name = customDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        customDraft = ""
        isAddingCustom = false
        isCustomFieldFocused = false
        if !name.isEmpty, viewModel.addCustomIngredient(name, in: category, keeping: kept) {
            ingredientCatalog.keep(RecipeSelections.customItemName(name), in: category)
        }
    }
}

//* a tap picks the ingredient, and a long press or its arrow opens its details and types
private struct IngredientChip: View {
    let name: String
    let category: IngredientCategory
    let state: IngredientOptionSelectionState
    var variants: [String] = []
    var isSuggested = false
    let canSelectMore: Bool
    let onToggle: () -> Void
    var canToggleVariant: (String) -> Bool = { _ in true }
    var onToggleVariant: (String) -> Void = { _ in }
    var onRemove: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(IngredientInspector.self) private var inspector: IngredientInspector?

    private var isPicked: Bool { state.isBaseSelected || !state.variants.isEmpty }
    private var isDimmed: Bool { !isPicked && !canSelectMore }

    private var variantLabel: String? {
        guard let first = state.variants.first else { return nil }
        let others = state.variants.count - 1
        return others == 0 ? first : "\(first) +\(others)"
    }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onToggle) {
                HStack(spacing: 7) {
                    IngredientIconView(ingredient: name, size: 20)
                    Text(name)
                        .font(.subheadline.weight(isPicked ? .semibold : .medium))
                        .multilineTextAlignment(.leading)
                }
                .foregroundStyle(isPicked ? Color.appInk : Color.appText)
                .padding(.leading, 10)
                .padding(.vertical, 4)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.press)
            .accessibilityLabel(name)
            .accessibilityValue(state.variants.joined(separator: ", "))
            .accessibilityHint(isSuggested && !isPicked ? "Suggested, it goes well with what you have picked." : "")
            .accessibilityAddTraits(isPicked ? .isSelected : [])
            .contextMenu { menu }
            Menu { menu } label: { arrow }
                .accessibilityLabel("Options for \(name)")
        }
        .background(isPicked ? category.accentColor : .appChip, in: .leaf(4, 16))
        .overlay {
            if isSuggested, !isPicked, !isDimmed {
                UnevenRoundedRectangle.leaf(4, 16)
                    .strokeBorder(category.signColor, style: StrokeStyle(lineWidth: 1.25, dash: [3, 2.5]))
                    .allowsHitTesting(false)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isPicked)
        .motion(Motion.color, value: isSuggested)
        .dimmed(isDimmed, to: 0.42)
    }

    @ViewBuilder
    private var menu: some View {
        Button("Details", systemImage: "info.circle") {
            ChipTip.markSeen()
            inspector?.inspect(name, category: category)
        }
        Divider()
        ForEach(variants, id: \.self) { variant in
            Toggle(variant, isOn: Binding(get: { state.isVariantSelected(variant) }, set: { _ in
                ChipTip.markSeen()
                onToggleVariant(variant)
            }))
            .disabled(!canToggleVariant(variant))
        }
        if let onRemove {
            Button("Remove \(name) for good", systemImage: "trash", role: .destructive, action: onRemove)
        }
    }

    private var arrow: some View {
        Group {
            if let variantLabel {
                Text(variantLabel)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color.appInk.opacity(0.7))
                    .padding(.leading, 7)
                    .padding(.trailing, 13)
                    .frame(minWidth: 44, minHeight: 44)
            } else {
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(isPicked ? Color.appInk : Color.appSecondaryText)
                    .frame(width: 32, height: 44)
            }
        }
        .contentShape(.rect)
    }

}

private struct IngredientPairingSource: Equatable {
    let recipes: [SavedRecipe]
    let catalogue: [String]
}
