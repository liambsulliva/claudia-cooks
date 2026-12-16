#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation

let pantry = [
    "chicken breast", "jasmine rice", "broccoli", "garlic cloves", "salmon fillets", "lemon", "olive oil",
    "carrots", "teriyaki sauce", "tofu", "spinach", "ginger", "soy sauce", "eggs", "black beans", "avocado",
    "lime", "cilantro", "onion", "tomato", "basil", "butter"
]
let recipes = (0..<10).map { index in
    SavedRecipe(
        id: UUID(), title: "Recipe \(index)", framework: .bowls, createdAt: .now, updatedAt: .now,
        fileName: "recipe-\(index).md", isBlank: false, selections: StoredRecipeSelections(),
        ingredientEntries: (0..<6).map { GeneratedIngredient(name: pantry[(index * 5 + $0 * 3) % pantry.count]) }
    )
}
let graph = MainActor.assumeIsolated { IngredientGraphBuilder.build(recipes: recipes) }
precondition(graph.nodes.count >= 12 && !graph.edges.isEmpty)
let radii = Dictionary(uniqueKeysWithValues: graph.nodes.map { ($0.id, graph.radius(for: $0)) })

let canvas = CGSize(width: 1280, height: 800)
let toolbar: CGFloat = 52
let sidebars: [CGFloat] = [0, 215, 248, 300]
let scales: [CGFloat] = [0.45, 0.7, 1, 1.6, 3.2]
let slack: CGFloat = 0.001

func visibleArea(sidebar: CGFloat) -> CGRect {
    CGRect(x: sidebar, y: toolbar, width: canvas.width - sidebar, height: canvas.height - toolbar)
}

func nodeSpace(_ viewport: IngredientGraphViewport) -> CGRect {
    CGRect(
        origin: viewport.canvasPoint(for: .zero),
        size: CGSize(width: viewport.visible.width * viewport.scale, height: viewport.visible.height * viewport.scale)
    )
}

func circle(_ id: String, at point: CGPoint, _ viewport: IngredientGraphViewport) -> CGRect {
    let center = viewport.canvasPoint(for: point)
    let reach = radii[id]! * viewport.scale
    return CGRect(x: center.x - reach, y: center.y - reach, width: reach * 2, height: reach * 2)
}

func holds(_ viewport: IngredientGraphViewport) -> Bool {
    let space = nodeSpace(viewport)
    let visible = viewport.visible
    guard IngredientGraphViewport.scaleRange.contains(viewport.scale) else { return false }
    return viewport.scale <= 1
        ? visible.insetBy(dx: -slack, dy: -slack).contains(space)
        : space.insetBy(dx: -slack, dy: -slack).contains(visible)
}

struct Physics {
    var positions: [String: CGPoint]
    var homes: [String: CGPoint]
    var velocities: [String: CGVector] = [:]
    var isSettled = false

    mutating func step(drag: IngredientGraphPhysics.DragTarget? = nil) {
        let next = IngredientGraphPhysics.step(
            positions: positions, velocities: velocities, homes: homes, dragTarget: drag, deltaTime: 1 / 60
        )
        positions = next.positions
        velocities = next.velocities
        isSettled = next.isSettled
    }

    func allInside(_ viewport: IngredientGraphViewport) -> Bool {
        let visible = viewport.visible.insetBy(dx: -slack, dy: -slack)
        return positions.allSatisfy { visible.contains(circle($0.key, at: $0.value, viewport)) }
    }
}

// the same ingredients always draw the same picture, with room for every circle and the name under it
var layouts = 0
for count in [1, 2, 3, 7, 12, 30, 61, 140] {
    let names = (0..<count).map { "food \($0)" }
    let groups = [0, 1, 2, 3].map { group in names.enumerated().filter { $0.offset % 4 == group }.map(\.element) }
    for size in [CGSize(width: 704, height: 560), CGSize(width: 980, height: 748), CGSize(width: 1280, height: 748), CGSize(width: 2300, height: 1200)] {
        let layout = IngredientGraphLayout(groups: groups, center: names[0], size: size)
        precondition(layout == IngredientGraphLayout(groups: groups, center: names[0], size: size))
        precondition(Set(layout.positions.keys) == Set(names) && layout.scale > 0 && layout.scale <= 1)
        let cells = names.map { name -> CGRect in
            let point = layout.positions[name]!
            let reach = 36 * layout.scale
            return CGRect(
                x: point.x - 50 * layout.scale, y: point.y - reach, width: 100 * layout.scale, height: reach * 2 + 18 * layout.scale
            )
        }
        for (index, cell) in cells.enumerated() {
            precondition(
                cell.minX >= 0 && cell.maxX <= size.width && cell.minY >= 70 && cell.maxY <= size.height,
                "\(names[index]) of \(count) leaves a \(size) canvas"
            )
            precondition(!cells[(index + 1)...].contains { $0.intersects(cell) }, "two of \(count) ingredients overlap")
        }
        layouts += 1
    }
}
let shuffled = MainActor.assumeIsolated { IngredientGraphBuilder.build(recipes: recipes.reversed()) }
let room = CGSize(width: 980, height: 748)
precondition(shuffled.positions(in: room) == graph.positions(in: room), "the order of the recipes moves the nodes")

// panning and zooming keep the node space inside the visible area, or covering it when zoomed in
var panCases = 0
var seed: UInt64 = 42
func random(_ range: ClosedRange<CGFloat>) -> CGFloat {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return range.lowerBound + CGFloat(seed >> 33) / CGFloat(1 << 31) * (range.upperBound - range.lowerBound)
}
for sidebar in sidebars {
    let visible = visibleArea(sidebar: sidebar)
    for scale in scales {
        for x in stride(from: CGFloat(-5000), through: 5000, by: 1250) {
            for y in stride(from: CGFloat(-5000), through: 5000, by: 1250) {
                let viewport = IngredientGraphViewport(visible: visible, scale: scale, offset: CGSize(width: x, height: y))
                precondition(holds(viewport), "a pan leaves the node space outside the visible area")
                precondition(IngredientGraphViewport(visible: visible, scale: scale, offset: viewport.offset) == viewport)
                panCases += 1
            }
        }
    }
    var viewport = IngredientGraphViewport(visible: visible)
    for _ in 0..<4000 {
        // anchors land under the sidebar and toolbar too
        let anchor = CGPoint(x: random(0...canvas.width), y: random(0...canvas.height))
        if random(0...1) < 0.5 {
            viewport.zoom(by: random(0.5...1.9), at: anchor)
        } else {
            viewport.pan(to: CGSize(width: random(-4000...4000), height: random(-4000...4000)))
        }
        precondition(holds(viewport), "a zoom or pan leaves the node space outside the visible area")
        panCases += 1
    }
}
precondition(IngredientGraphViewport(visible: visibleArea(sidebar: 248), scale: 9).scale == 3.2)
precondition(IngredientGraphViewport(visible: visibleArea(sidebar: 248), scale: 0.1).scale == 0.45)

// a zoom keeps the point under the pointer still unless the pan limit stops it
var anchored = IngredientGraphViewport(visible: visibleArea(sidebar: 248), scale: 1.5, offset: CGSize(width: -200, height: -150))
let pointer = CGPoint(x: 700, y: 400)
let under = anchored.graphPoint(for: pointer)
anchored.zoom(by: 1.2, at: pointer)
let moved = anchored.canvasPoint(for: under)
precondition(abs(moved.x - pointer.x) < slack && abs(moved.y - pointer.y) < slack)

// a drag never puts a node under the sidebar or toolbar, or outside the node space
var dragCases = 0
for sidebar in sidebars {
    let visible = visibleArea(sidebar: sidebar)
    let room = CGRect(origin: .zero, size: visible.size).insetBy(dx: -slack, dy: -slack)
    for scale in scales {
        for offset in [CGSize.zero, CGSize(width: -9000, height: -9000), CGSize(width: 9000, height: 9000)] {
            let viewport = IngredientGraphViewport(visible: visible, scale: scale, offset: offset)
            for x in stride(from: CGFloat(-200), through: canvas.width + 200, by: 74) {
                for y in stride(from: CGFloat(-200), through: canvas.height + 200, by: 77) {
                    for (id, radius) in radii.prefix(3) {
                        let point = viewport.dragPoint(for: CGPoint(x: x, y: y), radius: radius)
                        precondition(room.contains(CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)))
                        precondition(
                            visible.insetBy(dx: -slack, dy: -slack).contains(circle(id, at: point, viewport)),
                            "a drag puts a node outside the visible area"
                        )
                        dragCases += 1
                    }
                }
            }
        }
    }
}

// nodes settle inside the visible area, and move out from under a sidebar that opens over them
var settleSteps = 0
var uncovered = 0
let closed = visibleArea(sidebar: 0)
for sidebar in sidebars.dropFirst() {
    let homes = graph.positions(in: closed.size)
    var physics = Physics(positions: homes, homes: homes)
    let wide = IngredientGraphViewport(visible: closed)
    let dragged = graph.nodes[0].id
    let target = IngredientGraphPhysics.DragTarget(
        nodeID: dragged,
        point: wide.dragPoint(for: CGPoint(x: -50, y: canvas.height / 2), radius: radii[dragged]!)
    )
    for step in 0..<180 {
        physics.step(drag: step < 60 ? target : nil)
        precondition(physics.allInside(wide), "a node leaves the visible area with the sidebar closed")
        precondition(step >= 60 || physics.positions[dragged] == target.point, "a dragged node left the pointer")
        settleSteps += 1
    }
    precondition(physics.isSettled && physics.positions == homes, "a node did not return to its place")

    // the sidebar can open right after a node was let go at the left edge
    physics.positions[dragged] = target.point
    let open = visibleArea(sidebar: sidebar)
    let narrow = IngredientGraphViewport(visible: open)
    uncovered += physics.positions.filter { circle($0.key, at: $0.value, wide).minX < sidebar }.count
    let shift = narrow.positionShift(from: closed)
    physics.positions = physics.positions.mapValues { CGPoint(x: $0.x + shift.dx, y: $0.y + shift.dy) }
    physics.homes = graph.positions(in: open.size)
    for step in 0..<240 {
        physics.step()
        guard step >= 120 else { continue }
        precondition(physics.allInside(narrow), "a node stays under the sidebar after it opens")
        for scale in scales where scale <= 1 {
            for offset in [CGSize(width: -9000, height: -9000), CGSize(width: 9000, height: 9000)] {
                let viewport = IngredientGraphViewport(visible: open, scale: scale, offset: offset)
                precondition(physics.allInside(viewport), "a pan or zoom hides a node under the sidebar")
            }
        }
        settleSteps += 1
    }
    precondition(physics.isSettled && physics.positions == physics.homes)
}
// focusing a node brings it inside the visible area, centers interior points, and never breaks the viewport bounds
var focusCases = 0
for sidebar in sidebars {
    let visible = visibleArea(sidebar: sidebar)
    let layout = graph.positions(in: visible.size)
    let middle = CGPoint(x: visible.width / 2, y: visible.height / 2)

    var fromDefault = IngredientGraphViewport(visible: visible, scale: 1)
    fromDefault.focus(on: middle, minimumScale: 1.25)
    precondition(holds(fromDefault) && abs(fromDefault.scale - 1.25) < slack)
    let centered = fromDefault.canvasPoint(for: middle)
    precondition(abs(centered.x - visible.midX) < slack && abs(centered.y - visible.midY) < slack)

    var fromZoomedOut = IngredientGraphViewport(visible: visible, scale: 0.6)
    fromZoomedOut.focus(on: middle, minimumScale: 1.25)
    precondition(holds(fromZoomedOut) && abs(fromZoomedOut.scale - 1.25) < slack)

    for (id, point) in layout {
        for scale in scales {
            var viewport = IngredientGraphViewport(visible: visible, scale: scale, offset: CGSize(width: -9000, height: -9000))
            viewport.focus(on: point, minimumScale: 1.25)
            precondition(holds(viewport), "focus broke the viewport bounds")
            precondition(viewport.scale >= max(scale, 1.25) - slack, "focus shrank the zoom")
            precondition(
                visible.insetBy(dx: -slack, dy: -slack).contains(circle(id, at: point, viewport)),
                "focus left the node outside the visible area"
            )
            focusCases += 1
        }
    }
}
precondition(uncovered >= sidebars.count - 1, "no node started under the sidebar, so the check proves nothing")
print("graph bounds: layouts", layouts, "pans and zooms", panCases, "drags", dragCases, "focus", focusCases, "physics steps", settleSteps, "nodes moved out", uncovered)
SWIFT
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/") \
    Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/IngredientGraphPhysics.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Services/IngredientGraphBuilder.swift "$out/main.swift" -o "$out/test"
"$out/test"
