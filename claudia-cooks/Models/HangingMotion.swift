//
//  HangingMotion.swift
//  claudia-cooks
//

import CoreGraphics
import Foundation

//* a tag on a spring that hangs from its top edge, so every push to the side makes it swing
struct HangingMotion: Equatable {
    // how stiff the spring is, how fast the tag swings, and how soon each comes to rest
    private static let springRate = 9.0
    private static let springDamping = 0.7
    private static let swingRate = 8.0
    private static let swingDamping = 0.16
    private static let swingPerPush = 0.0011
    private static let angleLimit = 0.4
    private static let longestStep = 1.0 / 240
    // a frame that took longer than this slows the motion down instead of making it jump
    private static let longestFrame = 1.0 / 20

    private(set) var position: CGPoint
    private(set) var velocity = CGVector.zero
    // radians, clockwise on screen
    private(set) var angle = 0.0
    private(set) var spin = 0.0
    private(set) var scale = 1.0
    private var growth = 0.0
    var target: CGPoint

    init(at target: CGPoint) {
        position = target
        self.target = target
    }

    //* drops out of the modal first, then the spring swings it up to its corner
    init(from start: CGPoint, scale: Double, to target: CGPoint) {
        position = start
        self.target = target
        self.scale = scale
        velocity.dy = abs(start.y - target.y) * Self.springRate * 0.7
    }

    var isSettled: Bool {
        abs(position.x - target.x) < 0.1 && abs(position.y - target.y) < 0.1
            && abs(velocity.dx) < 1 && abs(velocity.dy) < 1
            && abs(angle) < 0.001 && abs(spin) < 0.01
            && abs(scale - 1) < 0.001 && abs(growth) < 0.01
    }

    // how much longer the tag gets along its way, as a share of its size
    var stretch: CGSize {
        let x = min(abs(velocity.dx) / 14_000, 0.1)
        let y = min(abs(velocity.dy) / 14_000, 0.1)
        return CGSize(width: 1 + x - y, height: 1 + y - x)
    }

    mutating func advance(by time: TimeInterval) {
        var left = min(max(time, 0), Self.longestFrame)
        while left > 0 {
            step(min(left, Self.longestStep))
            left -= Self.longestStep
        }
        if isSettled {
            self = HangingMotion(at: target)
        }
    }

    mutating func nudge() {
        spin += 1.8
    }

    mutating func jump(to point: CGPoint) {
        self = HangingMotion(at: point)
    }

    private mutating func step(_ time: Double) {
        func pull(_ offset: Double, _ speed: Double) -> Double {
            -Self.springRate * Self.springRate * offset - 2 * Self.springDamping * Self.springRate * speed
        }

        let pushX = pull(position.x - target.x, velocity.dx)
        velocity.dx += pushX * time
        velocity.dy += pull(position.y - target.y, velocity.dy) * time
        position.x += velocity.dx * time
        position.y += velocity.dy * time

        growth += pull(scale - 1, growth) * time
        scale += growth * time

        spin += (Self.swingPerPush * pushX * cos(angle) - Self.swingRate * Self.swingRate * sin(angle)
            - 2 * Self.swingDamping * Self.swingRate * spin) * time
        angle = min(max(angle + spin * time, -Self.angleLimit), Self.angleLimit)
    }
}

//* where the running timers hang in the window's top right corner
struct TimerStackLayout: Equatable {
    static let tagSize = CGSize(width: 188, height: 38)
    static let spacing: CGFloat = 6
    static let margin = CGSize(width: 16, height: 8)
    private static let pileStep: CGFloat = 7
    private static let pileDepth = 2

    let count: Int
    // the room above the paper, where tags cover nothing
    let clearHeight: CGFloat
    let isOpen: Bool

    private static func height(_ count: Int) -> CGFloat {
        CGFloat(count) * (tagSize.height + spacing) - spacing
    }

    //* tags that don't fit above the paper pile up behind the first one until the pointer is over them
    var isPile: Bool {
        count > 1 && !isOpen && Self.margin.height + Self.height(count) > clearHeight
    }

    var height: CGFloat {
        guard count > 0 else { return 0 }
        return isPile ? Self.tagSize.height + CGFloat(min(count - 1, Self.pileDepth)) * Self.pileStep : Self.height(count)
    }

    //* the middle of a tag's top edge, which it hangs from
    func anchor(_ index: Int, width: CGFloat) -> CGPoint {
        let y = isPile ? CGFloat(min(index, Self.pileDepth)) * Self.pileStep : CGFloat(index) * (Self.tagSize.height + Self.spacing)
        return CGPoint(x: width - Self.margin.width - Self.tagSize.width / 2, y: Self.margin.height + y)
    }

    func scale(_ index: Int) -> CGFloat {
        isPile ? 1 - CGFloat(min(index, Self.pileDepth)) * 0.05 : 1
    }

    func isVisible(_ index: Int) -> Bool {
        !isPile || index <= Self.pileDepth
    }
}
