//
//  PromptQueueStack.swift
//  claudia-cooks
//

import SwiftUI

struct PromptQueueStack: View {
    let prompts: [RecipeEditPromptQueue.Item]
    let fill: Color
    let onEdit: (UUID) -> Void
    let onRemove: (UUID) -> Void

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 5, topTrailingRadius: 12, style: .continuous)

        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(prompts.enumerated()), id: \.element.id) { index, prompt in
                    row(prompt, position: index + 1)
                        .transition(.opacity)
                }
            }
            .padding(.vertical, FrameworkBuildScreenLayout.queuePadding)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.never)
        .background(fill, in: shape)
        .overlay {
            OpenBottomBorder(leading: 5, trailing: 12)
                .stroke(Color.appText.opacity(0.17), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .clipShape(shape)
    }

    private func row(_ prompt: RecipeEditPromptQueue.Item, position: Int) -> some View {
        HStack(spacing: 2) {
            Text(prompt.text.replacingOccurrences(of: "\n", with: " "))
                .font(.callout)
                .foregroundStyle(Color.appSecondaryText)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(prompt.text)

            Button {
                onEdit(prompt.id)
            } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.appSecondaryText)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(GhostButtonStyle())
            .accessibilityLabel("Edit queued prompt \(position)")
            .help("Edit")

            Button {
                onRemove(prompt.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.appSecondaryText)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(GhostButtonStyle())
            .accessibilityLabel("Remove queued prompt \(position)")
            .help("Remove")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(height: FrameworkBuildScreenLayout.queueRowHeight)
    }
}

//* the stack's border without its bottom edge, where the dock's own border closes it
private struct OpenBottomBorder: Shape {
    let leading: CGFloat
    let trailing: CGFloat

    func path(in rect: CGRect) -> Path {
        let edge = rect.insetBy(dx: 0.5, dy: 0.5)
        var path = Path()
        path.move(to: CGPoint(x: edge.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: edge.minX, y: edge.minY + leading))
        path.addArc(
            tangent1End: CGPoint(x: edge.minX, y: edge.minY),
            tangent2End: CGPoint(x: edge.minX + leading, y: edge.minY),
            radius: leading
        )
        path.addLine(to: CGPoint(x: edge.maxX - trailing, y: edge.minY))
        path.addArc(
            tangent1End: CGPoint(x: edge.maxX, y: edge.minY),
            tangent2End: CGPoint(x: edge.maxX, y: edge.minY + trailing),
            radius: trailing
        )
        path.addLine(to: CGPoint(x: edge.maxX, y: rect.maxY))
        return path
    }
}
