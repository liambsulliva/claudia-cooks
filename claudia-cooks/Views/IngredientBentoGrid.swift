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
    var columnWidths: [CGFloat]
    var rowHeights: [CGFloat]
}

/// Lays out bento cells on a fixed column grid, expanding each cell to the tallest
/// height in its row and the widest width in each column it occupies.
struct EqualSizeBentoLayout: Layout {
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
        computeLayout(subviews: subviews, proposedWidth: nil)
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout EqualSizeBentoLayoutCache
    ) -> CGSize {
        cache = computeLayout(subviews: subviews, proposedWidth: proposal.width)
        let totalWidth = cache.columnWidths.reduce(0, +)
            + gutter * CGFloat(max(0, cache.columnWidths.count - 1))
        let totalHeight = cache.rowHeights.reduce(0, +)
            + gutter * CGFloat(max(0, cache.rowHeights.count - 1))
        return CGSize(width: totalWidth, height: totalHeight)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout EqualSizeBentoLayoutCache
    ) {
        let cachedWidth = cache.columnWidths.reduce(0, +) + gutter
        if abs(cachedWidth - bounds.width) > 0.5 {
            cache = computeLayout(subviews: subviews, proposedWidth: bounds.width)
        }

        var y = bounds.minY

        for rowIndex in cache.rowHeights.indices {
            let rowHeight = cache.rowHeights[rowIndex]
            let rowPlacements = placements.filter { $0.row == rowIndex }

            for placement in rowPlacements {
                let cellWidth = cellWidth(
                    column: placement.column,
                    columnSpan: placement.columnSpan,
                    columnWidths: cache.columnWidths
                )
                let x = bounds.minX + columnOffset(
                    placement.column,
                    columnWidths: cache.columnWidths
                )

                subviews[placement.subviewIndex].place(
                    at: CGPoint(x: x, y: y),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: cellWidth, height: rowHeight)
                )
            }

            y += rowHeight
            if rowIndex < cache.rowHeights.count - 1 {
                y += gutter
            }
        }
    }

    private func computeLayout(
        subviews: Subviews,
        proposedWidth: CGFloat?
    ) -> EqualSizeBentoLayoutCache {
        let width = proposedWidth.flatMap { $0.isFinite ? $0 : nil } ?? 500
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

        return EqualSizeBentoLayoutCache(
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

        EqualSizeBentoLayout(rows: layoutRows, gutter: BentoGridMetrics.gutter) {
            ForEach(layoutCells, id: \.category) { cell in
                categorySection(for: cell, suggestedOptions: suggestedOptions[cell.category, default: []])
            }
        }
        .onChange(of: pairingSource, initial: true) { _, source in
            let graph = IngredientGraphBuilder.build(recipes: source.recipes)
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
            onToggle: { onToggle($0, cell.category) },
            onToggleVariant: { base, variant in
                onToggleVariant(base, variant, cell.category)
            },
            onAddCustomItem: { text in
                onAddCustomItem(text, cell.category)
            },
            onToggleKeptItem: { item in
                onToggleKeptItem(item, cell.category)
            },
            onRemoveCustomItem: { item in
                onRemoveCustomItem(item, cell.category)
            }
        )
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
