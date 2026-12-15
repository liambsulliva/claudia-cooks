#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"
{
    cat Views/PopupMenuPlacement.swift
    cat <<'SWIFT'

let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
let bounds = screen.insetBy(dx: PopupMenuPlacement.screenMargin, dy: PopupMenuPlacement.screenMargin)
var cases = 0
var flips = 0
for edge in [PopupMenuEdge.top, .bottom] {
    for rows in [1, 2, 4, 10, 11, 40] {
        for contentWidth in [CGFloat(90), 210, 600] {
            for anchorWidth in [CGFloat(70), 240] {
                for x in stride(from: CGFloat(8), through: 1432 - anchorWidth, by: 89) {
                    for y in stride(from: CGFloat(8), through: 860, by: 71) {
                        let anchor = CGRect(x: x, y: y, width: anchorWidth, height: 32)
                        let placement = PopupMenuPlacement(
                            anchor: anchor, screen: screen, rowCount: rows,
                            contentWidth: contentWidth, preferredEdge: edge
                        )
                        let frame = placement.frame
                        let content = PopupMenuPlacement.contentHeight(rowCount: rows)
                        let wanted = min(content, PopupMenuPlacement.maximumHeight)

                        precondition(frame.minX >= bounds.minX && frame.maxX <= bounds.maxX, "menu leaves the screen sideways")
                        precondition(frame.minY >= bounds.minY && frame.maxY <= bounds.maxY, "menu leaves the screen")
                        precondition(!frame.intersects(anchor), "menu covers its button")
                        precondition(frame.height <= wanted, "menu is taller than its rows")
                        precondition(frame.width >= PopupMenuPlacement.minimumWidth && frame.width <= PopupMenuPlacement.maximumWidth)
                        precondition(frame.width >= min(anchorWidth, PopupMenuPlacement.maximumWidth), "menu is narrower than its button")

                        let gap = placement.opensUpward ? frame.minY - anchor.maxY : anchor.minY - frame.maxY
                        precondition(abs(gap - PopupMenuPlacement.gap) < 0.001, "menu drifts from its button")
                        if anchor.maxX - frame.width >= bounds.minX {
                            precondition(abs(frame.maxX - anchor.maxX) < 0.001, "menu leaves the button's trailing edge")
                        }

                        let above = bounds.maxY - anchor.maxY - PopupMenuPlacement.gap
                        let below = anchor.minY - PopupMenuPlacement.gap - bounds.minY
                        let room = placement.opensUpward ? above : below
                        precondition(frame.height == min(wanted, room), "menu wastes room it has")
                        if (edge == .top ? above : below) >= wanted {
                            precondition(placement.opensUpward == (edge == .top), "menu flips with room on its own edge")
                        } else {
                            precondition(room >= (placement.opensUpward ? below : above), "menu opens toward the smaller side")
                        }
                        if placement.opensUpward != (edge == .top) { flips += 1 }
                        cases += 1
                    }
                }
            }
        }
    }
}
precondition(flips > 0 && flips < cases)
print("Placements", cases, "flipped", flips)
SWIFT
} | swift -
