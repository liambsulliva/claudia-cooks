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
    let space = IngredientGraphPhysics.space(in: viewport.visible.size)
    return CGRect(
        origin: viewport.canvasPoint(for: space.origin),
        size: CGSize(width: space.width * viewport.scale, height: space.height * viewport.scale)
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
    return space.width < visible.width
        ? visible.insetBy(dx: -slack, dy: -slack).contains(space)
        : space.insetBy(dx: -slack, dy: -slack).contains(visible)
}

//* every circle is in view once the view fits the graph, clear of the filters
func fits(_ physics: IngredientGraphPhysics, _ visible: CGRect) -> Bool {
    var viewport = IngredientGraphViewport(visible: visible)
    viewport.fit(physics.bounds)
    let top = IngredientGraphPhysics.headerHeight + IngredientGraphPhysics.headerFade
    let clear = CGRect(x: visible.minX, y: visible.minY + top, width: visible.width, height: visible.height - top)
    return allInside(physics, viewport, clear)
}

func allInside(_ physics: IngredientGraphPhysics, _ viewport: IngredientGraphViewport, _ area: CGRect) -> Bool {
    let visible = area.insetBy(dx: -slack, dy: -slack)
    return physics.positions.allSatisfy { visible.contains(circle($0.key, at: $0.value, viewport)) }
}

func positions(_ size: CGSize) -> [String: CGPoint] {
    var physics = IngredientGraphPhysics(graph: graph, size: size, seed: 42)
    physics.settle()
    return physics.positions
}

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
    let room = IngredientGraphPhysics.space(in: visible.size).insetBy(dx: -slack, dy: -slack)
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
                        precondition(circle(id, at: point, viewport).minY >= visible.minY + IngredientGraphPhysics.headerHeight - slack, "a drag puts a node under the filters")
                        dragCases += 1
                    }
                }
            }
        }
    }
}

// the edges of the space stay far from the nodes, and the graph moves out from under a sidebar that opens over them
var settleSteps = 0
var uncovered = 0
let closed = visibleArea(sidebar: 0)
var offCenter: CGFloat = 0, tightest = CGFloat.infinity, unsettled = 0, unfit = 0
for sidebar in sidebars.dropFirst() { for seed in UInt64(1)...30 {
    var physics = IngredientGraphPhysics(graph: graph, size: closed.size, seed: seed)
    let wide = IngredientGraphViewport(visible: closed)
    let dragged = graph.nodes[0].id
    let target = wide.dragPoint(for: CGPoint(x: -50, y: canvas.height / 2), radius: radii[dragged]!)
    physics.hold(dragged, at: target)
    for step in 0..<360 {
        if step == 60 { physics.release() }
        physics.step(deltaTime: 1 / 60)
        let space = IngredientGraphPhysics.space(in: closed.size), bounds = physics.bounds
        tightest = min(tightest, (bounds.minX - space.minX) / closed.width, (space.maxX - bounds.maxX) / closed.width,
                       (bounds.minY - space.minY) / closed.height, (space.maxY - bounds.maxY) / closed.height)
        precondition(step >= 60 || physics.position(of: dragged) == target, "a dragged node left the pointer")
        settleSteps += 1
    }
    if !physics.isSettled { unsettled += 1 }
    if !fits(physics, closed) { unfit += 1 }

    // the sidebar can open right after a node was let go at the left edge
    physics.hold(dragged, at: target)
    physics.release()
    let open = visibleArea(sidebar: sidebar)
    let narrow = IngredientGraphViewport(visible: open)
    uncovered += physics.positions.filter { circle($0.key, at: $0.value, wide).minX < sidebar }.count
    physics.shift(by: narrow.positionShift(from: closed))
    physics = IngredientGraphPhysics(graph: graph, size: open.size, keeping: physics)
    for step in 0..<360 {
        physics.step(deltaTime: 1 / 60)
        settleSteps += 1
    }
    let area = IngredientGraphPhysics.area(in: open.size), points = physics.positions.values
    let middle = CGPoint(x: points.map(\.x).reduce(0, +) / CGFloat(points.count), y: points.map(\.y).reduce(0, +) / CGFloat(points.count))
    offCenter = max(offCenter, hypot(middle.x - area.midX, middle.y - area.midY))
    if !fits(physics, open) { unfit += 1 }
    if !physics.isSettled { unsettled += 1 }
} }
print("after a sidebar opens: middle off by", offCenter, "closest to an edge", tightest, "unsettled", unsettled, "left out of the view", unfit)
guard offCenter < 40, tightest > 0.15, unsettled == 0, unfit == 0 else { print("FAIL the graph's place after a sidebar opens"); exit(1) }
// focusing a node brings it inside the visible area, centers interior points, and never breaks the viewport bounds
var focusCases = 0
for sidebar in sidebars {
    let visible = visibleArea(sidebar: sidebar)
    let layout = positions(visible.size)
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
// following a focused node while spreading keeps it on the focus target at every frame and matches settled focus
var followCases = 0
let followVisible = visibleArea(sidebar: 248)
for s in 1...UInt64(10) {
    let seedValue = s &* 2654435761
    var spreading = IngredientGraphPhysics(graph: graph, size: followVisible.size, seed: seedValue)
    var settled = IngredientGraphPhysics(graph: graph, size: followVisible.size, seed: seedValue)
    settled.settle()
    let targetID = graph.nodes[Int(s) % graph.nodes.count].id
    var followed = IngredientGraphViewport(visible: followVisible)
    followed.focus(on: spreading.position(of: targetID)!, minimumScale: 1.25 / spreading.scale)
    while !spreading.isSettled {
        spreading.step(deltaTime: 1 / 60)
        let point = spreading.position(of: targetID)!
        followed.focus(on: point, minimumScale: 1.25 / spreading.scale)
        precondition(holds(followed), "following broke the viewport bounds")
        var fresh = IngredientGraphViewport(visible: followVisible)
        fresh.focus(on: point, minimumScale: 1.25 / spreading.scale)
        let actual = followed.canvasPoint(for: point)
        let expected = fresh.canvasPoint(for: point)
        precondition(hypot(actual.x - expected.x, actual.y - expected.y) < slack, "following drifted off the focused node")
    }
    var settledViewport = IngredientGraphViewport(visible: followVisible)
    let settledPoint = settled.position(of: targetID)!
    settledViewport.focus(on: settledPoint, minimumScale: 1.25 / settled.scale)
    let finalActual = followed.canvasPoint(for: spreading.position(of: targetID)!)
    let finalExpected = settledViewport.canvasPoint(for: settledPoint)
    precondition(hypot(finalActual.x - finalExpected.x, finalActual.y - finalExpected.y) < 0.5, "followed node did not match settled focus")
    followCases += 1
}
precondition(uncovered >= sidebars.count - 1, "no node started under the sidebar, so the check proves nothing")
print("graph bounds", "pans and zooms", panCases, "drags", dragCases, "focus", focusCases, "follow", followCases, "physics steps", settleSteps, "nodes moved out", uncovered)
SWIFT
swiftc -O -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/") \
    Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/IngredientGraphPhysics.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Services/IngredientGraphBuilder.swift "$out/main.swift" -o "$out/test"
"$out/test"
