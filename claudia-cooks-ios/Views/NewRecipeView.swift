//
//  NewRecipeView.swift
//  claudia-cooks-ios
//

import SwiftUI

struct NewRecipeView: View {
    let session: RecipeSessionController
    //* runs once a recipe is started or imported, which is then the open one
    let onStart: () -> Void

    @Environment(\.horizontalSizeClass) private var widthClass

    var body: some View {
        Page(title: "New recipe", back: "Recipes") {
            FrameworkGrid(columns: widthClass == .regular ? 3 : 2, session: session, onStart: onStart)
        }
    }
}

struct FrameworkGrid: View {
    let columns: Int
    let session: RecipeSessionController
    let onStart: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(spacing: 10), count: columns), spacing: 10) {
                ForEach(RecipeFramework.allCases) { framework in
                    Button {
                        session.startRecipe(with: framework)
                        onStart()
                    } label: {
                        FrameworkCard(framework: framework)
                    }
                    .buttonStyle(.plain)
                }
            }

            ImportButton { files in
                session.importFiles(files)
                onStart()
            }
        }
    }
}

private struct FrameworkCard: View {
    let framework: RecipeFramework
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // large text would run under the icon in the corner
            if textSize.isAccessibilitySize { Color.clear.frame(height: 54) }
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
