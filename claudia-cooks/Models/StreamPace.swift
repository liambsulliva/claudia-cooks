//
//  StreamPace.swift
//  claudia-cooks
//

import Foundation

//* spaces out the reads of a reply that is still being written, from the end of one to the start of the next
struct StreamPace {
    let wait: Duration
    private var lastEnd: ContinuousClock.Instant?

    init(wait: Duration) { self.wait = wait }

    //* does nothing when the last read ended too recently
    mutating func read(_ work: () -> Void) {
        if let lastEnd, .now - lastEnd < wait { return }
        Self.measure(work)
        lastEnd = .now
    }

    //* the main thread's time on the reply and its page since the page last changed
    private static var spent = Duration.zero

    static func measure<Result>(_ work: () -> Result) -> Result {
        let start = ContinuousClock.now
        defer { spent += .now - start }
        return work()
    }

    static func takeSpent() -> Duration {
        defer { spent = .zero }
        return spent
    }
}
