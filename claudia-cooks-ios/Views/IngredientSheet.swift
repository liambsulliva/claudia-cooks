//
//  IngredientSheet.swift
//  claudia-cooks-ios
//

import SwiftUI

struct IngredientSheet: View {
    let viewModel: RecipeBuilderViewModel

    @Environment(\.dismiss) private var dismiss
    @Environment(RecipeLibraryStore.self) private var libraryStore
    @Environment(IngredientCatalogStore.self) private var ingredientCatalog
    @State private var libraryPairings = IngredientPairings()

    var body: some View {
        let suggestions = suggestions

        ScrollView {
            VStack(spacing: 10) {
                ForEach(viewModel.framework.applicableCategories) { category in
                    IngredientCard(category: category, viewModel: viewModel, suggestions: suggestions[category, default: []])
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Heading("Ingredients", size: 22, weight: 680)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Done") { dismiss() }
                    .font(.body.weight(.semibold))
                    .frame(minWidth: 44, minHeight: 44)
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 2)
            .background(Color.appBackground)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PromptBar(viewModel: viewModel)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
        }
        .foregroundStyle(Color.appText)
        .tint(.appText)
        .presentationDetents([.fraction(0.76), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.appBackground)
        .task(id: pairingSource) {
            let source = pairingSource
            let graph = IngredientGraphBuilder.build(recipes: source.recipes)
            libraryPairings = IngredientPairings(recipes: Array(graph.nodeIDsByRecipe.values), catalogue: source.catalogue)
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

    private var selections: RecipeSelections { viewModel.selections }
    private var kept: [String] { ingredientCatalog.keptItems(for: category) }

    var body: some View {
        let canSelectMore = selections.canSelectMore(in: category)

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Heading(category.title, size: 19)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text("\(selections.selectionCount(for: category)) of \(category.maxSelectionCount)")
                    .font(.subheadline.weight(.medium).monospacedDigit())
                    .foregroundStyle(Color.appSecondaryText)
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

        return TextField(title, text: $customDraft, prompt: Text(title).foregroundStyle(Color.appSecondaryText))
            .font(.subheadline)
            .focused($isCustomFieldFocused)
            .submitLabel(.done)
            .onSubmit(commitCustom)
            .onChange(of: isCustomFieldFocused) { _, isFocused in
                if !isFocused, isAddingCustom { commitCustom() }
            }
            .padding(.horizontal, 13)
            .frame(width: 200)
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

//* a tap picks the ingredient, and a long press lists its types
private struct IngredientChip: View {
    let name: String
    let category: IngredientCategory
    let state: IngredientOptionSelectionState
    var variants: [String] = []
    var isSuggested = false
    let canSelectMore: Bool
    let onToggle: () -> Void
    var onToggleVariant: (String) -> Void = { _ in }
    var onRemove: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isPicked: Bool { state.isBaseSelected || !state.variants.isEmpty }
    private var isDimmed: Bool { !isPicked && !canSelectMore }

    var body: some View {
        chip
            .opacity(isDimmed ? 0.42 : 1)
            .accessibilityLabel(name)
            .accessibilityValue(state.variants.joined(separator: ", "))
            .accessibilityHint(isSuggested && !isPicked ? "Suggested, it goes well with what you have picked." : "")
            .accessibilityAddTraits(isPicked ? .isSelected : [])
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isPicked)
    }

    @ViewBuilder
    private var chip: some View {
        if variants.isEmpty, onRemove == nil {
            Button(action: onToggle) { label }
                .buttonStyle(.press)
        } else {
            Menu {
                ForEach(variants, id: \.self) { variant in
                    Toggle(variant, isOn: Binding(get: { state.isVariantSelected(variant) }, set: { _ in onToggleVariant(variant) }))
                }
                if let onRemove {
                    Button("Remove \(name) for good", systemImage: "trash", role: .destructive, action: onRemove)
                }
            } label: {
                label
            } primaryAction: {
                onToggle()
            }
            .buttonStyle(.press)
        }
    }

    private var label: some View {
        HStack(spacing: 7) {
            IngredientIconView(ingredient: name, size: 20)
            VStack(alignment: .leading, spacing: 0) {
                Text(name)
                    .font(.subheadline.weight(isPicked ? .semibold : .medium))
                if !state.variants.isEmpty {
                    Text(state.variants.joined(separator: ", "))
                        .font(.caption2)
                }
            }
        }
        .foregroundStyle(isPicked ? Color.appInk : Color.appText)
        .padding(.leading, 10)
        .padding(.trailing, 13)
        .frame(minHeight: 44)
        .background(isPicked ? category.accentColor : .appChip, in: .leaf(4, 16))
        .overlay {
            if isSuggested, !isPicked, !isDimmed {
                UnevenRoundedRectangle.leaf(4, 16)
                    .strokeBorder(category.signColor, style: StrokeStyle(lineWidth: 1.25, dash: [3, 2.5]))
            }
        }
        .contentShape(.leaf(4, 16))
    }
}

private struct IngredientPairingSource: Equatable {
    let recipes: [SavedRecipe]
    let catalogue: [String]
}
