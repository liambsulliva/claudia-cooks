//
//  IngredientBentoGrid.swift
//  claudia-cooks
//

import SwiftUI

enum BentoGridMetrics {
    static let gutter: CGFloat = 12
    static let columnCount = 2
}

struct BentoCell: Hashable {
    let category: IngredientCategory
    let columnSpan: Int
}

struct BentoRow: Hashable {
    let cells: [BentoCell]
}

extension Array where Element == IngredientCategory {
    var bentoLayout: [BentoRow] {
        guard let first = first else {
            return []
        }

        var rows = [BentoRow(cells: [BentoCell(category: first, columnSpan: 2)])]
        var remaining = Array(dropFirst())

        while !remaining.isEmpty {
            if remaining.count == 1 {
                rows.append(BentoRow(cells: [BentoCell(category: remaining[0], columnSpan: 2)]))
                break
            }

            let left = remaining.removeFirst()
            let right = remaining.removeFirst()
            rows.append(
                BentoRow(cells: [
                    BentoCell(category: left, columnSpan: 1),
                    BentoCell(category: right, columnSpan: 1)
                ])
            )
        }

        return rows
    }
}

private struct BentoLayoutPlacement {
    let subviewIndex: Int
    let row: Int
    let column: Int
    let columnSpan: Int
}

struct EqualSizeBentoLayoutCache {
    struct Measured {
        let width: CGFloat
        let columnWidths: [CGFloat]
        let rowHeights: [CGFloat]
    }

    //* one entry for each width asked for since a card last changed
    var measured: [Measured] = []
}

/// Lays out bento cells on a fixed column grid, expanding each cell to the tallest
/// height in its row and the widest width in each column it occupies.
struct EqualSizeBentoLayout: UnalignedLayout {
    let rows: [BentoRow]
    let gutter: CGFloat

    private var placements: [BentoLayoutPlacement] {
        var result: [BentoLayoutPlacement] = []
        var subviewIndex = 0

        for (rowIndex, row) in rows.enumerated() {
            var column = 0
            for cell in row.cells {
                result.append(
                    BentoLayoutPlacement(
                        subviewIndex: subviewIndex,
                        row: rowIndex,
                        column: column,
                        columnSpan: cell.columnSpan
                    )
                )
                subviewIndex += 1
                column += cell.columnSpan
            }
        }

        return result
    }

    func makeCache(subviews: Subviews) -> EqualSizeBentoLayoutCache {
        EqualSizeBentoLayoutCache()
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout EqualSizeBentoLayoutCache
    ) -> CGSize {
        let measured = measure(subviews, width: proposal.width, cache: &cache)
        let totalWidth = measured.columnWidths.reduce(0, +)
            + gutter * CGFloat(max(0, measured.columnWidths.count - 1))
        let totalHeight = measured.rowHeights.reduce(0, +)
            + gutter * CGFloat(max(0, measured.rowHeights.count - 1))
        return CGSize(width: totalWidth, height: totalHeight)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout EqualSizeBentoLayoutCache
    ) {
        let measured = measure(subviews, width: bounds.width, cache: &cache)
        var y = bounds.minY

        for rowIndex in measured.rowHeights.indices {
            let rowHeight = measured.rowHeights[rowIndex]
            let rowPlacements = placements.filter { $0.row == rowIndex }

            for placement in rowPlacements {
                let cellWidth = cellWidth(
                    column: placement.column,
                    columnSpan: placement.columnSpan,
                    columnWidths: measured.columnWidths
                )
                let x = bounds.minX + columnOffset(
                    placement.column,
                    columnWidths: measured.columnWidths
                )

                subviews[placement.subviewIndex].place(
                    at: CGPoint(x: x, y: y),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: cellWidth, height: rowHeight)
                )
            }

            y += rowHeight
            if rowIndex < measured.rowHeights.count - 1 {
                y += gutter
            }
        }
    }

    private func measure(
        _ subviews: Subviews, width proposedWidth: CGFloat?, cache: inout EqualSizeBentoLayoutCache
    ) -> EqualSizeBentoLayoutCache.Measured {
        let width = proposedWidth.flatMap { $0.isFinite ? $0 : nil } ?? 500
        if let known = cache.measured.first(where: { abs($0.width - width) <= 0.5 }) { return known }

        let measured = computeLayout(subviews: subviews, width: width)
        cache.measured.append(measured)
        return measured
    }

    private func computeLayout(subviews: Subviews, width: CGFloat) -> EqualSizeBentoLayoutCache.Measured {
        let columnWidths = Array(repeating: max(0, width - gutter) / 2, count: BentoGridMetrics.columnCount)
        var rowHeights = Array(repeating: CGFloat(0), count: rows.count)

        for placement in placements {
            let cellWidth = cellWidth(
                column: placement.column,
                columnSpan: placement.columnSpan,
                columnWidths: columnWidths
            )
            let measured = subviews[placement.subviewIndex].sizeThatFits(
                ProposedViewSize(width: cellWidth, height: nil)
            )
            rowHeights[placement.row] = max(rowHeights[placement.row], measured.height)
        }

        return EqualSizeBentoLayoutCache.Measured(
            width: width,
            columnWidths: columnWidths,
            rowHeights: rowHeights
        )
    }

    private func columnOffset(_ column: Int, columnWidths: [CGFloat]) -> CGFloat {
        var offset: CGFloat = 0
        for index in 0..<column {
            offset += columnWidths[index]
            offset += gutter
        }
        return offset
    }

    private func cellWidth(
        column: Int,
        columnSpan: Int,
        columnWidths: [CGFloat]
    ) -> CGFloat {
        var width = CGFloat(0)
        for index in column..<(column + columnSpan) {
            width += columnWidths[index]
            if index < column + columnSpan - 1 {
                width += gutter
            }
        }
        return width
    }
}

//* what a click does, kept in one object so a section or chip that skips a redraw still acts on the open recipe
private final class ChipActions {
    var toggle: (String, IngredientCategory) -> Void = { _, _ in }
    var toggleVariant: (String, String, IngredientCategory) -> Void = { _, _, _ in }
    var addCustomItem: (String, IngredientCategory) -> Bool = { _, _ in false }
    var toggleKeptItem: (String, IngredientCategory) -> Void = { _, _ in }
    var removeCustomItem: (String, IngredientCategory) -> Void = { _, _ in }
}

struct IngredientBentoGrid: View {
    @Environment(IngredientCatalogStore.self) private var ingredientCatalog
    @Environment(RecipeLibraryStore.self) private var libraryStore: RecipeLibraryStore?

    let categories: [IngredientCategory]
    var singleColumn = false
    let selections: RecipeSelections
    @Binding var openVariantMenu: (category: IngredientCategory, option: String)?
    let onToggle: (String, IngredientCategory) -> Void
    let onToggleVariant: (String, String, IngredientCategory) -> Void
    let onAddCustomItem: (String, IngredientCategory) -> Bool
    let onToggleKeptItem: (String, IngredientCategory) -> Void
    let onRemoveCustomItem: (String, IngredientCategory) -> Void

    @State private var libraryPairings = IngredientPairings()
    @State private var chipActions = ChipActions()

    private var layoutRows: [BentoRow] {
        if singleColumn {
            return categories.map { BentoRow(cells: [BentoCell(category: $0, columnSpan: 2)]) }
        }
        return categories.bentoLayout
    }

    private var layoutCells: [BentoCell] {
        layoutRows.flatMap(\.cells)
    }

    private var pairingSource: IngredientPairingSource {
        IngredientPairingSource(
            recipes: libraryStore?.recipes ?? [],
            catalogue: IngredientCategory.allCases.flatMap(options)
        )
    }

    private var suggestedOptions: [IngredientCategory: Set<String>] {
        let shelves = categories.map { category in
            IngredientSuggestionShelf(
                category: category,
                options: options(for: category),
                chosen: selections.selectedOptions[category, default: []]
                    .map(IngredientSelectionLabel.baseOption)
                    + selections.customItems(for: category),
                isAtCap: !selections.canSelectMore(in: category)
            )
        }

        return IngredientSuggestions.suggestions(for: shelves, library: libraryPairings)
            .reduce(into: [:]) { result, suggestion in
                result[suggestion.category, default: []].insert(suggestion.option)
            }
    }

    var body: some View {
        let suggestedOptions = suggestedOptions
        let _ = (chipActions.toggle, chipActions.toggleVariant) = (onToggle, onToggleVariant)
        let _ = (chipActions.addCustomItem, chipActions.toggleKeptItem, chipActions.removeCustomItem)
            = (onAddCustomItem, onToggleKeptItem, onRemoveCustomItem)

        EqualSizeBentoLayout(rows: layoutRows, gutter: BentoGridMetrics.gutter) {
            ForEach(layoutCells, id: \.category) { cell in
                categorySection(for: cell, suggestedOptions: suggestedOptions[cell.category, default: []])
            }
        }
        .task(id: pairingSource) {
            // waits for a run of clicks or typing to end, since this reads the whole library
            guard (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
            let source = pairingSource
            let graph = IngredientGraphBuilder.build(
                recipes: source.recipes, language: RecipeGenerationLanguagePreferenceStore.preferredLanguage
            )
            libraryPairings = IngredientPairings(
                recipes: Array(graph.nodeIDsByRecipe.values),
                catalogue: source.catalogue
            )
        }
    }

    private func options(for category: IngredientCategory) -> [String] {
        ingredientCatalog.optionGroups(for: category).flatMap(\.options)
    }

    private func categorySection(for cell: BentoCell, suggestedOptions: Set<String>) -> some View {
        IngredientCategorySection(
            category: cell.category,
            openVariantMenu: $openVariantMenu,
            chosen: IngredientCategorySection.Chosen(
                options: selections.selectedOptions[cell.category, default: []],
                customItems: selections.customItems(for: cell.category),
                openMenuOption: openVariantMenu?.category == cell.category ? openVariantMenu?.option : nil
            ),
            selectionState: { option in
                selections.selectionState(for: option, in: cell.category)
            },
            selectionCount: selections.selectionCount(for: cell.category),
            isAtCategoryCap: selections.isAtCategoryCap(cell.category),
            isAtTotalCap: selections.isAtTotalCap,
            customItems: selections.unkeptCustomItems(
                for: cell.category, keeping: ingredientCatalog.keptItems(for: cell.category)
            ),
            isKeptItemPicked: { item in
                selections.hasCustomItem(item, in: cell.category)
            },
            canAddCustomItem: selections.canAddCustomItem(
                in: cell.category, keeping: ingredientCatalog.keptItems(for: cell.category)
            ),
            suggestedOptions: suggestedOptions,
            onToggle: { [chipActions] in chipActions.toggle($0, cell.category) },
            onToggleVariant: { [chipActions] base, variant in
                chipActions.toggleVariant(base, variant, cell.category)
            },
            onAddCustomItem: { [chipActions] in chipActions.addCustomItem($0, cell.category) },
            onToggleKeptItem: { [chipActions] in chipActions.toggleKeptItem($0, cell.category) },
            onRemoveCustomItem: { [chipActions] in chipActions.removeCustomItem($0, cell.category) }
        )
        .equatable()
    }
}

private struct IngredientPairingSource: Equatable {
    let recipes: [SavedRecipe]
    let catalogue: [String]
}

#Preview {
    @Previewable @State var selections = RecipeSelections()
    @Previewable @State var openVariantMenu: (category: IngredientCategory, option: String)?

    IngredientBentoGrid(
        categories: RecipeFramework.bowls.applicableCategories,
        selections: selections,
        openVariantMenu: $openVariantMenu,
        onToggle: { option, category in
            selections.toggle(option, in: category)
        },
        onToggleVariant: { base, variant, category in
            selections.toggle(base: base, variant: variant, in: category)
        },
        onAddCustomItem: { text, category in
            selections.addCustomItem(text, in: category)
        },
        onToggleKeptItem: { item, category in
            selections.toggleKeptItem(item, in: category)
        },
        onRemoveCustomItem: { item, category in
            selections.removeCustomItem(item, in: category)
        }
    )
    .padding()
    .frame(width: 560)
    .environment(IngredientCatalogStore())
}
