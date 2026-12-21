//
//  WindowChrome.swift
//  claudia-cooks
//

import AppKit
import SwiftUI

extension View {
    func windowChrome(mode: AppWindowMode) -> some View {
        modifier(WindowChromeModifier(mode: mode))
    }

    //* paints the window this view sits in with the theme's window colour, for a window with no chrome of its own
    func themedWindowBackground() -> some View {
        modifier(ThemedWindowBackgroundModifier())
    }
}

private struct ThemedWindowBackgroundModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.background(
            ThemedWindowBackground(themeID: ThemeStore.shared.selection.active.id)
        )
    }
}

private final class WindowObserverView: NSView {
    var onWindowChange: ((NSWindow) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            onWindowChange?(window)
        }
    }
}

private struct ThemedWindowBackground: NSViewRepresentable {
    // a new theme reruns updateNSView, which repaints the window colour
    let themeID: String

    func makeNSView(context: Context) -> WindowObserverView {
        let view = WindowObserverView(frame: .zero)
        view.isHidden = true
        view.onWindowChange = { window in
            window.backgroundColor = .appBackground
        }
        return view
    }

    func updateNSView(_ nsView: WindowObserverView, context: Context) {
        DispatchQueue.main.async {
            nsView.window?.backgroundColor = .appBackground
        }
    }
}

private struct WindowChromeModifier: ViewModifier {
    let mode: AppWindowMode

    func body(content: Content) -> some View {
        content.background(
            WindowChromeConfigurator(mode: mode, themeID: ThemeStore.shared.selection.active.id)
        )
    }
}

private final class WindowSizeDelegate: NSObject, NSWindowDelegate {
    var mode: AppWindowMode = .frameworkPicker

    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        switch mode {
        case .frameworkPicker:
            return contentFrameSize(for: AppWindowMetrics.pickerSize, in: sender)
        case .builder:
            let minimumFrame = contentFrameSize(
                for: AppWindowMetrics.builderMinimumSize,
                in: sender
            )
            return NSSize(
                width: max(frameSize.width, minimumFrame.width),
                height: max(frameSize.height, minimumFrame.height)
            )
        }
    }

    private func contentFrameSize(for contentSize: CGSize, in window: NSWindow) -> NSSize {
        let content = NSSize(width: contentSize.width, height: contentSize.height)
        return window.frameRect(forContentRect: NSRect(origin: .zero, size: content)).size
    }
}

private struct WindowChromeConfigurator: NSViewRepresentable {
    let mode: AppWindowMode
    // a new theme reruns updateNSView, which repaints the window colour
    let themeID: String

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> WindowObserverView {
        let view = WindowObserverView(frame: .zero)
        view.isHidden = true
        return view
    }

    func updateNSView(_ nsView: WindowObserverView, context: Context) {
        let coordinator = context.coordinator
        let configure: (NSWindow) -> Void = { window in
            let modeChanged = coordinator.lastMode != mode
            coordinator.resizeDelegate.mode = mode

            if window.delegate !== coordinator.resizeDelegate {
                window.delegate = coordinator.resizeDelegate
            }

            apply(mode: mode, to: window, animateTransition: modeChanged)
            coordinator.lastMode = mode
        }

        nsView.onWindowChange = configure
        DispatchQueue.main.async {
            guard let window = nsView.window else {
                return
            }
            configure(window)
        }
    }

    private func apply(mode: AppWindowMode, to window: NSWindow, animateTransition: Bool) {
        window.backgroundColor = .appBackground

        switch mode {
        case .frameworkPicker:
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none

            var styleMask = window.styleMask
            styleMask.remove(.resizable)
            styleMask.insert(.fullSizeContentView)
            window.styleMask = styleMask

            let size = AppWindowMetrics.pickerSize
            let fixedSize = NSSize(width: size.width, height: size.height)
            window.minSize = fixedSize
            window.maxSize = fixedSize
            window.contentMinSize = fixedSize

            if animateTransition {
                animateWindow(window, toContentSize: fixedSize)
            }

        case .builder:
            window.titlebarAppearsTransparent = false
            window.titlebarSeparatorStyle = .automatic

            var styleMask = window.styleMask
            styleMask.insert(.resizable)
            window.styleMask = styleMask

            let minSize = AppWindowMetrics.builderMinimumSize
            let minimum = NSSize(width: minSize.width, height: minSize.height)
            window.minSize = minimum
            window.contentMinSize = minimum
            window.maxSize = NSSize(
                width: CGFloat.greatestFiniteMagnitude,
                height: CGFloat.greatestFiniteMagnitude
            )

            let contentSize = window.contentLayoutRect.size
            let targetSize = animateTransition ? AppWindowMetrics.builderDefaultSize : minSize
            if contentSize.width < targetSize.width || contentSize.height < targetSize.height {
                animateWindow(
                    window,
                    toContentSize: NSSize(
                        width: max(contentSize.width, targetSize.width),
                        height: max(contentSize.height, targetSize.height)
                    )
                )
            }
        }
    }

    private func animateWindow(_ window: NSWindow, toContentSize size: NSSize) {
        var frame = window.frame
        let newFrame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin.y += frame.size.height - newFrame.size.height
        frame.size = newFrame.size
        window.setFrame(frame, display: true, animate: true)
    }

    final class Coordinator {
        var lastMode: AppWindowMode?
        let resizeDelegate = WindowSizeDelegate()
    }
}
