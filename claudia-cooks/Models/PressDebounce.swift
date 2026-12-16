//
//  PressDebounce.swift
//  claudia-cooks
//

import Foundation

//* lets one press through and drops the ones right behind it, such as a double-click or a held key
struct PressDebounce {
    private let interval: Duration
    private var lastPress: ContinuousClock.Instant?

    init(interval: Duration = .milliseconds(400)) {
        self.interval = interval
    }

    mutating func allows(at now: ContinuousClock.Instant = .now) -> Bool {
        defer { lastPress = now }
        return lastPress.map { now - $0 >= interval } ?? true
    }
}
