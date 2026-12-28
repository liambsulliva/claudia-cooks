//
//  IngredientCategorySection.swift
//  claudia-cooks
//
//

import SwiftUI

struct IngredientCategorySection: View {
    @Environment(IngredientCatalogStore.self) private var ingredientCatalog
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let category: IngredientCategory
    @Binding var openVariantMenu: (category: IngredientCategory, option: String)?
    let selectionState: (String) -> IngredientOptionSelectionState
    let selectionCount: Int
    let isAtCategoryCap: Bool
    let isAtTotalCap: Bool
    //* the open recipe's custom items that aren't kept
    let customItems: [String]
    let isKeptItemPicked: (String) -> Bool
    let canAddCustomItem: Bool
    var suggestedOptions: Set<String> = []
    let onToggle: (String) -> Void
    let onToggleVariant: (String, String) -> Void
    let onAddCustomItem: (String) -> Bool
    let onToggleKeptItem: (String) -> Void
    let onRemoveCustomItem: (String) -> Void

    //! isKept is part of the identity, since the grid goes on drawing the old chip when one ID changes from custom to kept
    private struct CustomChip: Hashable {
        let name: String
        let isKept: Bool
    }

    @State private var isAddingCustom = false
    @State private var customDraft = ""
    @FocusState private var isCustomFieldFocused: Bool

    private let columns = [
        GridItem(.adaptive(minimum: 96), spacing: 7)
    ]

    private var isDimmedAtCap: Bool {
        isAtCategoryCap || isAtTotalCap
    }

    private var capHelpText: String? {
        if isAtTotalCap {
            return "Dish limit reached (\(RecipeSelections.maxTotalIngredients) ingredients)."
        }
        if isAtCategoryCap {
            return "\(category.title) limit reached (\(category.maxSelectionCount))."
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            header

            VStack(alignment: .leading, spacing: 11) {
                ForEach(ingredientCatalog.optionGroups(for: category), id: \.subgroup) { group in
                    VStack(alignment: .leading, spacing: 7) {
                        Text(group.subgroup)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.appSecondaryText)

                        LazyVGrid(columns: columns, alignment: .leading, spacing: 7) {
                            ForEach(group.options, id: \.self) { option in
                                IngredientOptionChip(
                                    option: option,
                                    category: category,
                                    selectionState: selectionState(option),
                                    isDimmedAtCap: isDimmedAtCap,
                                    capHelpText: capHelpText,
                                    isSuggested: suggestedOptions.contains(option),
                                    isMenuPresented: Binding(
                                        get: {
                                            openVariantMenu?.category == category
                                                && openVariantMenu?.option == option
                                        },
                                        set: { isPresented in
                                            if isPresented {
                                                openVariantMenu = (category, option)
                                            } else if openVariantMenu?.category == category,
                                                      openVariantMenu?.option == option {
                                                openVariantMenu = nil
                                            }
                                        }
                                    ),
                                    onToggle: { onToggle(option) },
                                    onToggleVariant: { variant in
                                        onToggleVariant(option, variant)
                                    }
                                )
                            }
                        }
                    }
                }
            }

            customIngredientRow
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            UnevenRoundedRectangle.leaf(6, 22)
                .fill(Color.appCard(for: category))
        }
        .onChange(of: customDraft) { _, newValue in
            if newValue.count > RecipeSelections.maxCustomItemLength {
                customDraft = String(newValue.prefix(RecipeSelections.maxCustomItemLength))
            }
        }
        .onChange(of: isCustomFieldFocused) { _, focused in
            if !focused, isAddingCustom {
                commitOrDismissCustomInput()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 7) {
            SolarIcon(category.icon, size: 17)
                .foregroundStyle(category.signColor)
                .accessibilityHidden(true)

            Heading(category.title, size: 16)

            Spacer(minLength: 8)

            if selectionCount > 0 {
                Text("\(selectionCount) / \(category.maxSelectionCount)")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(isAtCategoryCap ? Color.appBad : Color.appText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        isAtCategoryCap
                            ? Color.appBad.opacity(0.12)
                            : Color.appFaint,
                        in: .leafBadge
                    )
                    .accessibilityLabel("\(selectionCount) of \(category.maxSelectionCount) selected")
            }
        }
    }

    @ViewBuilder
    private var customIngredientRow: some View {
        let chips = ingredientCatalog.keptItems(for: category).map { CustomChip(name: $0, isKept: true) }
            + customItems.map { CustomChip(name: $0, isKept: false) }

        if !chips.isEmpty || isAddingCustom || canAddCustomItem {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 7) {
                ForEach(chips, id: \.self) { chip in
                    if chip.isKept {
                        keptItemChip(chip.name)
                    } else {
                        customItemChip(chip.name)
                    }
                }

                if isAddingCustom {
                    customDraftField
                } else if canAddCustomItem {
                    addCustomButton
                }
            }
        }
    }

    private func keptItemChip(_ item: String) -> some View {
        IngredientOptionChip(
            option: item,
            category: category,
            selectionState: IngredientOptionSelectionState(isBaseSelected: isKeptItemPicked(item), variants: []),
            isDimmedAtCap: isDimmedAtCap,
            capHelpText: capHelpText,
            isMenuPresented: .constant(false),
            onToggle: { onToggleKeptItem(item) },
            onToggleVariant: { _ in },
            onRemove: {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                    ingredientCatalog.removeKept(item, in: category)
                    onRemoveCustomItem(item)
                }
            }
        )
    }

    private func customItemChip(_ item: String) -> some View {
        HStack(spacing: 4) {
            IngredientIconView(ingredient: item)

            Text(item)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.tail)
                .help(item)

            Spacer(minLength: 2)

            ChipIconButton(
                systemImage: "xmark",
                label: "Remove \(item)",
                tint: .appInk,
                helpText: "Remove \(item) from this recipe."
            ) {
                onRemoveCustomItem(item)
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 5)
        .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
        .foregroundStyle(Color.appInk)
        .background(category.accentColor, in: .leafChip)
    }

    private var addCustomButton: some View {
        let shape = UnevenRoundedRectangle.leafChip

        return Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
                isAddingCustom = true
            }
            isCustomFieldFocused = true
        } label: {
            Label("Custom", systemImage: "plus")
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.appSecondaryText)
                .frame(maxWidth: .infinity, minHeight: 30)
                .overlay {
                    shape.strokeBorder(
                        Color.appText.opacity(0.38),
                        style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                    )
                }
                .contentShape(shape)
        }
        .buttonStyle(.press)
        .clickablePointer()
        .contentShape(.focusEffect, shape)
        .help("Add a custom \(category.title.lowercased()) ingredient (up to \(RecipeSelections.maxCustomItemLength) characters).")
    }

    private var customDraftField: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

        return TextField(
            "Add \(category.title.lowercased())",
            text: $customDraft,
            prompt: Text("Add \(category.title.lowercased())").foregroundStyle(Color.appSecondaryText)
        )
            .textFieldStyle(.plain)
            .font(.caption)
            .focused($isCustomFieldFocused)
            .onSubmit {
                commitOrDismissCustomInput()
            }
            .onExitCommand {
                cancelCustomInput()
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 30)
            .contentShape(shape)
            .simultaneousGesture(TapGesture().onEnded { isCustomFieldFocused = true })
            .keepsTextFocus()
            .background(Color.appInset, in: shape)
            .overlay {
                shape.strokeBorder(category.signColor, lineWidth: 1.5)
            }
    }

    private func commitOrDismissCustomInput() {
        let trimmed = customDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, onAddCustomItem(trimmed) {
            ingredientCatalog.keep(RecipeSelections.customItemName(trimmed), in: category)
        }
        cancelCustomInput()
    }

    private func cancelCustomInput() {
        customDraft = ""
        isCustomFieldFocused = false
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) {
            isAddingCustom = false
        }
    }
}

#Preview {
    @Previewable @State var selections = RecipeSelections()
    @Previewable @State var openVariantMenu: (category: IngredientCategory, option: String)?

    IngredientCategorySection(
        category: .protein,
        openVariantMenu: $openVariantMenu,
        selectionState: { selections.selectionState(for: $0, in: .protein) },
        selectionCount: selections.selectionCount(for: .protein),
        isAtCategoryCap: selections.isAtCategoryCap(.protein),
        isAtTotalCap: selections.isAtTotalCap,
        customItems: selections.customItems(for: .protein),
        isKeptItemPicked: { selections.hasCustomItem($0, in: .protein) },
        canAddCustomItem: selections.canAddCustomItem(in: .protein),
        onToggle: { selections.toggle($0, in: .protein) },
        onToggleVariant: { base, variant in
            selections.toggle(base: base, variant: variant, in: .protein)
        },
        onAddCustomItem: { selections.addCustomItem($0, in: .protein) },
        onToggleKeptItem: { selections.toggleKeptItem($0, in: .protein) },
        onRemoveCustomItem: { selections.removeCustomItem($0, in: .protein) }
    )
    .padding()
    .frame(width: 280)
    .environment(IngredientCatalogStore())
}
