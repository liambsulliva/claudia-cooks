//
//  Larder.swift
//  claudia-cooks-ios
//

import CoreMotion
import SwiftUI

//* ten ingredient tiles that fill with water from the bottom, each for a tenth of the download
struct Larder: View {
    let fraction: Double

    private static let tiles: [(category: IngredientCategory, icon: String)] = [
        (.protein, "food-chicken-leg"), (.carbs, "food-grain"), (.produce, "food-carrot"), (.dairy, "food-milk-carton"),
        (.fats, "food-olive"), (.aromatics, "food-garlic"), (.spices, "food-herbs-bundle"), (.acids, "food-cut-lemon"),
        (.liquids, "food-jug"), (.enhancers, "food-pestle-mortar"),
    ]
    @State private var water = MovingWater()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isMoving: Bool { fraction > 0 && fraction < 1 && !reduceMotion }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(spacing: 10), count: 5), spacing: 10) {
            ForEach(Array(Self.tiles.enumerated()), id: \.element.icon) { index, tile in
                LarderTile(
                    category: tile.category, icon: tile.icon, share: min(max(fraction * 10 - Double(index), 0), 1),
                    water: isMoving ? water : nil
                )
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: fraction)
        .onChange(of: isMoving, initial: true) { _, isMoving in
            if isMoving { water.startMotion() } else { water.stopMotion() }
        }
        .onDisappear(perform: water.stopMotion)
        .accessibilityElement()
        .accessibilityLabel("Download")
        .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
    }
}

private struct LarderTile: View {
    let category: IngredientCategory
    let icon: String
    let share: Double
    //* what moves the surface, or nothing for a flat one
    let water: MovingWater?

    private var isFilling: Bool { share > 0 && share < 1 }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: water == nil || !isFilling)) { timeline in
            let slosh = isFilling ? water?.slosh(at: timeline.date) : nil
            let front = WaterShape(level: share, surface: slosh?.front ?? WaterSurface())

            ZStack {
                Color.appCard(for: category)
                tileIcon.foregroundStyle(Color.appText.opacity(0.55))
                if let slosh {
                    WaterShape(level: share, surface: slosh.back).fill(category.accentColor.opacity(0.45))
                }
                front.fill(category.accentColor)
                // the icon turns dark where the water covers it
                tileIcon.foregroundStyle(Color.appInk).mask { front }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(.leaf(5, 18))
    }

    private var tileIcon: some View {
        SolarIcon(icon, size: 32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private nonisolated struct WaterShape: Shape {
    var level: Double
    let surface: WaterSurface

    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            for step in 0...28 {
                let x = Double(step) / 28
                path.addLine(to: CGPoint(
                    x: rect.minX + rect.width * x, y: rect.maxY - rect.height * surface.height(at: x, level: level)
                ))
            }
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

//* the water of the page, moved by the time between frames and by how the phone is held
private final class MovingWater {
    private var slosh = Slosh()
    private var lastDate: Date?
    private var motion: CMMotionManager?

    func startMotion() {
        let motion = motion ?? CMMotionManager()
        self.motion = motion
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1 / 60
        motion.startDeviceMotionUpdates()
    }

    func stopMotion() {
        motion?.stopDeviceMotionUpdates()
        lastDate = nil
    }

    func slosh(at date: Date) -> Slosh {
        let hold = hold
        slosh.advance(by: date.timeIntervalSince(lastDate ?? date), tilt: hold.tilt, push: hold.push)
        lastDate = date
        return slosh
    }

    private var hold: (tilt: Double, push: Double) {
        guard let motion = motion?.deviceMotion else { return (0, 0) }
        let down = onScreen(motion.gravity.x, motion.gravity.y)
        let jolt = onScreen(motion.userAcceleration.x, motion.userAcceleration.y)
        // a phone lying on its back has no down on the screen, so its water stays level
        return (down.x / max(-down.y, 0.5), -jolt.x)
    }

    //* the phone's own axes turned to match the iPad's screen
    private func onScreen(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
        let scene = UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first
        return switch scene?.effectiveGeometry.interfaceOrientation {
        case .landscapeRight: (-y, x)
        case .landscapeLeft: (y, -x)
        case .portraitUpsideDown: (-x, -y)
        default: (x, y)
        }
    }
}
