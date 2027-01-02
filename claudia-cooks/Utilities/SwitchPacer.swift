//
//  SwitchPacer.swift
//  claudia-cooks
//

#if os(iOS)
import UIKit
#else
import AppKit
#endif

//* spreads the work of opening a recipe over several frames, one part in each
//* a part asked for again before its turn keeps its place in line and does the newest work, so fast switching skips recipes instead of falling behind
final class SwitchPacer: NSObject {
    static let frame = 1.0 / 60

    private var parts: [(name: String, work: () -> Void)] = []
    //! SwiftUI draws once for each tick of the display, so two parts can only share a frame when something other than the display starts them
    private var link: CADisplayLink?
    private var ticks = 0
    private var lastPart: CFTimeInterval = 0
    private static var heldAt: CFTimeInterval = 0
    private var seenHold: CFTimeInterval = 0
    private var isWatching = false

    func next(_ name: String, _ work: @escaping () -> Void) {
        if let index = parts.firstIndex(where: { $0.name == name }) {
            parts[index].work = work
        } else {
            parts.append((name, work))
        }
        watchForSleep()
        guard link == nil else { return }
        #if os(iOS)
        link = CADisplayLink(target: self, selector: #selector(tick))
        #else
        link = NSScreen.main?.displayLink(target: self, selector: #selector(tick))
        #endif
        link?.add(to: .main, forMode: .common)
    }

    //* leaves the coming frame to the recipe that is being opened, whichever parts are in line
    //! only so often, or opening one in every frame would keep the parts in line forever
    static func hold() {
        let now = CACurrentMediaTime()
        guard now - heldAt > frame * 1.5 else { return }
        heldAt = now
    }

    func cancel(_ name: String) {
        parts.removeAll { $0.name == name }
    }

    @objc private func tick() {
        ticks += 1
        guard !parts.isEmpty else {
            link?.invalidate()
            link = nil
            return
        }
        // a 120 Hz display ticks twice in the time one part may take
        let now = CACurrentMediaTime()
        guard seenHold == Self.heldAt else {
            // SwiftUI draws what the opening changed on this tick
            (seenHold, lastPart) = (Self.heldAt, now)
            return
        }
        guard now - lastPart > Self.frame * 0.75 else { return }
        lastPart = now
        parts.removeFirst().work()
    }

    //* a display that is off doesn't tick, and the parts in line still have to be done, at the same pace once it's known to be off
    private func watchForSleep(after delay: TimeInterval = 0.25) {
        guard !isWatching else { return }
        isWatching = true
        let seen = ticks
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            let isStill = ticks == seen
            //! a part can ask for another turn from inside the tick, which must not start a slow watch of its own
            if isStill { tick() }
            isWatching = false
            // one more turn after the last part ends the link, since one from a screen that is gone would stay and never tick
            guard !parts.isEmpty || link != nil else { return }
            watchForSleep(after: isStill ? Self.frame : 0.25)
        }
    }
}
