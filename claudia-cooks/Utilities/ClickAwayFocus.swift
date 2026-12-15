//
//  ClickAwayFocus.swift
//  claudia-cooks
//

import AppKit
import SwiftUI
import WebKit

//! AppKit leaves a text field focused when a click lands on plain content, so this monitor gives the focus up
enum ClickAwayFocus {
    private static var monitor: Any?

    static func install() {
        guard monitor == nil else {
            return
        }

        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            releaseFocusIfNeeded(for: event)
            return event
        }
    }

    private static func releaseFocusIfNeeded(for event: NSEvent) {
        let location = event.locationInWindow
        guard let window = event.window,
              let contentView = window.contentView,
              let focused = textInput(containing: window.firstResponder as? NSView),
              location.y <= window.contentLayoutRect.maxY else {
            return
        }

        let hitPoint = contentView.superview?.convert(location, from: nil) ?? location
        guard textInput(containing: contentView.hitTest(hitPoint)) == nil else {
            return
        }

        let focusedFrame = focused.convert(focused.bounds, to: nil)
        let staysFocused = focusRegions(in: contentView).contains { region in
            region.contains(location) && region.intersects(focusedFrame)
        }
        if !staysFocused {
            window.makeFirstResponder(nil)
        }
    }

    private static func textInput(containing view: NSView?) -> NSView? {
        var current = view
        while let candidate = current {
            if candidate is NSTextField || candidate is WKWebView {
                return candidate
            }
            if let textView = candidate as? NSTextView, !textView.isFieldEditor {
                return textView.enclosingScrollView ?? textView
            }
            current = candidate.superview
        }
        return nil
    }

    private static func focusRegions(in view: NSView) -> [NSRect] {
        let own = view is TextFocusRegion.RegionView ? [view.convert(view.bounds, to: nil)] : []
        return own + view.subviews.flatMap(focusRegions)
    }
}

private struct TextFocusRegion: NSViewRepresentable {
    func makeNSView(context: Context) -> RegionView {
        RegionView()
    }

    func updateNSView(_ nsView: RegionView, context: Context) {}

    final class RegionView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }
    }
}

extension View {
    //* a click anywhere inside this view leaves its text field focused
    func keepsTextFocus() -> some View {
        background(TextFocusRegion())
    }
}
