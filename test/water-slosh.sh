#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks-ios"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import Foundation

let xs = (0...100).map { Double($0) / 100 }
func heights(_ surface: WaterSurface, _ level: Double) -> [Double] { xs.map { surface.height(at: $0, level: level) } }
func run(_ slosh: inout Slosh, seconds: Double, tilt: Double = 0, push: Double = 0, each: (Slosh) -> Void = { _ in }) {
    for _ in 0..<Int(seconds * 60) {
        slosh.advance(by: 1.0 / 60, tilt: tilt, push: push)
        each(slosh)
    }
}

// an empty or full card has a flat surface, and still water is level
let still = WaterSurface()
precondition(heights(still, 0.4).allSatisfy { $0 == 0.4 })
let rough = WaterSurface(lean: 0.7, swing: 0.6, ripple: 0.05, phase: 2)
precondition(heights(rough, 0).allSatisfy { $0 == 0 } && heights(rough, 1).allSatisfy { $0 == 1 })

// by itself the water swings both ways, stays in the card and keeps its amount
var slosh = Slosh()
var edges: [Double] = []
run(&slosh, seconds: 60) { slosh in
    for level in [0.05, 0.2, 0.5, 0.95] {
        let line = heights(slosh.front, level)
        precondition(line.allSatisfy { (0...1).contains($0) })
        precondition(abs(line.reduce(0, +) / 101 - level) < 0.03, "the water changed its amount at \(level)")
    }
    let line = heights(slosh.front, 0.5)
    edges.append(line.last! - line.first!)
}
precondition(edges.max()! > 0.12 && edges.min()! < -0.12, "the water barely moves, \(edges.min()!) to \(edges.max()!)")
precondition(edges.max()! < 0.5 && edges.min()! > -0.5, "the water is too rough, \(edges.min()!) to \(edges.max()!)")

// water runs to the low side, which is the right for a phone turned to the right
for tilt in [0.5, -0.5] {
    var slosh = Slosh(), total = 0.0
    run(&slosh, seconds: 4, tilt: tilt)
    run(&slosh, seconds: 10, tilt: tilt) { total += (heights($0.front, 0.5).last! - heights($0.front, 0.5).first!) / 600 }
    precondition(abs(total - tilt) < 0.08, "a tilt of \(tilt) rests at \(total)")
}

// a jolt swings it further, and it calms down again
var jolted = Slosh(), calm = Slosh(), peak = 0.0, later = 0.0
run(&jolted, seconds: 3); run(&calm, seconds: 3)
run(&jolted, seconds: 0.2, push: 1); run(&calm, seconds: 0.2)
for frame in 0..<480 {
    run(&jolted, seconds: 1.0 / 59); run(&calm, seconds: 1.0 / 59)
    let gap = abs(jolted.front.swing - calm.front.swing)
    if frame < 60 { peak = max(peak, gap) }
    if frame > 420 { later = max(later, gap) }
}
precondition(peak > 0.2 && later < peak / 10, "a jolt went from \(peak) to \(later)")

// a page that was away for an hour doesn't jump
let before = calm.front
calm.advance(by: 3600)
precondition(abs(calm.front.swing - before.swing) < 0.2)

print("Water rocks from \(edges.min()!.formatted(.number.precision(.fractionLength(2)))) to \(edges.max()!.formatted(.number.precision(.fractionLength(2)))), rests against a tilt and calms after a jolt")
SWIFT
swiftc -swift-version 5 -default-isolation MainActor Views/Slosh.swift "$out/main.swift" -o "$out/test"
"$out/test"
