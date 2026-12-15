#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
{
    cat Views/FrameworkBuildScreenLayout.swift Views/IngredientTagRows.swift
    cat Models/IngredientCategory.swift
    sed -n "/^enum IngredientSelectionLabel /, /^}/p" Models/IngredientVariantCatalog.swift
    cat Models/RecipeSelections.swift Models/StoredRecipeSelections.swift
    cat <<'SWIFT'

var cases = 0
var tagCases = 0
var minWide = CGSize(width: 999, height: 999)
var minDrawer = CGSize(width: 999, height: 999)
var minIngredients: CGFloat = 999
var maxBlank: CGFloat = 0
var drawerSizes = 0
var sizes = 0
for w in stride(from: 780, through: 2580, by: 50) {
    for sidebar in [0, 215, 248, 300] {
        let width = CGFloat(w - sidebar - (sidebar > 0 ? 1 : 0))
        for count in 1...14 {
            for base in [55, 90, 260] {
                let labels = (0..<count).map { CGFloat(base + ($0 * 31) % 55) }
                let ideal = IngredientTagRows(widths: labels, limit: nil)
                let limit = min(width - 78, max(430, ideal.width))
                let tags = IngredientTagRows(widths: labels, limit: limit)
                precondition(tags.rows.count <= 2 && tags.rows.flatMap { Array($0) } == Array(labels.indices))
                for row in tags.rows {
                    precondition(tags.widths[row].reduce(0,+) + CGFloat(row.count-1)*6 <= limit + 0.001)
                }
                precondition(tags.widths.allSatisfy { $0 >= 48 })
                tagCases += 1
            }
        }
        for h in stride(from: 620, through: 1620, by: 50) {
            for screen in [1440, 1728, 2560, 3840] where w <= screen + 20 {
                let size = CGSize(width: width, height: CGFloat(h - 64))
                var first: FrameworkBuildScreenLayout?
                for dock in [96, 130, 158, 215] {
                    func make(_ height: CGFloat) -> FrameworkBuildScreenLayout {
                        FrameworkBuildScreenLayout(size: size, dockHeight: height, windowWidth: CGFloat(w), screenWidth: CGFloat(screen))
                    }
                    let dockHeight = min(CGFloat(dock), make(0).compactDock ? 180 : 215)
                    let layout = make(dockHeight)
                    let b = layout.builder, p = layout.preview
                    let dockTop = size.height - 14 - dockHeight

                    if width - 24 < 680 || w * 2 <= min(screen, 2880) { precondition(layout.usesDrawer, "half-screen window lost its drawer") }
                    if w * 100 > min(screen * 55, 144000), width - 24 >= 680, size.height - 22 <= (width - 24) * 1.3 {
                        precondition(!layout.usesDrawer, "wide window lost its split")
                    }
                    if let first {
                        precondition(first.usesDrawer == layout.usesDrawer && first.builder.width == b.width
                            && first.builder.minY == b.minY && first.preview.width == p.width, "dock height moves the panels")
                    }
                    first = first ?? layout

                    let card = layout.singleColumn ? b.width - 32 : (b.width - 44) / 2
                    precondition(card - 28 >= 2 * 96 + 7)
                    precondition(p.minX >= 12 && p.maxX <= width - 12 + 0.001)
                    sizes += 1
                    if layout.usesDrawer {
                        drawerSizes += 1
                        precondition(b.minX == 0 && b.width == width && b.maxY == size.height)
                        precondition(abs(p.maxY - b.minY - layout.covered) < 0.001)
                        minIngredients = min(minIngredients, dockTop - b.minY)
                    } else {
                        precondition(b.width >= 340 && b.height >= 290)
                        precondition(b.maxX <= p.minX && max(b.maxY, p.maxY) <= dockTop - 12 + 0.001)
                    }

                    for depth in 0...7 {
                        for actions in [true, false] {
                            let r = FrameworkBuildScreenLayout.paper(size: p.size, depth: depth, hasActions: actions, covered: layout.covered)
                            precondition(r.width + r.overhang <= p.width && r.height + r.actions + r.drop <= p.height)
                            let visible = layout.usesDrawer ? r.height + 6 - layout.covered : r.height
                            for d in 0...depth {
                                let scale = FrameworkBuildScreenLayout.sheetScale(depth: d)
                                let angle = FrameworkBuildScreenLayout.sheetAngle(depth: d, step: r.step) * .pi / 180
                                for x in [r.width / 2, r.width / 2 - scale * r.width] {
                                    for y in [r.height / 2, r.height / 2 - scale * r.height] {
                                        let sx = r.width / 2 + x * cos(angle) - y * sin(angle) - CGFloat(d) * r.step
                                        let sy = r.height / 2 + x * sin(angle) + y * cos(angle) + CGFloat(d) * r.step * 0.4
                                        precondition(sx >= -r.overhang - 6 && sx <= r.width + 6, "sheet leaves the preview sideways")
                                        precondition(sy >= -r.actions - 6, "sheet leaves the top")
                                        if layout.usesDrawer {
                                            precondition(p.minY + r.actions + 6 + sy < size.height, "sheet shows below the drawer")
                                            if y > 0 { precondition(sy > visible + 14, "sheet bottom shows above the drawer") }
                                        } else {
                                            precondition(sy <= r.height + r.drop + 6, "sheet reaches the dock")
                                        }
                                    }
                                }
                            }
                            if layout.usesDrawer {
                                minDrawer = CGSize(width: min(minDrawer.width, r.width), height: min(minDrawer.height, visible))
                            } else {
                                maxBlank = max(maxBlank, 1 - (r.height + r.actions + r.drop) / p.height)
                                minWide = CGSize(width: min(minWide.width, r.width), height: min(minWide.height, r.height))
                            }
                            cases += 1
                        }
                    }
                }
            }
        }
    }
}
print("Panels", cases, "tags", tagCases, "drawer", drawerSizes, "of", sizes)
print("minimum wide paper", minWide, "drawer paper above the fold", minDrawer, "ingredients above the dock", minIngredients, "largest blank share", maxBlank)
precondition(minWide.width >= 288 && minWide.height >= 150)
precondition(minDrawer.width >= 300 && minDrawer.height >= 150 && minIngredients >= 120)
precondition(maxBlank < 0.4)

var selections = RecipeSelections()
for category in IngredientCategory.allCases {
    for index in 0..<category.maxSelectionCount {
        if selections.isAtTotalCap { break }
        selections.toggle("item \(index)", in: category)
    }
}
precondition(selections.totalSelectionCount == 14)
let full = selections
selections.toggle("extra", in: .spices)
precondition(selections == full)
selections.toggle(base: "extra", variant: "fresh", in: .spices)
precondition(selections == full)
precondition(!selections.addCustomItem("extra", in: .spices))
selections.toggle(base: "item 0", variant: "fresh", in: .protein)
precondition(selections != full && selections.totalSelectionCount == 14)
selections.toggle("item 0", in: .protein)
precondition(selections.totalSelectionCount == 13)
SWIFT
} | swift -
