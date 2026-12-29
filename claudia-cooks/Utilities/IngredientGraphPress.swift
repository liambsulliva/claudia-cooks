//
//  IngredientGraphPress.swift
//  claudia-cooks
//

import CoreGraphics
import Foundation

//* one press on a graph node, which stays a click until the pointer has travelled past the slop
struct IngredientGraphPress: Equatable {
    static let clickSlop: CGFloat = 4

    //* changes when a shake swaps the held node for another one
    var nodeID: String
    let start: CGPoint
    private(set) var isDrag = false
    private var shake = IngredientGraphShake()

    init(nodeID: String, start: CGPoint) {
        self.nodeID = nodeID
        self.start = start
    }

    //* a press that has become a drag stays one, even when the pointer comes back to where it went down
    mutating func move(to point: CGPoint) {
        isDrag = isDrag || hypot(point.x - start.x, point.y - start.y) > Self.clickSlop
    }

    //* true once per press, at the moment the pointer has gone back and forth enough
    mutating func shakes(at point: CGPoint, time: Date) -> Bool {
        shake.move(to: point, at: time)
    }

    var isClick: Bool {
        !isDrag
    }
}

//* tells a quick back and forth from an ordinary drag, along either axis
struct IngredientGraphShake: Equatable {
    static let reach: CGFloat = 16
    static let turnCount = 4
    static let window: TimeInterval = 0.9

    private struct Axis: Equatable {
        var extreme: CGFloat?
        var direction: CGFloat = 0
        var turns: [Date] = []

        mutating func move(to value: CGFloat, at time: Date) -> Bool {
            guard let last = extreme else {
                extreme = value
                return false
            }
            let step = value - last
            if step * direction > 0 { extreme = value }
            guard step * direction <= 0, abs(step) >= IngredientGraphShake.reach else { return false }

            // the first stretch sets a direction, and each stretch the other way is a turn
            if direction != 0 { turns.append(time) }
            direction = step > 0 ? 1 : -1
            extreme = value
            turns.removeAll { time.timeIntervalSince($0) > IngredientGraphShake.window }
            return turns.count >= IngredientGraphShake.turnCount
        }
    }

    private var horizontal = Axis()
    private var vertical = Axis()
    private var hasFired = false

    mutating func move(to point: CGPoint, at time: Date) -> Bool {
        guard !hasFired else { return false }
        let isShaken = [horizontal.move(to: point.x, at: time), vertical.move(to: point.y, at: time)].contains(true)
        hasFired = isShaken
        return isShaken
    }
}
