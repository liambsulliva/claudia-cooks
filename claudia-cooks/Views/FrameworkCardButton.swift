//
//  FrameworkCardButton.swift
//  claudia-cooks
//

import SwiftUI

struct FrameworkCardButton: View {
    let framework: RecipeFramework
    var compact: Bool = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: compact ? 14 : 20, style: .continuous)

        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: framework.icon)
                .font(.system(size: compact ? 24 : 36, weight: .semibold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.primary, Color.appSecondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 8)

            VStack(alignment: .leading, spacing: 0) {
                Text(framework.title)
                    .font(.title2)
                    .fontWeight(.semibold)
                    .foregroundStyle(.primary)

                Text(framework.tagline)
                    .font(.subheadline)
                    .foregroundStyle(Color.appSecondaryText)

                Text(framework.dishExamples)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(compact ? 16 : 24)
        .frame(
            maxWidth: .infinity,
            minHeight: compact ? 120 : 180,
            maxHeight: .infinity,
            alignment: .topLeading
        )
        //! the glint is part of the glass's own content, since a glass container draws its glass over all else inside it
        .pointerGlint(in: shape)
        .glassEffect(
            .regular.tint(framework.accentColor.opacity(0.18)).interactive(),
            in: shape
        )
        .contentShape(shape)
    }
}

private extension View {
    //* brightens the surface and its rim around the pointer
    func pointerGlint(in shape: some InsettableShape) -> some View {
        modifier(PointerGlint(shape: shape))
    }
}

private struct PointerGlint<Surface: InsettableShape>: ViewModifier {
    let shape: Surface

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var pointer = CGPoint.zero
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .background {
                GeometryReader { surface in
                    glint(in: surface.size)
                }
                .opacity(isHovered ? 1 : 0)
                .animation(.easeOut(duration: isHovered ? 0.18 : 0.45), value: isHovered)
                .allowsHitTesting(false)
            }
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    pointer = location
                    isHovered = true
                case .ended:
                    isHovered = false
                }
            }
    }

    private func glint(in size: CGSize) -> some View {
        //* with Reduce Motion the light stays at the top edge and only fades
        let centre = reduceMotion
            ? UnitPoint.top
            : UnitPoint(x: pointer.x / max(size.width, 1), y: pointer.y / max(size.height, 1))
        let reach = max(size.width, size.height) * 0.7
        let strength = colorScheme == .dark ? 0.16 : 0.7

        return ZStack {
            shape.fill(
                RadialGradient(
                    stops: [
                        .init(color: .white.opacity(strength), location: 0),
                        .init(color: .white.opacity(strength * 0.3), location: 0.45),
                        .init(color: .white.opacity(0), location: 1),
                    ],
                    center: centre,
                    startRadius: 0,
                    endRadius: reach
                )
            )

            shape.strokeBorder(
                RadialGradient(
                    colors: [.white.opacity(colorScheme == .dark ? 0.6 : 0.95), .white.opacity(0)],
                    center: centre,
                    startRadius: 0,
                    endRadius: reach * 0.8
                ),
                lineWidth: 1
            )
        }
    }
}

#Preview {
    FrameworkCardButton(framework: .handhelds)
        .padding()
        .frame(width: 280)
}
