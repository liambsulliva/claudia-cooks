//
//  IngredientCategorySection.swift
//  claudia-cooks
//
//

import SwiftUI

/// A lazy grid of chips that tells its card how tall it is from how many chips it holds.
//! asked for its size, a lazy grid builds and measures its chips again for every width its card is offered
struct ChipGrid<Chips: View>: View {
    static var minimumChipWidth: CGFloat { 96 }
    static var spacing: CGFloat { 7 }

    let chipCount: Int
    @ViewBuilder let chips: Chips

    var body: some View {
        ChipGridFrame(chipCount: chipCount, minimumChipWidth: Self.minimumChipWidth, spacing: Self.spacing) {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: Self.minimumChipWidth), spacing: Self.spacing)],
                alignment: .leading,
                spacing: Self.spacing
            ) {
                chips
            }
        }
    }
}

private struct ChipGridFrame: UnalignedLayout {
    let chipCount: Int
    let minimumChipWidth: CGFloat
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let width = proposal.width, width.isFinite else {
            return subviews.first?.sizeThatFits(proposal) ?? .zero
        }
        let columnCount = max(1, Int((width + spacing) / (minimumChipWidth + spacing)))
        let rowCount = CGFloat((chipCount + columnCount - 1) / columnCount)
        return CGSize(width: width, height: max(0, rowCount * (IngredientOptionChip.height + spacing) - spacing))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

struct IngredientCategorySection: View {
    //* what the closures below answer from, so two sections can be compared
    struct Chosen: Equatable {
        var options: Set<String> = []
        var customItems: [String] = []
        var openMenuOption: String?
    }

    @Environment(IngredientCatalogStore.self) private var ingredientCatalog
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let category: IngredientCategory
    @Binding var openVariantMenu: (category: IngredientCategory, option: String)?
    var chosen = Chosen()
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

                        ChipGrid(chipCount: group.options.count) {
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
                                .equatable()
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
                    .contentTransition(.numericText(value: Double(selectionCount)))
                    .accessibilityLabel("\(selectionCount) of \(category.maxSelectionCount) selected")
            }
        }
        .motion(Motion.color, value: selectionCount)
    }

    @ViewBuilder
    private var customIngredientRow: some View {
        let chips = ingredientCatalog.keptItems(for: category).map { CustomChip(name: $0, isKept: true) }
            + customItems.map { CustomChip(name: $0, isKept: false) }

        if !chips.isEmpty || isAddingCustom || canAddCustomItem {
            let chipCount = chips.count + (isAddingCustom || canAddCustomItem ? 1 : 0)

            ChipGrid(chipCount: chipCount) {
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
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { onRemoveCustomItem(item) }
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
                .frame(maxWidth: .infinity, minHeight: 30)
                .overlay {
                    shape.strokeBorder(
                        Color.appText.opacity(0.38),
                        style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                    )
                }
                .contentShape(shape)
                .modifier(HoverInk())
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

//! everything a section shows from outside has to be compared, and its closures have to work for whichever recipe is open
extension IngredientCategorySection: Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.category == rhs.category
            && lhs.chosen == rhs.chosen
            && lhs.selectionCount == rhs.selectionCount
            && lhs.isAtCategoryCap == rhs.isAtCategoryCap
            && lhs.isAtTotalCap == rhs.isAtTotalCap
            && lhs.customItems == rhs.customItems
            && lhs.canAddCustomItem == rhs.canAddCustomItem
            && lhs.suggestedOptions == rhs.suggestedOptions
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
