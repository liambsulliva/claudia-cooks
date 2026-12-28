#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
{
    cat Views/FrameworkBuildScreenLayout.swift Views/IngredientTagRows.swift
    cat Models/IngredientCategory.swift
    cat Models/IngredientCatalog.swift Models/IngredientCatalogStore.swift Models/IngredientVariantCatalog.swift
    cat Models/RecipeSelections.swift Models/StoredRecipeSelections.swift
    cat <<'SWIFT'

var cases = 0
var tagCases = 0
var minPaper = CGSize(width: 999, height: 999)
var minPlainWidth: CGFloat = 999
var maxBlank: CGFloat = 0
var sizes = 0
for w in stride(from: 780, through: 2580, by: 50) {
    // the sidebar closes below its collapse width, so it never squeezes the editor
    for sidebar in [0, 215, 248, 300] where sidebar == 0 || CGFloat(w) >= FrameworkBuildScreenLayout.sidebarAutoCollapseWidth {
        let width = CGFloat(w - sidebar - (sidebar > 0 ? 1 : 0))
        precondition(width >= FrameworkBuildScreenLayout.minimumEditorWidth, "editor is narrower than its minimum")
        for count in 1...14 {
            // the icon and its gap add 14 points to every tag
            for base in [69, 104, 274] {
                let labels = (0..<count).map { CGFloat(base + ($0 * 31) % 55) }
                let ideal = IngredientTagRows(widths: labels, limit: nil)
                let limit = min(width - 78, max(430, ideal.width))
                let tags = IngredientTagRows(widths: labels, limit: limit)
                precondition(tags.rows.count <= 2 && tags.rows.flatMap { Array($0) } == Array(labels.indices))
                for row in tags.rows {
                    precondition(tags.widths[row].reduce(0,+) + CGFloat(row.count-1)*6 <= limit + 0.001)
                }
                precondition(tags.widths.allSatisfy { $0 >= 62 })
                tagCases += 1
            }
        }
        for h in stride(from: 620, through: 1620, by: 50) {
            let size = CGSize(width: width, height: CGFloat(h - 64))
            let isTall = size.height - 22 > (width - 24) * 1.3
            var first: FrameworkBuildScreenLayout?
            // queued prompts add to the dock until it reaches its limit, then they scroll
            let limit = FrameworkBuildScreenLayout.dockHeightLimit(editorHeight: size.height)
            for (base, rows) in [96, 130, 158, 215].flatMap({ base in [0, 2, 5].map { (CGFloat(base), $0) } }) {
                let queue = FrameworkBuildScreenLayout.queueHeight(rows: rows, dockHeight: base, limit: limit)
                precondition(rows == 0 ? queue == 0 : queue >= 36 && queue <= CGFloat(rows) * 28 + 8)
                let dock = base + queue
                let layout = FrameworkBuildScreenLayout(size: size, dockHeight: dock)
                let b = layout.builder, p = layout.preview
                let dockTop = size.height - 14 - dock
                precondition(p.height >= 260 || queue == 36, "queued prompts squeeze the paper")

                if let first {
                    precondition(first.builder == b && first.preview.width == p.width, "dock height moves the panels")
                }
                first = first ?? layout

                let card = layout.singleColumn ? b.width - 32 : (b.width - 44) / 2
                precondition(card - 28 >= 2 * 96 + 7)
                precondition(p.minX >= 12 && p.maxX <= width - 12 + 0.001)
                precondition(b.width >= 340 && b.height >= 290, "builder is too small")
                precondition(p.width >= 300, "paper column is too narrow")
                let tuck = FrameworkBuildScreenLayout.paperDockOverlap
                precondition(b.maxX <= p.minX && abs(p.maxY - dockTop - tuck) < 0.001, "paper doesn't tuck under the dock")
                precondition(tuck < CGFloat(dock) && p.height == size.height - 34 - CGFloat(dock))
                precondition(b.maxY == size.height, "builder stops short of the window's bottom edge")
                let clearance = FrameworkBuildScreenLayout.builderBottomClearance(dockHeight: dock)
                precondition(b.maxY - clearance <= dockTop - 12 + 0.001, "the last card can't scroll clear of the dock and its queue")
                sizes += 1

                for depth in 0...7 {
                    for actions in [true, false] {
                        let r = FrameworkBuildScreenLayout.paper(size: p.size, depth: depth, hasActions: actions)
                        precondition(r.width + r.overhang <= p.width && r.height + r.actions + r.drop <= p.height)
                        precondition(abs(r.width / r.height - 8.5 / 11.0) < 0.0001, "the sheet isn't 8.5 by 11")
                        // the sheet stops growing only where it meets the column's side or its bottom
                        let spare = CGSize(width: p.width - r.overhang - 12 - r.width, height: p.height - r.actions - r.drop - 12 - r.height)
                        precondition(min(spare.width, spare.height) < 0.001, "the sheet is smaller than its column allows")
                        if rows == 0 { minPlainWidth = min(minPlainWidth, r.width) }
                        for d in 0...depth {
                            let scale = FrameworkBuildScreenLayout.sheetScale(depth: d)
                            let angle = FrameworkBuildScreenLayout.sheetAngle(depth: d, step: r.step) * .pi / 180
                            for x in [r.width / 2, r.width / 2 - scale * r.width] {
                                for y in [r.height / 2, r.height / 2 - scale * r.height] {
                                    let sx = r.width / 2 + x * cos(angle) - y * sin(angle) - CGFloat(d) * r.step
                                    let sy = r.height / 2 + x * sin(angle) + y * cos(angle) + CGFloat(d) * r.step * 0.4
                                    precondition(sx >= -r.overhang - 6 && sx <= r.width + 6, "sheet leaves the preview sideways")
                                    precondition(sy >= -r.actions - 6, "sheet leaves the top")
                                    precondition(sy <= r.height + r.drop + 6, "sheet leaves the bottom")
                                }
                            }
                        }
                        // a window much taller than it is wide leaves room under the paper
                        if !isTall { maxBlank = max(maxBlank, 1 - (r.height + r.actions + r.drop) / p.height) }
                        minPaper = CGSize(width: min(minPaper.width, r.width), height: min(minPaper.height, r.height))
                        cases += 1
                    }
                }
            }
        }
    }
}
print("Panels", cases, "tags", tagCases, "sizes", sizes)
print("minimum paper", minPaper, "without queued prompts", minPlainWidth, "largest blank share", maxBlank)
// queued prompts over a tall dock in the smallest window leave the least room
precondition(minPaper.width >= 150 && minPlainWidth >= 185)
precondition(maxBlank < 0.5)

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
