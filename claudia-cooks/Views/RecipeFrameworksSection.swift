//
//  RecipeFrameworksSection.swift
//  claudia-cooks
//

import SwiftUI

struct RecipeFrameworksSection: View {
    var onClose: (() -> Void)?
    var onChooseFile: (() -> Void)?
    //* why the last file didn't import, in place of the hint
    var importFailure: String?
    let onSelect: (RecipeFramework) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            header

            ViewThatFits(in: .vertical) {
                cards(compact: false)
                cards(compact: true)

                ScrollView {
                    cards(compact: true)
                }
                .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            }

            if let onChooseFile {
                HStack(spacing: 12) {
                    Text(importFailure ?? "Or drop in a recipe as a PDF, Markdown file or photo.")
                        .font(.callout)
                        .foregroundStyle(importFailure == nil ? Color.appSecondaryText : Color.red)

                    Button("Choose File…", action: onChooseFile)
                        .clickablePointer()
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            Text("Recipe Frameworks")
                .font(.largeTitle)
                .fontWeight(.bold)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let onClose {
                Button(action: onClose) {
                    Label("Close", systemImage: "xmark")
                        .labelStyle(.iconOnly)
                        .font(.headline)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.glass)
                .clickablePointer()
                .buttonBorderShape(.circle)
                .keyboardShortcut(.cancelAction)
                .help("Close (Esc)")
            }
        }
    }

    private func cards(compact: Bool) -> some View {
        let spacing: CGFloat = compact ? 12 : 20
        let frameworks = RecipeFramework.allCases
        let columns = 3

        return GlassEffectContainer(spacing: spacing) {
            Grid(horizontalSpacing: spacing, verticalSpacing: spacing) {
                ForEach(Array(stride(from: 0, to: frameworks.count, by: columns)), id: \.self) { start in
                    GridRow {
                        ForEach(frameworks[start..<min(start + columns, frameworks.count)]) { framework in
                            Button {
                                onSelect(framework)
                            } label: {
                                FrameworkCardButton(framework: framework, compact: compact)
                            }
                            .buttonStyle(.plain)
                            .clickablePointer()
                        }
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

#Preview {
    RecipeFrameworksSection { _ in }
        .padding()
        .frame(width: 800)
}
