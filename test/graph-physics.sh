#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation
import SwiftUI

var failures = 0
func expect(_ holds: Bool, _ message: String = "check failed", line: Int = #line) {
    guard !holds else { return }
    print("FAIL line \(line): \(message)")
    failures += 1
}


let foods = ["Chicken", "Rice", "Broccoli", "Garlic", "Salmon", "Lemon", "Olive oil", "Carrots",
             "Tofu", "Spinach", "Ginger", "Soy sauce", "Eggs", "Black beans", "Avocado", "Lime",
             "Cilantro", "Onion", "Tomato", "Basil", "Butter", "Pasta", "Mushrooms", "Parmesan"]
func library(_ count: Int) -> IngredientGraphData {
    let nodes = (0..<count).map { index in
        let name = index < foods.count ? foods[index] : "Ingredient \(index)"
        return IngredientGraphNode(id: name, name: name, amount: nil,
            category: RecipeMarkdownIngredientsParser.catalogCategory(for: name),
            occurrenceCount: index.isMultiple(of: 8) ? 5 : index % 3 + 1)
    }
    var edges: [IngredientGraphEdge] = []
    for i in nodes.indices.dropFirst() {
        let hub = i - i % 8
        var targets = Set([i - 1, i == hub ? hub - 8 : hub])
        if i > hub + 2 { targets.insert(i - 2) }
        for j in targets.sorted() {
            edges.append(IngredientGraphEdge(id: "\(i)-\(j)", sourceID: nodes[j].id, targetID: nodes[i].id, recipeCount: j == hub ? 2 : 1))
        }
    }
    return IngredientGraphData(nodes: nodes, edges: edges)
}

func gap(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
let size = CGSize(width: 980, height: 748)
func rest(_ physics: inout IngredientGraphPhysics, rate: CGFloat = 60) {
    for _ in 0..<Int(rate * 5) {
        if physics.isSettled { break }
        physics.step(deltaTime: 1 / rate)
    }
    expect(physics.isSettled, "still moving")
    let final = physics.positions
    physics.step(deltaTime: 1 / 60)
    expect(physics.positions == final)
}

var smallestFit: CGFloat = 1, spill: CGFloat = 0, roomLeft = CGFloat.infinity
func check(_ p: IngredientGraphPhysics, _ graph: IngredientGraphData, _ canvas: CGSize, _ seed: UInt64) {
    let s = p.scale
    // the graph stays far from the edges of its space, and fits the view it opens in
    if !graph.nodes.isEmpty {
        let space = IngredientGraphPhysics.space(in: canvas), bounds = p.bounds
        let left = min(bounds.minX - space.minX, space.maxX - bounds.maxX) / canvas.width
        roomLeft = min(roomLeft, left, min(bounds.minY - space.minY, space.maxY - bounds.maxY) / canvas.height)
        var view = IngredientGraphViewport(visible: CGRect(origin: .zero, size: canvas))
        view.fit(bounds)
        smallestFit = min(smallestFit, view.scale)
        let shown = CGRect(origin: view.canvasPoint(for: bounds.origin), size: CGSize(width: bounds.width * view.scale, height: bounds.height * view.scale))
        expect(IngredientGraphPhysics.area(in: canvas).insetBy(dx: -0.01, dy: -0.01).contains(shown), "outside the view \(seed), \(shown)")
        spill = max(spill, -bounds.minX, bounds.maxX - canvas.width, -bounds.minY, bounds.maxY - canvas.height)
    }
    let points = graph.nodes.map { p.position(of: $0.id)! }
    let frames = graph.nodes.enumerated().map { i, node in
        let r = graph.radius(for: node) * s
        return CGRect(x: points[i].x - 50*s, y: points[i].y - r, width: 100*s, height: 2*r + 19*s)
    }
    var total: CGFloat = 0
    for i in points.indices {
        let rect = frames[i]
        var aligned = 0
        for j in (i + 1)..<points.count {
            let d = gap(points[i], points[j])
            total += d
            if abs(points[i].y - points[j].y) < s { aligned += 1 }
            if rect.intersects(frames[j]) {
                let dx = max(0, abs(points[i].x - points[j].x) - 50*s)
                let dy = max(0, abs(points[i].y - points[j].y) - (max(rect.height, frames[j].height) + 19*s)/2)
                let r = (max(rect.height, frames[j].height) - 19*s)/2
                expect(d > 2*r && hypot(dx, dy) > r && (abs(rect.maxY - frames[j].maxY) > 19*s || abs(points[i].x - points[j].x) > 100*s), "overlap \(seed), \(i), \(j), \(points.count), \(d/s)")
            }
        }
        expect(aligned < max(3, points.count / 12), "row at \(seed), \(points.count) nodes, \(aligned)")
    }
    if points.count >= 24 {
        let linked = graph.edges.reduce(CGFloat.zero) { $0 + gap(p.position(of: $1.sourceID)!, p.position(of: $1.targetID)!) }
        let pairs = points.count * (points.count - 1) / 2
        expect(linked / CGFloat(graph.edges.count) < (total - linked) / CGFloat(pairs - graph.edges.count), "links too long at \(seed) with \(points.count) nodes")
    }
}

let graph = library(24)
let rendering = ProcessInfo.processInfo.environment["GRAPH_SHOTS"] != nil
if rendering { _ = NSApplication.shared }
let images = rendering ? Set(foods.map(IngredientIcon.name)).compactMap { asset -> NSImage? in
    let image = NSImage(contentsOfFile: "Assets.xcassets/FoodIcons/\(asset).imageset/\(asset).svg")
    image?.setName(asset)
    return image
} : []
var singleLinks: CGFloat = 0, sharedLinks: CGFloat = 0
var snapshots: [[String: CGPoint]] = []
for seed in UInt64(1)...32 {
    var p = IngredientGraphPhysics(graph: graph, size: size, seed: seed)
    let start = p.positions
    rest(&p)
    check(p, graph, size, seed)
    expect(p.positions != start && !snapshots.contains(p.positions))
    snapshots.append(p.positions)
    for edge in graph.edges {
        let distance = gap(p.position(of: edge.sourceID)!, p.position(of: edge.targetID)!)
        if edge.recipeCount == 1 { singleLinks += distance } else { sharedLinks += distance }
    }
    if rendering && seed <= 3 { render(p, graph, size, "seed-\(seed)") }
    var repeatRun = IngredientGraphPhysics(graph: graph, size: size, seed: seed)
    rest(&repeatRun)
    expect(repeatRun.positions == p.positions, "seed did not repeat")
    let original = p.positions
    let id = foods[2]
    let origin = original[id]!
    let target = CGPoint(x: origin.x < size.width/2 ? 765 : 215, y: 360)
    for step in 1...45 {
        let t = CGFloat(step) / 45
        let point = CGPoint(x: origin.x + (target.x - origin.x)*t, y: origin.y + (target.y - origin.y)*t)
        p.hold(id, at: point)
        p.step(deltaTime: 1/60)
        expect(p.position(of: id) == point)
        if rendering && seed == 1 && [22,45].contains(step) { render(p, graph, size, "drag-\(step)", id) }
    }
    let linked = graph.edges.filter { $0.sourceID == id || $0.targetID == id }.map { $0.sourceID == id ? $0.targetID : $0.sourceID }
    expect(linked.map { gap(original[$0]!, p.position(of: $0)!) }.max()! > 8, "the linked nodes stayed put")
    p.release()
    for _ in 0..<15 { p.step(deltaTime: 1/60) }
    if rendering && seed == 1 { render(p, graph, size, "release") }
    rest(&p)
    if rendering && seed == 1 { render(p, graph, size, "rest") }
    expect(gap(origin, p.position(of: id)!) > 35, "returned at \(seed)")
    check(p, graph, size, seed)
    let resized = CGSize(width: 704, height: 560)
    var kept = IngredientGraphPhysics(graph: library(25), size: resized, keeping: p)
    expect(original.keys.allSatisfy { kept.position(of: $0) == p.position(of: $0) })
    kept.settle()
    check(kept, library(25), resized, seed)
}

func pair() -> (IngredientGraphData, IngredientGraphPhysics) {
    let nodes = ["Rice", "Tofu"].map { IngredientGraphNode(id: $0, name: $0, amount: nil, category: nil, occurrenceCount: 1) }
    let graph = IngredientGraphData(nodes: nodes, edges: [])
    var p = IngredientGraphPhysics(graph: graph, size: size, seed: 3)
    rest(&p)
    return (graph, p)
}
do {
    var (_, p) = pair()
    let target = p.position(of: "Tofu")!
    let start = CGPoint(x: target.x < size.width / 2 ? target.x + 260 : target.x - 260, y: target.y)
    let zone: CGFloat = 104
    let circles: CGFloat = 44
    var deepest: CGFloat = 0, circleOverlap: CGFloat = 0, jump: CGFloat = 0, turn: CGFloat = 0
    var last = target, lastMove = CGVector.zero
    func track() {
        let now = p.position(of: "Tofu")!
        let move = CGVector(dx: now.x - last.x, dy: now.y - last.y)
        jump = max(jump, hypot(move.dx, move.dy))
        turn = max(turn, hypot(move.dx - lastMove.dx, move.dy - lastMove.dy))
        (last, lastMove) = (now, move)
        let d = gap(now, p.position(of: "Rice")!)
        deepest = max(deepest, zone - d)
        circleOverlap = max(circleOverlap, circles - d)
    }
    for step in 1...40 {
        let t = CGFloat(step) / 40
        p.hold("Rice", at: CGPoint(x: start.x + (target.x - start.x) * t, y: start.y))
        p.step(deltaTime: 1 / 60)
        track()
    }
    p.release()
    while !p.isSettled { p.step(deltaTime: 1 / 60); track() }
    print("contact: zone sink", deepest, "circle overlap", circleOverlap, "largest move in a frame", jump, "largest change between frames", turn)
    expect(circleOverlap <= 0, "dragged node overlapped its neighbor")
    expect(deepest < 12, "dragged node sank into its neighbor")
    expect(turn < 6, "contact is abrupt")
    expect(hypot(lastMove.dx, lastMove.dy) < 0.5, "stops with a snap")
}

// dragging a dense hub must not squeeze its neighbors' circles or labels together while held
func hubGraph(_ linked: Int, _ extra: Int) -> IngredientGraphData {
    let nodes = (0...(linked + extra)).map { i in
        IngredientGraphNode(id: String(format: "n%03d", i), name: "Ingredient \(i)", amount: nil, category: nil, occurrenceCount: i == 0 ? 6 : i % 5 + 1)
    }
    var edges: [IngredientGraphEdge] = []
    func link(_ a: Int, _ b: Int, _ c: Int) {
        edges.append(IngredientGraphEdge(id: "\(a)-\(b)", sourceID: nodes[a].id, targetID: nodes[b].id, recipeCount: c))
    }
    for i in 1...linked {
        link(0, i, i % 4 + 1)
        if i > 1 { link(i - 1, i, 1) }
        if i > 4 { link(i - 4, i, 1) }
    }
    for i in (linked + 1)..<(linked + extra + 1) {
        link(i - 1, i, 1)
        link(i - linked / 2, i, 1)
    }
    return IngredientGraphData(nodes: nodes, edges: edges)
}

func hubOverlap(_ p: IngredientGraphPhysics, _ g: IngredientGraphData) -> (circle: CGFloat, label: CGFloat) {
    let s = p.scale
    let q = g.nodes.map { p.position(of: $0.id)! }
    let r = g.nodes.map { g.radius(for: $0) * s }
    let labels = q.indices.map { i in CGRect(x: q[i].x - 50 * s, y: q[i].y + r[i] + 5 * s, width: 100 * s, height: 14 * s) }
    var dc: CGFloat = 0, dl: CGFloat = 0
    for i in q.indices {
        for j in (i + 1)..<q.count {
            let oc = (r[i] + r[j] - gap(q[i], q[j])) / s
            if oc > 0 { dc = max(dc, oc) }
            if labels[i].intersects(labels[j]) {
                let inter = labels[i].intersection(labels[j])
                dl = max(dl, min(inter.width, inter.height) / s)
            }
            let cx1 = min(max(q[i].x, labels[j].minX), labels[j].maxX)
            let cy1 = min(max(q[i].y, labels[j].minY), labels[j].maxY)
            dl = max(dl, (r[i] - hypot(q[i].x - cx1, q[i].y - cy1)) / s)
            let cx2 = min(max(q[j].x, labels[i].minX), labels[i].maxX)
            let cy2 = min(max(q[j].y, labels[i].minY), labels[i].maxY)
            dl = max(dl, (r[j] - hypot(q[j].x - cx2, q[j].y - cy2)) / s)
        }
    }
    return (dc, dl)
}

do {
    let hub = hubGraph(26, 24)
    let hubSize = CGSize(width: 1100, height: 800)
    var worstCircle: CGFloat = 0, heldCircle: CGFloat = 0, heldLabel: CGFloat = 0, jitter: CGFloat = 0
    for seed in UInt64(1)...4 {
        var p = IngredientGraphPhysics(graph: hub, size: hubSize, seed: seed)
        p.settle()
        let s = p.scale
        let origin = p.position(of: "n000")!
        var last = p.positions
        for frame in 1...180 {
            let t = CGFloat(frame)
            let at = frame <= 120
                ? CGPoint(x: min(max(origin.x + 260 * sin(t / 19), 90), 1010), y: min(max(origin.y + 180 * sin(t / 13), 140), 700))
                : p.position(of: "n000")!
            p.hold("n000", at: at)
            p.step(deltaTime: 1 / 60)
            let now = p.positions
            if frame > 165 {
                for node in hub.nodes where node.id != "n000" {
                    jitter = max(jitter, gap(now[node.id]!, last[node.id]!) / s)
                }
            }
            last = now
            let overlap = hubOverlap(p, hub)
            worstCircle = max(worstCircle, overlap.circle)
            if frame == 180 {
                heldCircle = max(heldCircle, overlap.circle)
                heldLabel = max(heldLabel, overlap.label)
            }
        }
        p.release()
        rest(&p)
        check(p, hub, hubSize, seed)
    }
    print("hub drag: worst circle", worstCircle, "held circle", heldCircle, "held label", heldLabel, "jitter", jitter)
    expect(worstCircle <= 2.0, "hub drag circles overlapped: \(worstCircle)")
    expect(heldCircle <= 0.1, "held hub circles overlapped: \(heldCircle)")
    expect(heldLabel <= 0.5, "held hub labels overlapped: \(heldLabel)")
    expect(jitter < 4.0, "held hub jittered: \(jitter)")
}
// letting go keeps the spacing the graph had in hand, with no squeeze before it spreads again
do {
    func spacing(_ p: IngredientGraphPhysics, _ g: IngredientGraphData) -> CGFloat {
        let q = g.nodes.map { p.position(of: $0.id)! }
        let nearest = q.indices.map { i in q.indices.filter { $0 != i }.map { gap(q[i], q[$0]) }.min()! }
        return nearest.reduce(0, +) / CGFloat(nearest.count) / p.scale
    }
    var squeeze: CGFloat = 0, worst: CGFloat = 0
    for (g, id) in [(hubGraph(26, 24), "n000"), (hubGraph(26, 24), "n030"), (library(24), foods[2])] {
        for seed in UInt64(1)...6 {
            var p = IngredientGraphPhysics(graph: g, size: CGSize(width: 1100, height: 800), seed: seed)
            p.settle()
            let origin = p.position(of: id)!
            let target = CGPoint(x: origin.x < 550 ? 900 : 200, y: 420)
            for frame in 1...70 {
                let t = min(1, CGFloat(frame) / 40)
                p.hold(id, at: CGPoint(x: origin.x + (target.x - origin.x) * t, y: origin.y + (target.y - origin.y) * t))
                p.step(deltaTime: 1 / 60)
            }
            let held = spacing(p, g)
            p.release()
            var tightest = held
            while !p.isSettled {
                p.step(deltaTime: 1 / 60)
                tightest = min(tightest, spacing(p, g))
                worst = max(worst, hubOverlap(p, g).circle)
            }
            squeeze = max(squeeze, 1 - tightest / min(held, spacing(p, g)))
        }
    }
    print("release: tightest squeeze", squeeze, "circle overlap", worst)
    expect(squeeze < 0.03, "nodes squeezed together after a release: \(squeeze)")
    expect(worst <= 2, "circles overlapped after a release: \(worst)")
}
singleLinks /= CGFloat(graph.edges.filter { $0.recipeCount == 1 }.count * snapshots.count)
sharedLinks /= CGFloat(graph.edges.filter { $0.recipeCount > 1 }.count * snapshots.count)
for count in [80, 320] {
    let p = IngredientGraphPhysics(graph: library(count), size: size, seed: 1)
    print("looking ahead to rest,", count, "nodes", ContinuousClock().measure { _ = p.settled })
    if rendering {
        let wide = CGSize(width: 1212, height: 748), seen = IngredientGraphPhysics(graph: library(count), size: wide, seed: 1).settled
        var view = IngredientGraphViewport(visible: CGRect(origin: .zero, size: wide))
        view.fit(seen.bounds)
        print("fit of", count, view.scale, seen.bounds)
        render(seen, library(count), wide, "library-\(count)", hasHeader: true)
    }
}
print("room left at the edges", roomLeft, "smallest fit", smallestFit, "furthest past the view unfitted", spill)
expect(roomLeft > 0.15, "the graph came near the edge of its space: \(roomLeft)")
print("mean distances", singleLinks, sharedLinks)
expect(sharedLinks < singleLinks, "shared recipes did not bring nodes closer")
for count in [0, 1, 3, 320] {
    let sample = library(count)
    for seed in UInt64(1)...8 {
        let canvas = seed.isMultiple(of: 2) ? size : CGSize(width: 704, height: 560)
        var p = IngredientGraphPhysics(graph: sample, size: canvas, seed: seed)
        if seed.isMultiple(of: 2) { p.settle() } else { rest(&p) }
        check(p, sample, canvas, seed)
    }
}
if failures > 0 { exit(1) }
print("32 seeded layouts, drags and resizes passed, plus eight seeds each for 0, 1, 3 and 320 nodes")
SWIFT
sed 's/Image(IngredientIcon.name(for: ingredient))/Image(nsImage: NSImage(named: IngredientIcon.name(for: ingredient))!)/' Views/IngredientIconView.swift > "$out/Icons.swift"
sed -n '7,14p' Views/FileSystemSection.swift > "$out/Graph.swift"
cat Views/IngredientGraphView.swift >> "$out/Graph.swift"
cat >> "$out/Graph.swift" <<'SWIFT'

func render(_ physics: IngredientGraphPhysics, _ graph: IngredientGraphData, _ size: CGSize, _ name: String, _ held: String? = nil, hasHeader: Bool = false) {
    let content = ZStack(alignment: .top) {
        InteractiveIngredientGraphCanvas.snapshot(physics, graph, size, held)
        if hasHeader { IngredientGraphView.header(graph) }
    }
    let renderer = ImageRenderer(content: content.background(Color.appBackground).environment(\.colorScheme, .light))
    let image = renderer.nsImage!
    let png = NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
    try! png.write(to: URL(fileURLWithPath: "../graph-shots/\(name).png"))
}

extension IngredientGraphView {
    static func header(_ graph: IngredientGraphData) -> some View {
        var view = Self(recipes: [])
        view._graph = State(initialValue: graph)
        return view.graphHUD
    }
}

extension InteractiveIngredientGraphCanvas {
    static func snapshot(_ p: IngredientGraphPhysics, _ graph: IngredientGraphData, _ size: CGSize, _ held: String?) -> some View {
        var canvas = Self(graph: graph, highlightedNodeIDs: nil, coveredEdges: EdgeInsets(), focusedNodeID: .constant(nil), focusRequestID: 0, onNodeClick: nil, onNodeShake: { _ in nil })
        canvas._physics = State(initialValue: p)
        canvas._draggingNodeID = State(initialValue: held)
        return canvas.graphContent(visible: CGRect(origin: .zero, size: size))
    }
}
SWIFT
swiftc -O -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/") \
    Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/IngredientGraphPhysics.swift \
    Services/RecipeGenerationLanguagePreferenceStore.swift Utilities/IngredientGraphPress.swift Utilities/ThemeStore.swift Utilities/AppPalette.swift Utilities/LeafShape.swift Utilities/HeadingFont.swift Views/IngredientCategory+Style.swift Views/ClickablePointer.swift "$out/Icons.swift" \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Services/IngredientGraphBuilder.swift "$out/Graph.swift" "$out/main.swift" -o "$out/test"
"$out/test"
