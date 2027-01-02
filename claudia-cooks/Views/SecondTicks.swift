//
//  SecondTicks.swift
//  claudia-cooks
//

import SwiftUI

//* redraws a countdown as its seconds change, or once a minute while it stands still
nonisolated struct SecondTicks: TimelineSchedule {
    var end: Date?

    func entries(from start: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        guard let end else {
            var next = start
            return AnyIterator { defer { next += 60 }; return next }
        }
        var left = end.timeIntervalSince(start), isFirst = true
        return AnyIterator {
            // the first drawing can't wait for the next whole second
            if isFirst { isFirst = false; return start }
            left = left.rounded(.up) - 1
            // a hair late, so the clock has passed the whole second it rounds up from
            return end.addingTimeInterval(0.01 - left)
        }
    }
}
