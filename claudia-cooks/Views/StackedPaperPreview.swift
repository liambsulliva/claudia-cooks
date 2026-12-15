//
//  StackedPaperPreview.swift
//  claudia-cooks
//

import SwiftUI

struct PaperSheet: Identifiable, Equatable {
    let id: UUID
    let markdown: String?
    let isBlank: Bool
    let framework: RecipeFramework
}

struct StackedPaperPreview: View {
    let sheets: [PaperSheet]
    let selectedSheetID: UUID
    var covered: CGFloat = 0
    let isGenerating: Bool
    var hasStaleSelections: Bool = false
    var promptError: RecipePromptError? = nil
    var pendingDiff: RecipeEditPendingDiff? = nil
    var onMarkdownChange: ((UUID, String) -> Void)?
    var onAcceptPendingChange: ((UUID) -> Void)?
    var onDenyPendingChange: ((UUID) -> Void)?
    var onPendingDiffMarkdownChange: ((PendingDiffMarkdownUpdate) -> Void)?
    var recipeEditUndoManager: UndoManager?
    var recipeEditReviewUndoRevision: Int = 0
    var onAcceptAllPendingChanges: (() -> Void)?
    var onRegenerateStale: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasRaisedStack = false

    private let maxStackDepth = 7

    private var orderedSheets: [PaperSheet] {
        let selected = sheets.filter { $0.id == selectedSheetID }
        let background = sheets.filter { $0.id != selectedSheetID }
        return Array(background.suffix(maxStackDepth)) + selected
    }

    var body: some View {
        GeometryReader { geometry in
            let layout = FrameworkBuildScreenLayout.paper(
                size: geometry.size,
                depth: max(orderedSheets.count - 1, 0),
                hasActions: pendingDiff?.hasChanges == true || (hasStaleSelections && !isGenerating),
                covered: covered
            )

            ZStack(alignment: .bottomTrailing) {
                ForEach(Array(orderedSheets.enumerated()), id: \.element.id) { index, sheet in
                    let depthFromTop = orderedSheets.count - index - 1
                    let isActive = sheet.id == selectedSheetID
                    let isDimmedBackground = !isActive && (isGenerating || pendingDiff?.hasChanges == true)

                    paperView(for: sheet, isActive: isActive)
                        .frame(width: layout.width, height: layout.height)
                        .scaleEffect(FrameworkBuildScreenLayout.sheetScale(depth: depthFromTop), anchor: .bottomTrailing)
                        .rotationEffect(.degrees(FrameworkBuildScreenLayout.sheetAngle(depth: depthFromTop, step: layout.step)))
                        .offset(
                            x: -CGFloat(depthFromTop) * layout.step,
                            y: CGFloat(depthFromTop) * layout.step * 0.4
                        )
                        .opacity(isDimmedBackground ? 0.72 : 1.0)
                        .saturation(isDimmedBackground ? 0.85 : 1.0)
                        .zIndex(Double(index))
                        .shadow(
                            color: .black.opacity(isActive ? 0.20 : 0.10),
                            radius: isActive ? 34 : 14,
                            x: 0,
                            y: isActive ? 16 : 8
                        )
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .asymmetric(
                                    insertion: .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.96)),
                                    removal: .opacity.combined(with: .scale(scale: 0.96))
                                )
                        )
                }

                if isGenerating {
                    generatingBadge
                        .padding(.trailing, 22)
                        .padding(.bottom, min(layout.height - covered - 48, 28) + covered)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                        .zIndex(Double(orderedSheets.count) + 1)
                }

                if pendingDiff?.hasChanges == true {
                    acceptAllChangesButton
                        .frame(width: layout.width, height: layout.height, alignment: .topLeading)
                        .offset(y: -40)
                        .zIndex(Double(orderedSheets.count) + 2)
                } else if hasStaleSelections, !isGenerating {
                    staleSelectionsPill
                        .frame(width: layout.width, height: layout.height, alignment: .topLeading)
                        .offset(y: -40)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                        .zIndex(Double(orderedSheets.count) + 2)
                }
            }
            .padding(.leading, layout.overhang)
            .padding(.top, layout.actions)
            .padding(.bottom, layout.drop)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, hasRaisedStack || reduceMotion ? 0 : -110)
            .animation(nil, value: layout.width)
            .animation(nil, value: layout.height)
            .animation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.08), value: stackAnimationKey)
            .animation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.08), value: hasRaisedStack)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: hasStaleSelections)
            .onAppear {
                if reduceMotion {
                    hasRaisedStack = true
                } else {
                    hasRaisedStack = false
                    withAnimation(.spring(duration: 0.24, bounce: 0.08).delay(0.04)) {
                        hasRaisedStack = true
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func paperView(for sheet: PaperSheet, isActive: Bool) -> some View {
        Group {
            if isActive, let promptError {
                FramedMarkdownPreview(
                    markdown: RecipeMarkdownRenderer.render(error: promptError),
                    framework: sheet.framework,
                    isInteractive: false
                )
            } else if let markdown = sheet.markdown {
                FramedMarkdownPreview(
                    markdown: markdown,
                    framework: sheet.framework,
                    pendingDiff: isActive ? pendingDiff : nil,
                    isInteractive: isActive && !isGenerating,
                    onMarkdownChange: isActive && !isGenerating && pendingDiff == nil ? { updatedMarkdown in
                        onMarkdownChange?(sheet.id, updatedMarkdown)
                    } : nil,
                    onPendingDiffMarkdownChange: isActive && !isGenerating && pendingDiff != nil ? { update in
                        onPendingDiffMarkdownChange?(update)
                    } : nil,
                    onAcceptPendingChange: isActive ? { changeID in
                        onAcceptPendingChange?(changeID)
                    } : nil,
                    onDenyPendingChange: isActive ? { changeID in
                        onDenyPendingChange?(changeID)
                    } : nil,
                    recipeEditUndoManager: isActive ? recipeEditUndoManager : nil,
                    recipeEditReviewUndoRevision: recipeEditReviewUndoRevision
                )
            } else if isActive, let pendingDiff, pendingDiff.hasChanges {
                FramedMarkdownPreview(
                    markdown: "",
                    framework: sheet.framework,
                    pendingDiff: pendingDiff,
                    isInteractive: !isGenerating,
                    onPendingDiffMarkdownChange: !isGenerating ? { update in
                        onPendingDiffMarkdownChange?(update)
                    } : nil,
                    onAcceptPendingChange: { changeID in
                        onAcceptPendingChange?(changeID)
                    },
                    onDenyPendingChange: { changeID in
                        onDenyPendingChange?(changeID)
                    },
                    recipeEditUndoManager: recipeEditUndoManager,
                    recipeEditReviewUndoRevision: recipeEditReviewUndoRevision
                )
            } else {
                FramedBlankPagePreview(framework: sheet.framework)
            }
        }
        .padding(.bottom, max(0, covered - 6))
        .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    Color.black.opacity(isActive ? 0.14 : 0.08),
                    lineWidth: 0.5
                )
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topTrailing) {
            if isActive {
                Circle()
                    .fill(sheet.framework.accentColor)
                    .frame(width: 8, height: 8)
                    .padding(18)
                    .transition(.scale.combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .allowsHitTesting(isActive)
    }

    private var generatingBadge: some View {
        Label("Updating recipe", systemImage: "sparkles")
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .glassEffect(.regular, in: Capsule())
            .overlay {
                Capsule()
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
                    .allowsHitTesting(false)
            }
    }

    private var staleSelectionsPill: some View {
        HStack(spacing: 8) {
            Label("Selections changed", systemImage: "circle.badge.exclamationmark")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)

            Button("Regenerate") {
                onRegenerateStale?()
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.mini)
        }
        .padding(.leading, 10)
        .padding(.trailing, 5)
        .padding(.vertical, 4)
        .glassEffect(.regular, in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
                .allowsHitTesting(false)
        }
    }

    private var acceptAllChangesButton: some View {
        Button(action: { onAcceptAllPendingChanges?() }) {
            Label("Accept All Changes", systemImage: "checkmark.circle.fill")
                .font(.caption.weight(.semibold))
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
    }

    private var stackAnimationKey: String {
        orderedSheets.map(\.id.uuidString).joined(separator: "-") + "-\(selectedSheetID.uuidString)-\(isGenerating)"
    }
}

#Preview {
    let selectedID = UUID()

    StackedPaperPreview(
        sheets: [
            PaperSheet(id: UUID(), markdown: nil, isBlank: true, framework: .bowls),
            PaperSheet(id: UUID(), markdown: nil, isBlank: true, framework: .soups),
            PaperSheet(id: selectedID, markdown: nil, isBlank: true, framework: .handhelds)
        ],
        selectedSheetID: selectedID,
        isGenerating: true
    )
    .frame(width: 520, height: 680)
}
