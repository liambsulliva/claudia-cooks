//
//  NewRecipeView.swift
//  claudia-cooks-ios
//

import SwiftUI

struct NewRecipeView: View {
    let session: RecipeSessionController
    @Binding var path: [AppScreen]

    @State private var isChoosingFiles = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                BackButton(label: "Recipes")

                Heading("New recipe", size: 36, weight: 720)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 6)
                    .padding(.bottom, 14)

                LazyVGrid(columns: [GridItem(spacing: 10), GridItem()], spacing: 10) {
                    ForEach(RecipeFramework.allCases) { framework in
                        Button { start(framework) } label: { FrameworkCard(framework: framework) }
                            .buttonStyle(.plain)
                    }
                }

                importButton
                    .padding(.top, 10)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color.appBackground.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .fileImporter(
            isPresented: $isChoosingFiles,
            allowedContentTypes: RecipeSourceKind.contentTypes,
            allowsMultipleSelection: true
        ) { result in
            guard let files = try? result.get(), !files.isEmpty else { return }
            session.importFiles(files)
            path = [.recipe]
        }
    }

    private var importButton: some View {
        let shape = UnevenRoundedRectangle.leaf(8, 26)

        return Button { isChoosingFiles = true } label: {
            Text("Import a photo or file")
                .font(.body.weight(.semibold))
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
                .overlay {
                    shape.strokeBorder(Color.appText.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
                .contentShape(shape)
        }
        .buttonStyle(.press)
    }

    private func start(_ framework: RecipeFramework) {
        session.startRecipe(with: framework)
        path = [.recipe]
    }
}

private struct FrameworkCard: View {
    let framework: RecipeFramework

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Heading(framework.title, size: 22, weight: 680)
            Text(framework.dishExamples)
                .font(.footnote)
        }
        .foregroundStyle(Color.appInk)
        .multilineTextAlignment(.leading)
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 158, maxHeight: .infinity, alignment: .bottomLeading)
        .overlay(alignment: .topTrailing) {
            SolarIcon(framework.icon, size: 50)
                .foregroundStyle(Color.appInk)
                .padding(16)
                .accessibilityHidden(true)
        }
        .background {
            ZStack {
                Ellipse()
                    .fill(framework.curveColor.opacity(0.55))
                    .frame(width: 220, height: 110)
                    .offset(x: -60, y: 58)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                Ellipse()
                    .fill(framework.curveColor)
                    .frame(width: 180, height: 160)
                    .offset(x: 66, y: 46)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
        }
        .background(framework.accentColor)
        .clipShape(.leaf(8, 26))
        .contentShape(.leaf(8, 26))
        .accessibilityElement(children: .combine)
    }
}
