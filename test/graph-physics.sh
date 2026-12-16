#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation

func expect(_ holds: Bool, _ message: String = "check failed", line: Int = #line) {
    guard !holds else { return }
    print("FAIL line \(line): \(message)")
    exit(1)
}

var seed: UInt64 = 7
func random(_ range: ClosedRange<CGFloat>) -> CGFloat {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return range.lowerBound + CGFloat(seed >> 33) / CGFloat(1 << 31) * (range.upperBound - range.lowerBound)
}

// made-up foods in runs of neighbours, plus a few that turn up everywhere
func library(foods: Int, recipes: Int, perRecipe: Int) -> IngredientGraphData {
    let saved = (0..<recipes).map { index in
        SavedRecipe(
            id: UUID(), title: "Recipe \(index)", framework: .bowls, createdAt: .now, updatedAt: .now,
            fileName: "recipe-\(index).md", isBlank: false, selections: StoredRecipeSelections(),
            ingredientEntries: (0..<perRecipe).map { slot in
                let food = slot < 2 ? (index + slot) % 5 : (index * 3 + slot) % foods
                return GeneratedIngredient(name: "zorb\(String(UnicodeScalar(97 + food / 26)!))\(String(UnicodeScalar(97 + food % 26)!))")
            }
        )
    }
    return MainActor.assumeIsolated { IngredientGraphBuilder.build(recipes: saved) }
}

func gap(_ lhs: CGPoint, _ rhs: CGPoint) -> CGFloat { hypot(lhs.x - rhs.x, lhs.y - rhs.y) }

//* returns how deep the two closest nodes overlap, which is negative with room between them
func overlap(_ physics: IngredientGraphPhysics, _ graph: IngredientGraphData) -> CGFloat {
    let circles = graph.nodes.map { (physics.position(of: $0.id)!, graph.radius(for: $0) * physics.scale) }
    var deepest = -CGFloat.infinity
    for (index, circle) in circles.enumerated() {
        for other in circles[(index + 1)...] {
            deepest = max(deepest, circle.1 + other.1 - gap(circle.0, other.0))
        }
    }
    return deepest
}

//* steps until nothing moves and returns the number of frames
func run(_ physics: inout IngredientGraphPhysics, frame: CGFloat = 1 / 60, limit: Int = 600, check: (IngredientGraphPhysics) -> Void = { _ in }) -> Int {
    for count in 0..<limit {
        if physics.isSettled { return count }
        physics.step(deltaTime: frame)
        check(physics)
    }
    expect(false, "the graph still moves after \(limit) frames")
    return limit
}

let size = CGSize(width: 980, height: 748)
let small = library(foods: 26, recipes: 6, perRecipe: 8)
let large = library(foods: 320, recipes: 320, perRecipe: 14)
expect(small.nodes.count >= 18 && large.nodes.count >= 300 && large.edges.count > 3000)

// the graph springs open and stops in the layout, whatever the frame rate
var openFrames = 0
for graph in [small, large] {
    let homes = graph.positions(in: size)
    for rate in [30, 60, 120] as [CGFloat] {
        var physics = IngredientGraphPhysics(graph: graph, size: size)
        physics.gather()
        expect(physics.positions != homes && overlap(physics, graph) < 0)
        let frames = run(&physics, frame: 1 / rate, limit: Int(rate * 5)) { expect(overlap($0, graph) < 0.5, "nodes overlap while the graph opens") }
        expect(physics.positions == homes, "the graph stopped outside its layout")
        if rate == 60 { openFrames = max(openFrames, frames) }
    }
}

// a dragged node takes its neighbours along and leaves the others nearly alone
let chain = library(foods: 60, recipes: 12, perRecipe: 5)
var follow: CGFloat = 0
do {
    let hub = chain.nodes[0]
    var physics = IngredientGraphPhysics(graph: chain, size: size)
    let homes = physics.positions
    let start = homes[hub.id]!
    let target = CGPoint(x: start.x + 260, y: start.y + 40)
    for frame in 1...30 {
        physics.hold(hub.id, at: CGPoint(x: start.x + 260 * CGFloat(frame) / 30, y: start.y + 40 * CGFloat(frame) / 30))
        physics.step(deltaTime: 1 / 60)
    }
    let frames = run(&physics)
    expect(physics.position(of: hub.id) == target && frames > 0, "a still hand has to let the graph rest")
    let linked = Set(chain.edges.filter { $0.sourceID == hub.id || $0.targetID == hub.id }.flatMap { [$0.sourceID, $0.targetID] }).subtracting([hub.id])
    let moves = homes.reduce(into: [String: CGFloat]()) { $0[$1.key] = gap($1.value, physics.position(of: $1.key)!) }
    func mean(_ ids: some Collection<String>) -> CGFloat { ids.reduce(0) { $0 + moves[$1]! } / CGFloat(ids.count) }
    let others = Set(homes.keys).subtracting(linked).subtracting([hub.id])
    expect(linked.count >= 4 && others.count >= 4)
    follow = mean(linked)
    expect(follow > 40, "neighbours moved \(follow) points")
    expect(follow > mean(others) * 2, "neighbours moved \(follow) points and the others \(mean(others))")
    let frozen = physics.positions
    physics.step(deltaTime: 1 / 60)
    expect(physics.positions == frozen, "a settled graph moved")

    physics.release()
    expect(!physics.isSettled)
    _ = run(&physics)
    expect(physics.positions == homes, "the graph did not settle back into its layout")

    // reduced motion settles at once, with the held node at the pointer
    physics.hold(hub.id, at: target)
    physics.settle()
    expect(physics.isSettled && physics.position(of: hub.id) == target)
    expect(physics.positions.filter { $0.value != homes[$0.key] }.count == 1, "with reduced motion only the held node moves")
    physics.release()
    physics.settle()
    expect(physics.positions == homes)
}

// wild drags end in the same picture every time, with no overlap on the way in a library of ordinary size
var drags = 0, slowest = 0, frames = 0, crowdedFrames = 0
for (graph, rounds) in [(small, 300), (chain, 200), (large, 60)] {
    let homes = graph.positions(in: size)
    let isLarge = graph.nodes.count > 100
    var physics = IngredientGraphPhysics(graph: graph, size: size)

    func look(_ physics: IngredientGraphPhysics) {
        let depth = overlap(physics, graph)
        expect(isLarge || depth < 0, "nodes overlap by \(depth) points during a drag")
        if isLarge {
            frames += 1
            crowdedFrames += depth > 1 ? 1 : 0
        }
    }

    for _ in 0..<rounds {
        let node = graph.nodes[Int(random(0...CGFloat(graph.nodes.count - 1)))]
        let radius = graph.radius(for: node) * physics.scale
        var pointer = physics.position(of: node.id)!
        for _ in 0..<3 {
            let goal = CGPoint(x: random(0...size.width), y: random(0...size.height))
            let from = pointer
            for frame in 1...20 {
                pointer = CGPoint(x: from.x + (goal.x - from.x) * CGFloat(frame) / 20, y: from.y + (goal.y - from.y) * CGFloat(frame) / 20)
                physics.hold(node.id, at: IngredientGraphPhysics.clamp(pointer, radius: radius, in: size))
                physics.step(deltaTime: 1 / 60)
                look(physics)
            }
        }
        // the fastest fling through a packed library clears as soon as the hand stops
        for _ in 0..<15 { physics.step(deltaTime: 1 / 60) }
        expect(overlap(physics, graph) < 0.5, "nodes stay on top of each other under a still hand")
        physics.release()
        // every third drag is grabbed again before the graph comes to rest
        if drags % 3 != 0 {
            slowest = max(slowest, run(&physics, check: look))
            expect(physics.positions == homes && overlap(physics, graph) < 0, "a drag changed the settled layout")
        }
        drags += 1
    }
}
expect(slowest < 300, "the graph took \(slowest) frames to settle")
expect(CGFloat(crowdedFrames) < CGFloat(frames) * 0.03, "\(crowdedFrames) of \(frames) frames of a large library have nodes on top of each other")

// the same drag gives the same frames
func replay() -> [String: CGPoint] {
    var physics = IngredientGraphPhysics(graph: small, size: size)
    physics.gather()
    for frame in 0..<90 {
        if frame < 40 { physics.hold(small.nodes[1].id, at: CGPoint(x: 200 + CGFloat(frame) * 9, y: 300)) }
        if frame == 40 { physics.release() }
        physics.step(deltaTime: 1 / 60)
    }
    return physics.positions
}
expect(replay() == replay())

// a new recipe and a smaller canvas keep the nodes where they are and then settle in the new layout
var physics = IngredientGraphPhysics(graph: chain, size: size)
let before = physics.positions
physics = IngredientGraphPhysics(graph: small, size: CGSize(width: 704, height: 560), keeping: physics)
expect(small.nodes.allSatisfy { before[$0.id] == nil || physics.position(of: $0.id) == before[$0.id] })
_ = run(&physics)
expect(physics.positions == small.positions(in: CGSize(width: 704, height: 560)))

// no nodes and one node are fine
var empty = IngredientGraphPhysics()
empty.gather()
expect(run(&empty) == 1 && empty.positions.isEmpty)
var single = IngredientGraphPhysics(graph: library(foods: 1, recipes: 1, perRecipe: 1), size: size)
single.gather()
_ = run(&single)
expect(single.positions.count == 1)

// a frame of a large library leaves most of a 60 Hz frame free
var busy = IngredientGraphPhysics(graph: large, size: size)
busy.hold(large.nodes[0].id, at: CGPoint(x: 200, y: 200))
let started = Date()
for frame in 0..<200 {
    busy.hold(large.nodes[0].id, at: CGPoint(x: 200 + CGFloat(frame), y: 200))
    busy.step(deltaTime: 1 / 60)
}
let frameTime = Date().timeIntervalSince(started) / 200 * 1000
expect(frameTime < 8, "a frame of \(large.nodes.count) nodes takes \(frameTime) ms")
print(
    "graph physics: opens in", openFrames, "frames, neighbours follow", Int(follow), "points, drags", drags, "slowest to settle", slowest,
    "frames, large library", large.nodes.count, "nodes", large.edges.count, "links", crowdedFrames, "crowded frames of", frames, "and", frameTime, "ms a frame"
)
SWIFT
swiftc -O -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    $(ls Models/*.swift Utilities/RecipeMarkdown*.swift Utilities/MarkdownToHTML.swift | awk "!/DiffRenderer|Document/") \
    Utilities/IngredientLineParser.swift Utilities/RecipeFigure.swift Utilities/IngredientGraphPhysics.swift \
    Services/Inference/RecipeLineFormatParser.swift Services/RecipeMarkdownRenderer.swift \
    Services/IngredientGraphBuilder.swift "$out/main.swift" -o "$out/test"
"$out/test"
