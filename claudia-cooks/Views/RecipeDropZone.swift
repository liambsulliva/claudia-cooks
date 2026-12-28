//
//  RecipeDropZone.swift
//  claudia-cooks
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension View {
    //* lights up while recipe files from outside the app are dragged over this view, and takes them on a drop
    func recipeDropZone(isEnabled: Bool = true, onDrop: @escaping ([URL]) -> Void) -> some View {
        modifier(RecipeDropZone(isEnabled: isEnabled, onDrop: onDrop))
    }
}

private struct RecipeDropZone: ViewModifier {
    let isEnabled: Bool
    let onDrop: ([URL]) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        content.overlay {
            ZStack {
                if isTargeted {
                    RecipeDropHighlight()
                        .transition(.opacity)
                }
                RecipeDropTarget(isEnabled: isEnabled, isTargeted: $isTargeted, onDrop: onDrop)
            }
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isTargeted)
        }
    }
}

struct RecipeDropHighlight: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

        ZStack {
            shape.fill(Color.blue.opacity(0.10))
            shape.strokeBorder(Color.blue.opacity(0.55), lineWidth: 18)
                .blur(radius: 22)
            shape.strokeBorder(Color.blue, style: StrokeStyle(lineWidth: 2, dash: [9, 7]))

            Text("Drop to import")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .frame(height: 40)
                .background(Color(red: 0, green: 0.376, blue: 0.875), in: .leafAction)
                .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
        }
        .clipShape(shape)
        .padding(10)
    }
}

private struct RecipeDropTarget: NSViewRepresentable {
    let isEnabled: Bool
    @Binding var isTargeted: Bool
    let onDrop: ([URL]) -> Void

    func makeNSView(context: Context) -> RecipeDropView { RecipeDropView() }

    func updateNSView(_ view: RecipeDropView, context: Context) {
        view.isEnabled = isEnabled
        view.onTarget = { isTargeted = $0 }
        view.onDrop = onDrop
    }
}

//! sits over the paper's web view and lets clicks through, since a web view under it would take the drag first
final class RecipeDropView: NSView {
    var isEnabled = true
    var onTarget: ((Bool) -> Void)?
    var onDrop: (([URL]) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL] + RecipePromisedFiles.types)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    //* a recipe dragged out of the sidebar has a source in this app, and isn't a file to import
    private func recipeFiles(in drag: NSDraggingInfo) -> [URL] {
        guard isEnabled, drag.draggingSource == nil else { return [] }
        let files = drag.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        return (files as? [URL] ?? []).filter { RecipeSourceKind(fileExtension: $0.pathExtension) != nil }
    }

    //* a photo from Photos, Mail or a browser has no file until the drop asks for one
    private func hasPromisedFiles(_ drag: NSDraggingInfo) -> Bool {
        isEnabled && drag.draggingSource == nil && RecipePromisedFiles.isOffered(on: drag.draggingPasteboard)
    }

    private func takes(_ drag: NSDraggingInfo) -> Bool { !recipeFiles(in: drag).isEmpty || hasPromisedFiles(drag) }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard takes(sender) else { return [] }
        onTarget?(true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        takes(sender) ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { onTarget?(false) }

    override func draggingEnded(_ sender: NSDraggingInfo) { onTarget?(false) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let files = recipeFiles(in: sender)
        onTarget?(false)
        if !files.isEmpty {
            onDrop?(files)
            return true
        }
        guard hasPromisedFiles(sender), let onDrop else { return false }
        return RecipePromisedFiles.receive(from: sender.draggingPasteboard, then: onDrop)
    }
}

extension RecipeSourceKind {
    static let contentTypes: [UTType] = [.pdf, .image] + ["md", "markdown"].compactMap { UTType(filenameExtension: $0) }
}

extension FocusedValues {
    //* opens the file picker of the window in front, for File > Import
    @Entry var chooseRecipeFiles: (() -> Void)?
}

struct RecipeImportCommands: Commands {
    @FocusedValue(\.chooseRecipeFiles) private var chooseRecipeFiles

    var body: some Commands {
        CommandGroup(replacing: .importExport) {
            Button("Import…") { chooseRecipeFiles?() }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(chooseRecipeFiles == nil)
        }
    }
}
