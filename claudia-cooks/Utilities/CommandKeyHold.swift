//
//  CommandKeyHold.swift
//  claudia-cooks
//

import AppKit
import SwiftUI

//* whether ⌘ is being held by itself, after a short wait so that a quick ⌘C or ⌘Z never counts
@Observable
final class CommandKeyHold {
    private(set) var isHeld = false

    @ObservationIgnored private var watch: Task<Void, Never>?
    private let delay: Duration

    init(delay: Duration = .milliseconds(200)) {
        self.delay = delay
    }

    //* checks again for as long as it is held, since a menu or another app can swallow the release
    func keysChanged(isCommandDown: @escaping () -> Bool) {
        guard isCommandDown() else {
            stop()
            return
        }
        guard watch == nil else { return }
        watch = Task { [weak self, delay] in
            try? await Task.sleep(for: delay)
            while !Task.isCancelled, isCommandDown() {
                if self?.isHeld == false { self?.isHeld = true }
                try? await Task.sleep(for: .milliseconds(200))
            }
            if !Task.isCancelled { self?.stop() }
        }
    }

    func stop() {
        watch?.cancel()
        watch = nil
        if isHeld { isHeld = false }
    }

    static func isCommandAlone(_ flags: NSEvent.ModifierFlags) -> Bool {
        flags.intersection([.command, .shift, .option, .control]) == .command
    }
}

//* feeds a CommandKeyHold from the window this sits in
struct CommandKeyMonitor: NSViewRepresentable {
    let hold: CommandKeyHold
    let isEnabled: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(hold: hold)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        view.isHidden = true
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.setMonitoring(enabled: isEnabled, for: nsView)
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.stopMonitoring()
    }

    final class Coordinator {
        private let hold: CommandKeyHold
        private var monitor: Any?

        init(hold: CommandKeyHold) {
            self.hold = hold
        }

        func setMonitoring(enabled: Bool, for view: NSView) {
            guard enabled else {
                stopMonitoring()
                return
            }
            guard monitor == nil else { return }

            monitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self, weak view] event in
                self?.hold.keysChanged {
                    guard let window = view?.window, window.isKeyWindow else { return false }
                    return CommandKeyHold.isCommandAlone(NSEvent.modifierFlags)
                }
                return event
            }
        }

        func stopMonitoring() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
            // SwiftUI may be in the middle of an update here, which can't take a state change
            Task { [hold] in hold.stop() }
        }
    }
}
