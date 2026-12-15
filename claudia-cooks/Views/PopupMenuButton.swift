//
//  PopupMenuButton.swift
//  claudia-cooks
//

import AppKit
import SwiftUI

struct PopupMenuItem<Value: Hashable> {
    let value: Value
    let title: String
}

//! NSMenu freezes hover and cursors while it is open, so this menu is a child panel
struct PopupMenuButton<Value: Hashable, Label: View>: View {
    let items: [PopupMenuItem<Value>]
    @Binding var selection: Value
    @Binding var isPresented: Bool
    var tint: Color = .accentColor
    var edge: PopupMenuEdge = .bottom
    @ViewBuilder let label: () -> Label

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var anchorFrame: CGRect = .zero

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            label()
        }
        .background {
            PopupMenuPresenter(
                isPresented: $isPresented,
                titles: items.map(\.title),
                selectedIndex: items.firstIndex { $0.value == selection },
                tint: tint,
                edge: edge,
                reduceMotion: reduceMotion,
                anchorFrame: anchorFrame,
                onSelect: select
            )
            .accessibilityHidden(true)
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { anchorFrame = $0 }
        .onChange(of: isEnabled) { _, isEnabled in
            if !isEnabled {
                isPresented = false
            }
        }
    }

    private func select(_ index: Int) {
        guard items.indices.contains(index), items[index].value != selection else {
            return
        }

        selection = items[index].value
    }
}

@Observable
private final class PopupMenuState {
    var titles: [String] = []
    var selectedIndex: Int?
    var highlightedIndex: Int?
    var tint: Color = .accentColor
    var keyboardMoves = 0
}

private struct PopupMenuPresenter: NSViewRepresentable {
    @Binding var isPresented: Bool
    let titles: [String]
    let selectedIndex: Int?
    let tint: Color
    let edge: PopupMenuEdge
    let reduceMotion: Bool
    // unread, a change reruns updateNSView so the menu follows its button
    let anchorFrame: CGRect
    let onSelect: (Int) -> Void

    func makeCoordinator() -> PopupMenuController {
        PopupMenuController()
    }

    func makeNSView(context: Context) -> AnchorView {
        AnchorView()
    }

    func updateNSView(_ nsView: AnchorView, context: Context) {
        let controller = context.coordinator
        controller.anchor = nsView
        controller.onSelect = onSelect
        controller.onDismiss = { isPresented = false }
        controller.edge = edge
        controller.reduceMotion = reduceMotion
        controller.update(titles: titles, selectedIndex: selectedIndex, tint: tint, isPresented: isPresented)
    }

    static func dismantleNSView(_ nsView: AnchorView, coordinator: PopupMenuController) {
        coordinator.close(animated: false)
    }

    final class AnchorView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }
    }
}

private final class PopupMenuController: NSObject {
    weak var anchor: NSView?
    var onSelect: (Int) -> Void = { _ in }
    var onDismiss: () -> Void = {}
    var edge = PopupMenuEdge.bottom
    var reduceMotion = false

    private let state = PopupMenuState()
    private var menuPanel: PopupMenuPanel?
    private var shadowPanel: PopupMenuPanel?
    private var monitors: [Any] = []
    private var isWanted = false
    private var isPointerInside = false

    private static let shadowMargin: CGFloat = 48
    private static let rowChromeWidth: CGFloat = 54
    private static let fadeDuration = 0.1

    private enum KeyCode {
        static let returnKey: UInt16 = 36
        static let tab: UInt16 = 48
        static let escape: UInt16 = 53
        static let keypadEnter: UInt16 = 76
        static let downArrow: UInt16 = 125
        static let upArrow: UInt16 = 126
    }

    func update(titles: [String], selectedIndex: Int?, tint: Color, isPresented: Bool) {
        if state.titles != titles {
            state.titles = titles
        }
        if state.selectedIndex != selectedIndex {
            state.selectedIndex = selectedIndex
        }
        if state.tint != tint {
            state.tint = tint
        }

        isWanted = isPresented
        guard isPresented else {
            close(animated: true)
            return
        }

        // the anchor view takes its new frame after this update pass
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isWanted else {
                return
            }

            if self.menuPanel == nil {
                self.open()
            } else {
                self.position()
            }
        }
    }

    func close(animated: Bool) {
        guard let menuPanel, let shadowPanel else {
            return
        }

        isWanted = false
        self.menuPanel = nil
        self.shadowPanel = nil
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        NotificationCenter.default.removeObserver(self)
        menuPanel.ignoresMouseEvents = true
        if isPointerInside {
            isPointerInside = false
            NSCursor.arrow.set()
        }

        let remove = {
            shadowPanel.removeChildWindow(menuPanel)
            shadowPanel.parent?.removeChildWindow(shadowPanel)
            menuPanel.orderOut(nil)
            shadowPanel.orderOut(nil)
        }
        guard animated, !reduceMotion else {
            remove()
            return
        }

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Self.fadeDuration
            menuPanel.animator().alphaValue = 0
            shadowPanel.animator().alphaValue = 0
        }, completionHandler: remove)
    }

    private func open() {
        guard let window = anchor?.window, !state.titles.isEmpty else {
            onDismiss()
            return
        }

        state.highlightedIndex = state.selectedIndex

        let menuView = PopupMenuHostingView(
            rootView: PopupMenuList(state: state) { [weak self] index in
                self?.select(index)
            }
        )
        menuView.sizingOptions = []
        //! pointerStyle may skip a panel that can't become key, so set the cursor here too
        menuView.addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited, .mouseMoved],
            owner: self
        ))
        let shadowView = NSHostingView(rootView: PopupMenuShadow(margin: Self.shadowMargin))
        shadowView.sizingOptions = []

        let menuPanel = PopupMenuPanel(contentView: menuView, appearance: window.effectiveAppearance)
        let shadowPanel = PopupMenuPanel(contentView: shadowView, appearance: window.effectiveAppearance)
        shadowPanel.ignoresMouseEvents = true
        self.menuPanel = menuPanel
        self.shadowPanel = shadowPanel
        position()

        let fades = !reduceMotion
        menuPanel.alphaValue = fades ? 0 : 1
        shadowPanel.alphaValue = fades ? 0 : 1
        window.addChildWindow(shadowPanel, ordered: .above)
        shadowPanel.addChildWindow(menuPanel, ordered: .above)
        if fades {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Self.fadeDuration
                menuPanel.animator().alphaValue = 1
                shadowPanel.animator().alphaValue = 1
            }
        }

        installMonitors()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(dismiss), name: NSWindow.didResignKeyNotification, object: window)
        center.addObserver(self, selector: #selector(dismiss), name: NSWindow.willCloseNotification, object: window)
        center.addObserver(self, selector: #selector(dismiss), name: NSApplication.didResignActiveNotification, object: nil)
    }

    private func position() {
        guard let anchor, let window = anchor.window, let menuPanel, let shadowPanel else {
            return
        }

        let anchorFrame = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let font = NSFont.systemFont(
            ofSize: NSFont.preferredFont(forTextStyle: .callout).pointSize,
            weight: .semibold
        )
        let widestTitle = state.titles
            .map { ($0 as NSString).size(withAttributes: [.font: font]).width }
            .max() ?? 0
        let placement = PopupMenuPlacement(
            anchor: anchorFrame,
            screen: window.screen?.visibleFrame ?? window.frame,
            rowCount: state.titles.count,
            contentWidth: widestTitle.rounded(.up) + Self.rowChromeWidth,
            preferredEdge: edge
        )

        menuPanel.setFrame(placement.frame, display: true)
        shadowPanel.setFrame(
            placement.frame.insetBy(dx: -Self.shadowMargin, dy: -Self.shadowMargin),
            display: true
        )
    }

    private func installMonitors() {
        let pointerEvents: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        monitors = [
            NSEvent.addLocalMonitorForEvents(matching: pointerEvents) { [weak self] event in
                self?.handlePointer(event)
                return event
            },
            NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.handleKey(event) == true ? nil : event
            },
        ].compactMap { $0 }
    }

    private func handlePointer(_ event: NSEvent) {
        guard event.window !== menuPanel else {
            return
        }

        if event.type == .scrollWheel {
            // ignore momentum from a scroll that ended before the menu opened
            guard event.phase == .began || (event.phase.isEmpty && event.momentumPhase.isEmpty) else {
                return
            }
        } else if let anchor, event.window === anchor.window,
                  anchor.convert(anchor.bounds, to: nil).contains(event.locationInWindow) {
            // the button closes its own menu
            return
        }

        dismiss()
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
              NSTextInputContext.current?.client.hasMarkedText() != true else {
            return false
        }

        switch event.keyCode {
        case KeyCode.upArrow:
            moveHighlight(by: -1)
        case KeyCode.downArrow:
            moveHighlight(by: 1)
        case KeyCode.returnKey, KeyCode.keypadEnter:
            if let index = state.highlightedIndex {
                select(index)
            } else {
                dismiss()
            }
        case KeyCode.escape:
            dismiss()
        case KeyCode.tab:
            dismiss()
            return false
        default:
            return false
        }
        return true
    }

    private func moveHighlight(by step: Int) {
        let last = state.titles.count - 1
        if let current = state.highlightedIndex ?? state.selectedIndex {
            state.highlightedIndex = min(max(current + step, 0), last)
        } else {
            state.highlightedIndex = step > 0 ? 0 : last
        }
        state.keyboardMoves += 1
    }

    private func select(_ index: Int) {
        onSelect(index)
        dismiss()
    }

    @objc private func dismiss() {
        close(animated: true)
        onDismiss()
    }

    @objc(mouseEntered:) private func pointerEntered(_ event: NSEvent) {
        isPointerInside = true
        NSCursor.pointingHand.set()
    }

    @objc(mouseMoved:) private func pointerMoved(_ event: NSEvent) {
        isPointerInside = true
        NSCursor.pointingHand.set()
    }

    @objc(mouseExited:) private func pointerExited(_ event: NSEvent) {
        isPointerInside = false
        NSCursor.arrow.set()
    }
}

//* never becomes key, so the window under it keeps text focus, hover and cursors
private final class PopupMenuPanel: NSPanel {
    init(contentView: NSView, appearance: NSAppearance) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        self.contentView = contentView
        self.appearance = appearance
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
    }

    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }
}

private final class PopupMenuHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

private struct PopupMenuList: View {
    let state: PopupMenuState
    let onSelect: (Int) -> Void

    var body: some View {
        let menuShape = RoundedRectangle(cornerRadius: 12, style: .continuous)

        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    ForEach(Array(state.titles.enumerated()), id: \.offset) { index, title in
                        Button {
                            onSelect(index)
                        } label: {
                            row(title, index: index)
                        }
                        .buttonStyle(.plain)
                        .clickablePointer()
                        .accessibilityAddTraits(index == state.selectedIndex ? [.isButton, .isSelected] : .isButton)
                        .id(index)
                    }
                }
                .padding(.vertical, PopupMenuPlacement.verticalPadding)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onAppear {
                if let selectedIndex = state.selectedIndex {
                    proxy.scrollTo(selectedIndex, anchor: .center)
                }
            }
            .onChange(of: state.keyboardMoves) {
                if let highlightedIndex = state.highlightedIndex {
                    proxy.scrollTo(highlightedIndex)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(menuShape)
        .glassEffect(.regular, in: menuShape)
        .overlay {
            menuShape
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
                .allowsHitTesting(false)
        }
        .environment(\.appearsActive, true)
    }

    private func row(_ title: String, index: Int) -> some View {
        let isSelected = index == state.selectedIndex

        return HStack(spacing: 8) {
            Text(title)
                .font(.callout.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 8)

            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(state.tint)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: PopupMenuPlacement.rowHeight)
        .contentShape(Rectangle())
        .background {
            if index == state.highlightedIndex {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(state.tint.opacity(0.20))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
            }
        }
        // fires on pointer moves only, so keyboard scrolling keeps its own highlight
        .onContinuousHover { phase in
            switch phase {
            case .active:
                if state.highlightedIndex != index {
                    state.highlightedIndex = index
                }
            case .ended:
                if state.highlightedIndex == index {
                    state.highlightedIndex = nil
                }
            }
        }
    }
}

//! a shadow in the menu's own panel would swallow clicks around it, so it gets a panel that ignores the mouse
private struct PopupMenuShadow: View {
    let margin: CGFloat

    var body: some View {
        let menuShape = RoundedRectangle(cornerRadius: 12, style: .continuous)

        ZStack {
            menuShape
                .fill(.black)
                .shadow(color: .black.opacity(0.22), radius: 18, x: 0, y: 10)
            // cut the fill back out, so the glass above samples the window and not its own shadow
            menuShape
                .fill(.black)
                .blendMode(.destinationOut)
        }
        .padding(margin)
        .compositingGroup()
    }
}
