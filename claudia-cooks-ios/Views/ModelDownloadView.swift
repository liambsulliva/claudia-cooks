//
//  ModelDownloadView.swift
//  claudia-cooks-ios
//

import SwiftUI

//* the page that offers the model on the first launch, and shows its download
struct ModelDownloadView: View {
    let setup: MLXSetupViewModel

    @AppStorage(TurboFieldfareModelStore.cellularDownloadsKey) private var usesCellular = false
    @State private var obstacle: ModelDownload.Obstacle?
    @State private var bandHeight: CGFloat = 0
    @Environment(\.openURL) private var openURL
    private let download = ModelDownload.shared
    private let coordinator = ModelInstallCoordinator.shared
    private let device = UIDevice.current.model

    private var isDownloading: Bool { coordinator.isDownloading }

    var body: some View {
        GeometryReader { page in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Larder(fraction: isDownloading ? download.fraction : 0)
                        .padding(.top, 32)
                        .padding(.bottom, 24)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bandHeight = $0 }
                        .padding(.bottom, 24)
                    if isDownloading { progress } else { offer }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
                .frame(maxWidth: 560, minHeight: page.size.height, alignment: .top)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .scrollingBand(height: bandHeight)
        .foregroundStyle(Color.appText)
        .tint(.appText)
        .interactiveDismissDisabled(!isDownloading)
        .onAppear(perform: download.pageDidOpen)
        .task {
            // room can be made in Settings while the page stays open
            while !Task.isCancelled {
                obstacle = download.obstacle(allowsCellular: usesCellular)
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .onChange(of: usesCellular) {
            obstacle = download.obstacle(allowsCellular: usesCellular)
            download.cellularRuleDidChange()
        }
    }

    // MARK: - Before

    @ViewBuilder
    private var offer: some View {
        title("Download Gemma 4 26B")
        text("Claudia writes recipes on this \(device), with no internet after this. The download is 14.6 GB, and you can pause it anytime.")
        Spacer(minLength: 24)

        if let error = coordinator.downloadError, obstacle == nil {
            warning(error)
        } else if let obstacle {
            warning(obstacle.message(device: device))
        }
        if obstacle == nil || obstacle == .cellular || obstacle == .offline {
            Card { CardToggle(title: "Download over cellular", isOn: $usesCellular) }
        }

        switch obstacle {
        case .room:
            Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                .buttonStyle(.wide(.main))
        case .unsupported:
            EmptyView()
        default:
            Button(coordinator.downloadError == nil ? "Download" : "Try again") { download.start() }
                .buttonStyle(.wide(.main))
                .disabled(obstacle != nil)
        }
        Button("Not now", action: setup.cancelModelSetup)
            .buttonStyle(.wide(.bare))
            .padding(.top, 8)
    }

    // MARK: - During

    @ViewBuilder
    private var progress: some View {
        let share = download.fraction

        title("Downloading \(coordinator.activeName)")
        HStack {
            if let total = coordinator.activeBytes {
                Text("\((Double(total) * share / 1_000_000_000).formatted(.number.precision(.fractionLength(1)))) of \(total.gigabytes) GB")
            }
            Spacer()
            Text(share, format: .percent.precision(.fractionLength(0)))
        }
        .font(.body.weight(.semibold).monospacedDigit())
        .padding(.bottom, 14)

        text(status)
        Spacer(minLength: 24)
        Button("Pause", action: download.pause)
            .buttonStyle(.wide(.plain))
        Button("Look at recipes", action: setup.leaveModelSetup)
            .buttonStyle(.wide(.bare))
            .padding(.top, 8)
    }

    private var status: String {
        switch obstacle {
        case .offline: "Waiting for the internet."
        case .cellular: "Waiting for Wi-Fi."
        default:
            download.fraction > 0.99 && coordinator.downloadProgress?.fraction != 1
                ? "Keep Claudia open while it checks the download."
                : "Keep Claudia open while it downloads."
        }
    }

    private func title(_ title: String) -> some View {
        Heading(title, size: 31, weight: 720)
            .accessibilityAddTraits(.isHeader)
            .padding(.bottom, 12)
    }

    private func text(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(Color.appSecondaryText)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func warning(_ text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(Color.appWarning)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 16)
    }
}

extension ModelDownload.Obstacle {
    func message(device: String) -> String {
        switch self {
        case .unsupported:
            TurboFieldfareError.unsupportedHardware.localizedDescription
        case .room(let free, let missing):
            "This \(device) has \(free.gigabytes) GB free, so free up \(missing.gigabytes) GB under Settings, General, \(device) Storage."
        case .cellular:
            "Connect to Wi-Fi, or turn on Download over cellular."
        case .offline:
            "Connect to the internet to download the model."
        }
    }
}

extension ModelInstallCoordinator {
    var activeName: String {
        activeDownloadModelName.map { MLXModelCatalog.option(for: $0).shortName } ?? "Gemma 4 26B"
    }

    var activeBytes: Int? {
        guard let name = activeDownloadModelName, !TurboFieldfareModelStore.isTurboFieldfareModel(name) else {
            return Int(TurboFieldfareModelStore.downloadBytes)
        }
        return ModelSizes.shared.bytes[name]
    }
}

//* ten ingredient tiles that fill from the bottom, each for a tenth of the download
private struct Larder: View {
    let fraction: Double

    private static let tiles: [(category: IngredientCategory, icon: String)] = [
        (.protein, "food-chicken-leg"), (.carbs, "food-grain"), (.produce, "food-carrot"), (.dairy, "food-milk-carton"),
        (.fats, "food-olive"), (.aromatics, "food-garlic"), (.spices, "food-herbs-bundle"), (.acids, "food-cut-lemon"),
        (.liquids, "food-jug"), (.enhancers, "food-pestle-mortar"),
    ]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(spacing: 10), count: 5), spacing: 10) {
            ForEach(Array(Self.tiles.enumerated()), id: \.element.icon) { index, tile in
                let share = min(max(fraction * 10 - Double(index), 0), 1)

                ZStack(alignment: .bottom) {
                    Color.appCard(for: tile.category)
                    GeometryReader { box in
                        tile.category.accentColor
                            .frame(height: box.size.height * share)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    SolarIcon(tile.icon, size: 32)
                        .foregroundStyle(share >= 1 ? Color.appInk : .appText.opacity(0.55))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .aspectRatio(1, contentMode: .fit)
                .clipShape(.leaf(5, 18))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: fraction)
        .accessibilityElement()
        .accessibilityLabel("Download")
        .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
    }
}

//* the download as one bar at the bottom of the recipe list
struct DownloadBar: View {
    let onOpen: () -> Void

    private let download = ModelDownload.shared
    private let coordinator = ModelInstallCoordinator.shared

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 10) {
                Ring(fraction: download.fraction)
                    .frame(width: 44, height: 44)
                Text("Downloading \(coordinator.activeName)")
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(download.fraction, format: .percent.precision(.fractionLength(0)))
                    .font(.system(.body, design: .rounded).weight(.semibold).monospacedDigit())
                    .padding(.trailing, 12)
            }
            .padding(4)
            .frame(minHeight: 52)
            .background(Color.appDock, in: .leaf(7, 19))
            .contentShape(.leaf(7, 19))
        }
        .buttonStyle(.press)
    }
}

//* a thin circle that shows a share, with an icon in the middle
struct Ring: View {
    let fraction: Double
    var systemImage: String?

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.appText.opacity(0.2), lineWidth: 3)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(Color.appText, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 10, weight: .black))
            }
        }
        .frame(width: 25, height: 25)
        .accessibilityHidden(true)
    }
}
