//
//  DiaryPastePanel.swift
//  claudia-cooks
//

import AppKit
import SwiftUI

//* a small window that stays over the browser, with each piece to paste
final class DiaryPastePanel: NSPanel {
    init(export: DiaryExport) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .floating
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        backgroundColor = .clear
        isOpaque = false

        let content = FirstClickHostingView(rootView: DiaryPasteCard(export: export))
        contentView = content
        setContentSize(content.fittingSize)
        if let screen = (NSApp.mainWindow?.screen ?? .main)?.visibleFrame {
            setFrameOrigin(NSPoint(x: screen.maxX - frame.width - 24, y: screen.minY + 24))
        }
    }

    override var canBecomeKey: Bool { true }
}

//* a click on Copy counts while the browser is in front
private final class FirstClickHostingView: NSHostingView<DiaryPasteCard> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct DiaryPasteCard: View {
    let export: DiaryExport

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            DiaryHeader(title: "Paste into MyFitnessPal", onClose: export.closePanel)

            ForEach(DiaryExport.Piece.allCases, id: \.self) { piece in
                Divider()
                HStack(spacing: 10) {
                    Text(piece.title)
                        .foregroundStyle(Color.appSecondaryText)
                        .frame(width: 78, alignment: .leading)
                    Text(piece == .ingredients ? "\(export.lineCount) \(export.lineCount == 1 ? "line" : "lines")" : export.text(of: piece))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    copyButton(piece)
                }
                .font(.system(size: 13))
            }
        }
        .padding(16)
        .frame(width: 380)
        .background {
            let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
            shape.fill(Color.appRaised)
                .overlay { shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5) }
        }
    }

    private func copyButton(_ piece: DiaryExport.Piece) -> some View {
        let isCopied = export.copied == piece

        return Button {
            export.copy(piece)
        } label: {
            Text(isCopied ? "Copied" : "Copy")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isCopied ? Color.appSecondaryText : .primary)
                .frame(width: 66, height: 26)
                .background(Color.primary.opacity(isCopied ? 0 : 0.1), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickablePointer()
        .accessibilityLabel("\(isCopied ? "Copied" : "Copy") \(piece.title.lowercased())")
    }
}

private extension DiaryExport.Piece {
    var title: String {
        switch self {
        case .ingredients: "Ingredients"
        case .name: "Name"
        case .servings: "Servings"
        }
    }
}
