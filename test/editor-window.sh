#!/bin/sh
set -eu
cd "$(dirname "$0")/../claudia-cooks"

# launches into the editor the way a saved library does, where a second editor would lock the split view's width
{
    cat App/AppWindowMetrics.swift
    printf 'import AppKit\nimport SwiftUI\n'
    cat Views/FrameworkBuildScreenLayout.swift
    sed -n "/^private struct BuilderMinimumWindowSize/,/^}/p" Views/ContentView.swift
    cat <<'SWIFT'

@MainActor final class Counts {
    static var editorsBuilt = 0
}

struct Editor: View {

    var body: some View {
        NavigationSplitView {
            Color.clear.navigationSplitViewColumnWidth(
                min: FrameworkBuildScreenLayout.sidebarMinWidth,
                ideal: FrameworkBuildScreenLayout.sidebarIdealWidth,
                max: FrameworkBuildScreenLayout.sidebarMaxWidth
            )
        } detail: {
            Color.clear
        }
        .onAppear { Counts.editorsBuilt += 1 }
    }
}

struct Root: View {
    @State private var mode = AppWindowMode.frameworkPicker
    let opensEditor: Bool

    var body: some View {
        Group {
            if mode == .builder {
                Editor()
            } else {
                Color.clear.frame(width: AppWindowMetrics.pickerSize.width, height: AppWindowMetrics.pickerSize.height)
            }
        }
        .modifier(BuilderMinimumWindowSize(mode: mode))
        .onAppear {
            if opensEditor { mode = .builder }
        }
    }
}

@MainActor func splitViews(in view: NSView) -> [NSSplitView] {
    (view as? NSSplitView).map { [$0] } ?? view.subviews.flatMap { splitViews(in: $0) }
}

@MainActor func open(_ opensEditor: Bool) -> (NSWindow, NSHostingView<Root>) {
    let host = NSHostingView(rootView: Root(opensEditor: opensEditor))
    let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: AppWindowMetrics.pickerSize),
        styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false
    )
    window.contentView = host
    settle(host)
    return (window, host)
}

@MainActor func settle(_ host: NSView) {
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    host.layoutSubtreeIfNeeded()
}

MainActor.assumeIsolated {
    _ = NSApplication.shared

    let (_, picker) = open(false)
    precondition(Counts.editorsBuilt == 0 && splitViews(in: picker).isEmpty, "the picker builds an editor")

    let label = NSHostingView(rootView: Text("Picker").modifier(BuilderMinimumWindowSize(mode: .frameworkPicker)))
    precondition(label.fittingSize.width < AppWindowMetrics.builderMinimumSize.width, "the picker takes the editor's minimum size")

    let (window, host) = open(true)
    precondition(Counts.editorsBuilt == 1, "launching into the editor built \(Counts.editorsBuilt) of them")
    let minimum = AppWindowMetrics.builderMinimumSize
    precondition(host.fittingSize.width >= minimum.width && host.fittingSize.height >= minimum.height, "the editor lost its minimum size")

    var widths = 0
    for width in Array(stride(from: 780, through: 1800, by: 60)) + [1120, 780] {
        window.setContentSize(NSSize(width: CGFloat(width), height: 720))
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        let splits = splitViews(in: host)
        precondition(splits.count == 1, "\(splits.count) split views in one window")
        let frame = splits[0].convert(splits[0].bounds, to: nil)
        precondition(abs(frame.minX) < 0.5 && abs(frame.width - CGFloat(width)) < 0.5, "at \(width) the split view runs from \(frame.minX) to \(frame.maxX)")
        widths += 1
    }
    print("editor window: built", Counts.editorsBuilt, "editor, split view fits", widths, "widths")
}
SWIFT
} | swift -
