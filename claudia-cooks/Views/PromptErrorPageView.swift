//
//  PromptErrorPageView.swift
//  claudia-cooks
//

import SwiftUI

struct FramedPromptErrorPage: View {
    let error: RecipePromptError

    var body: some View {
        PromptErrorPageView(error: error)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(PromptErrorPageView.red.opacity(0.28), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct PromptErrorPageView: View {
    let error: RecipePromptError

    static let red = Color(red: 0.824, green: 0.29, blue: 0.294)
    private static let deepRed = Color(red: 0.6, green: 0.13, blue: 0.14)
    private static let wash = Color(red: 1, green: 0.965, blue: 0.962)

    var body: some View {
        ZStack {
            Self.wash

            VStack(spacing: 16) {
                SolarIcon("solar-danger-triangle", size: 32)
                    .foregroundStyle(Self.red)

                VStack(spacing: 6) {
                    Text(error.title)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Self.deepRed)

                    Text(error.localizedDescription)
                        .font(.subheadline)
                        .foregroundStyle(Self.deepRed.opacity(0.8))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 220)
                }
            }
            .padding(32)
            .accessibilityElement(children: .combine)
        }
    }
}

#Preview {
    FramedPromptErrorPage(error: .unreadable)
        .frame(width: 420, height: 520)
}
