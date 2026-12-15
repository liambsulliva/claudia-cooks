//
//  HorizontalArrowKeyMonitor.swift
//  claudia-cooks
//

import AppKit
import SwiftUI

/// Handles unmodified arrow keys for the key window, unless a text field is focused.
struct HorizontalArrowKeyMonitor: NSViewRepresentable {
    var isEnabled: Bool
    var axis: Axis = .horizontal
    let onPrevious: () -> Void
    let onNext: () -> Void

    init(
        isEnabled: Bool,
        axis: Axis = .horizontal,
        onLeftArrow: @escaping () -> Void,
        onRightArrow: @escaping () -> Void
    ) {
        self.isEnabled = isEnabled
        self.axis = axis
        self.onPrevious = onLeftArrow
        self.onNext = onRightArrow
    }

    init(
        isEnabled: Bool,
        onUpArrow: @escaping () -> Void,
        onDownArrow: @escaping () -> Void
    ) {
        self.isEnabled = isEnabled
        self.axis = .vertical
        self.onPrevious = onUpArrow
        self.onNext = onDownArrow
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(axis: axis, onPrevious: onPrevious, onNext: onNext)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        view.isHidden = true
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.axis = axis
        context.coordinator.onPrevious = onPrevious
        context.coordinator.onNext = onNext
        context.coordinator.setMonitoring(enabled: isEnabled, for: nsView)
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.stopMonitoring()
    }

    final class Coordinator {
        var axis: Axis
        var onPrevious: () -> Void
        var onNext: () -> Void
        private var monitor: Any?

        init(axis: Axis, onPrevious: @escaping () -> Void, onNext: @escaping () -> Void) {
            self.axis = axis
            self.onPrevious = onPrevious
            self.onNext = onNext
        }

        func setMonitoring(enabled: Bool, for view: NSView) {
            guard enabled else {
                stopMonitoring()
                return
            }

            guard monitor == nil else {
                return
            }

            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else {
                    return event
                }

                guard Self.shouldHandle(event, for: view, axis: self.axis) else {
                    return event
                }

                let prevKey = self.axis == .horizontal ? Self.leftArrowKeyCode : Self.upArrowKeyCode
                let nextKey = self.axis == .horizontal ? Self.rightArrowKeyCode : Self.downArrowKeyCode

                switch event.keyCode {
                case prevKey:
                    onPrevious()
                    return nil
                case nextKey:
                    onNext()
                    return nil
                default:
                    return event
                }
            }
        }

        func stopMonitoring() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        private static let leftArrowKeyCode: UInt16 = 123
        private static let rightArrowKeyCode: UInt16 = 124
        private static let downArrowKeyCode: UInt16 = 125
        private static let upArrowKeyCode: UInt16 = 126

        private static func shouldHandle(_ event: NSEvent, for view: NSView, axis: Axis) -> Bool {
            guard event.modifierFlags.intersection([.command, .option, .control]).isEmpty else {
                return false
            }

            guard view.window === NSApp.keyWindow else {
                return false
            }

            guard !isTextInputFocused() else {
                return false
            }

            if axis == .horizontal {
                return event.keyCode == leftArrowKeyCode || event.keyCode == rightArrowKeyCode
            }
            return event.keyCode == upArrowKeyCode || event.keyCode == downArrowKeyCode
        }

        private static func isTextInputFocused() -> Bool {
            guard let responder = NSApp.keyWindow?.firstResponder else {
                return false
            }

            return responder is NSTextView || responder is NSTextField
        }
    }
}
