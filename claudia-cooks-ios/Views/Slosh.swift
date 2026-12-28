//
//  Slosh.swift
//  claudia-cooks-ios
//

import Foundation

//* the surface of the water in a card, in shares of the card's size
nonisolated struct WaterSurface: Equatable, Sendable {
    //* how much higher the right edge is than the left, while the water rests against a tilt
    var lean = 0.0
    //* the same difference while it swings past its rest
    var swing = 0.0
    var ripple = 0.0
    var phase = 0.0

    //* the height at x, where every x from 0 to 1 averages out near the level
    func height(at x: Double, level: Double) -> Double {
        guard level > 0, level < 1 else { return level }
        // the surface flattens before the card is empty or full
        let room = min(1, level / 0.12, (1 - level) / 0.12)
        let wave = lean * (x - 0.5) - swing * cos(.pi * x) / 2 + ripple * sin(2.4 * .pi * x - phase)
        return min(max(level + wave * room, 0), 1)
    }
}

//* water that keeps swinging after a push, and rocks a little by itself
nonisolated struct Slosh: Sendable {
    private(set) var front = WaterSurface()
    //* a second surface that follows the first one late
    private(set) var back = WaterSurface()

    private static let pace = 5.6
    private static let damping = 0.13
    private static let step = 1.0 / 120

    private var time = 0.0
    private var position = 0.0
    private var speed = 0.0

    //* tilt is the slope a level surface has on the screen, and push is a sideways jolt in g
    mutating func advance(by seconds: Double, tilt: Double = 0, push: Double = 0) {
        // a longer gap means the page was away, so the water doesn't catch up
        var left = min(max(seconds, 0), 0.1)
        while left > 0 {
            let dt = min(left, Self.step)
            left -= dt
            time += dt

            let rest = min(max(tilt, -0.7), 0.7)
            let rocking = 0.2 * sin(2.6 * time) * (0.7 + 0.3 * sin(0.47 * time))
            let target = rest + rocking + min(max(push, -1), 1) * 0.8
            speed += (Self.pace * Self.pace * (target - position) - 2 * Self.damping * Self.pace * speed) * dt
            position = min(max(position + speed * dt, -1.1), 1.1)

            front.lean += (rest - front.lean) * min(dt * 7, 1)
            front.swing = position - front.lean
            front.phase = 3.4 * time
            front.ripple = 0.012 + min(abs(speed) * 0.012, 0.035)

            back.lean += (front.lean - back.lean) * min(dt * 6, 1)
            back.swing += (front.swing - back.swing) * min(dt * 6, 1)
            back.phase = 1.8 - 2.6 * time
            back.ripple = front.ripple * 1.3
        }
    }
}
