#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
cat > "$out/main.swift" <<'SWIFT'
import CoreGraphics
import Foundation

// replays a pointer path the way the node's gesture does, and says whether the release is a click
func isClick(_ path: [CGPoint]) -> Bool {
    var press = IngredientGraphPress(nodeID: "garlic", start: path[0])
    for point in path.dropFirst() {
        press.move(to: point)
    }
    return press.isClick
}

let slop = IngredientGraphPress.clickSlop
precondition(slop >= 2 && slop <= 6, "the slop is a few points")
let down = CGPoint(x: 240, y: 180)
func offset(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint { CGPoint(x: down.x + dx, y: down.y + dy) }

// a press that never moves, or that wobbles inside the slop, is a click
precondition(isClick([down]))
precondition(isClick([down, down, down]))
precondition(isClick([down, offset(1, 0), offset(1, -2), offset(-2, 1), offset(0, 0)]))
precondition(isClick([down, offset(slop, 0)]) && isClick([down, offset(0, -slop)]))

// a press that leaves the slop in any direction is a drag
precondition(!isClick([down, offset(slop + 0.5, 0)]) && !isClick([down, offset(0, slop + 0.5)]))
precondition(!isClick([down, offset(-slop - 0.5, 0)]) && !isClick([down, offset(0, -slop - 0.5)]))
precondition(!isClick([down, offset(3, 3)]), "the slop is a distance, so a diagonal counts by its length")
precondition(!isClick([down, offset(2, 0), offset(8, 0), offset(30, 12)]))

// a drag that comes back to where it started is still a drag
precondition(!isClick([down, offset(40, 0), offset(0, 0)]))
precondition(!isClick([down, offset(0, slop + 1), offset(0, 1), down]))

// small steps that add up to a long way are a drag, however slow the pointer goes
precondition(!isClick((0...60).map { offset(CGFloat($0) * 0.25, 0) }))

// random paths agree with the furthest point reached
var seed: UInt64 = 0x9E3779B97F4A7C15
func random() -> CGFloat {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return CGFloat(seed >> 33) / CGFloat(1 << 31)
}
var clicks = 0, drags = 0
for _ in 0..<4000 {
    let reach = random() * 12
    let path = [down] + (0..<Int(2 + random() * 12)).map { _ -> CGPoint in
        let angle = random() * 2 * .pi
        let distance = random() * reach
        return offset(cos(angle) * distance, sin(angle) * distance)
    }
    let furthest = path.map { hypot($0.x - down.x, $0.y - down.y) }.max() ?? 0
    precondition(isClick(path) == (furthest <= slop), "a path's verdict follows the furthest point it reached")
    if isClick(path) { clicks += 1 } else { drags += 1 }
}
precondition(clicks > 400 && drags > 400, "the random paths cover both verdicts")
// a quick back and forth is a shake along either axis, and only once per press
func shakes(_ path: [CGPoint], every step: TimeInterval = 0.02) -> Int {
    var press = IngredientGraphPress(nodeID: "garlic", start: path[0])
    return path.enumerated().count { press.shakes(at: $0.element, time: Date(timeIntervalSince1970: Double($0.offset) * step)) }
}
func swing(_ reach: CGFloat, turns: Int, isVertical: Bool = false) -> [CGPoint] {
    (0...(turns + 1) * 4).map { step in
        let leg = step / 4, part = CGFloat(step % 4) / 4
        let along = (leg.isMultiple(of: 2) ? part : 1 - part) * reach
        return isVertical ? offset(0, along) : offset(along, 0)
    }
}
precondition(shakes(swing(60, turns: 6)) == 1 && shakes(swing(60, turns: 6, isVertical: true)) == 1, "a shake counts once")
precondition(shakes(swing(60, turns: 16)) == 1, "a long shake counts once")
precondition(shakes(swing(60, turns: 2)) == 0, "going there and back is a drag")
precondition(shakes(swing(8, turns: 12)) == 0, "a tremble is no shake")
precondition(shakes(swing(60, turns: 8), every: 0.2) == 0, "slow turns are a drag")
precondition(shakes((0...80).map { offset(CGFloat($0) * 6, CGFloat($0) * 2) }) == 0, "a straight drag is no shake")

print("graph click: slop", slop, "random paths", clicks + drags, "clicks", clicks, "drags", drags)
SWIFT
swiftc -suppress-warnings -swift-version 5 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
    Utilities/IngredientGraphPress.swift "$out/main.swift" -o "$out/test"
"$out/test"
