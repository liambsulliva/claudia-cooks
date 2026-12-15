import AppKit
import SwiftUI

struct WindowScreenReader: NSViewRepresentable {
    @Binding var screenWidth: CGFloat

    func makeNSView(context: Context) -> ScreenView {
        let view = ScreenView()
        view.onChange = { width in
            if screenWidth != width { screenWidth = width }
        }
        return view
    }

    func updateNSView(_ nsView: ScreenView, context: Context) {}

    final class ScreenView: NSView {
        var onChange: ((CGFloat) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let window else { return }
            NotificationCenter.default.addObserver(
                self, selector: #selector(reportScreen), name: NSWindow.didChangeScreenNotification, object: window
            )
            NotificationCenter.default.addObserver(
                self, selector: #selector(reportScreen),
                name: NSApplication.didChangeScreenParametersNotification, object: nil
            )
            DispatchQueue.main.async { [weak self] in self?.reportScreen() }
        }

        @objc private func reportScreen() {
            guard let width = window?.screen?.frame.width else { return }
            onChange?(width)
        }
    }
}
