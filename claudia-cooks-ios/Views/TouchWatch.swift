//
//  TouchWatch.swift
//  claudia-cooks-ios
//

import UIKit

//* waits for a moment when nobody touches the screen, for work that blocks the app and can't go anywhere else
final class TouchWatch: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private static let quiet: TimeInterval = 0.6

    private var isTouched = false
    private var lastTouch = Date.now

    //* gives false when the task it runs in was cancelled first
    static func quietMoment() async -> Bool {
        let watch = TouchWatch()
        defer { watch.view?.removeGestureRecognizer(watch) }
        while !Task.isCancelled {
            if watch.view == nil { watch.attach() }
            if watch.view != nil, watch.isQuiet { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    private init() {
        super.init(target: nil, action: nil)
        // it only looks, so every button and list works as if it weren't there
        cancelsTouchesInView = false
        delaysTouchesEnded = false
        delegate = self
    }

    private func attach() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        scenes.first { $0.activationState == .foregroundActive }?.keyWindow?.addGestureRecognizer(self)
        lastTouch = .now
    }

    private var isQuiet: Bool {
        !isTouched && Date.now.timeIntervalSince(lastTouch) >= Self.quiet
            && UIApplication.shared.applicationState == .active
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { isTouched = true }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lift(event) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lift(event) }

    private func lift(_ event: UIEvent) {
        lastTouch = .now
        guard event.allTouches?.allSatisfy({ $0.phase == .ended || $0.phase == .cancelled }) ?? true else { return }
        isTouched = false
        state = .failed
    }

    override func reset() { isTouched = false }
    // a list that starts scrolling would end this one early, with the finger still down
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}
