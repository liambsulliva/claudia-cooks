//
//  ModelDownloadView.swift
//  claudia-cooks-ios
//

import SwiftUI

//* the page that offers the model on the first launch, and shows its download
struct ModelDownloadView: View {
    let session: RecipeSessionController

    @AppStorage(TurboFieldfareModelStore.cellularDownloadsKey) private var usesCellular = false
    @State private var obstacle: ModelDownload.Obstacle?
    @State private var canResume = false
    @State private var bandHeight: CGFloat = 0
    @State private var settings: [AppScreen]?
    @Environment(\.openURL) private var openURL
    private let download = ModelDownload.shared
    private let coordinator = ModelInstallCoordinator.shared
    private let device = UIDevice.current.model
    private let defaultName = "Gemma\u{a0}4\u{a0}26B"
    @Environment(\.dynamicTypeSize) private var textSize

    private var isDownloading: Bool { coordinator.isDownloading }
    private var setup: MLXSetupViewModel { session.mlxSetup }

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
                .motion(value: isDownloading)
                .motion(value: obstacle)
                .motion(value: canResume)
                .motion(value: coordinator.downloadError)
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
        .interactiveDismissDisabled(!isDownloading || download.holdsRecipes)
        .settingsSheet(path: $settings, session: session)
        .onAppear(perform: download.pageDidOpen)
        .task(id: isDownloading) {
            // room can be made in Settings while the page stays open
            while !Task.isCancelled {
                canResume = !isDownloading && TurboFieldfareModelStore.hasResumableDownload()
                checkRequirements()
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .onChange(of: usesCellular) {
            checkRequirements()
            download.cellularRuleDidChange()
        }
        .onChange(of: download.connection) { checkRequirements() }
    }

    private func checkRequirements() {
        obstacle = download.obstacle(allowsCellular: usesCellular, needsSpace: !isDownloading && !canResume)
    }

    // MARK: - Before

    @ViewBuilder
    private var offer: some View {
        title("Download \(defaultName)")
        text("Claudia uses Gemma to write recipes offline on this \(device).")
        text("You can pause the 14.6 GB download and resume it later.")
            .padding(.top, 12)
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
            Button(downloadTitle) { download.start() }
                .buttonStyle(.wide(.main))
                .disabled(obstacle != nil)
        }
        Button("Not now", action: setup.cancelModelSetup)
            .buttonStyle(.wide(.bare))
            .padding(.top, 8)
    }

    private var downloadTitle: String {
        if coordinator.downloadError != nil { return "Try again" }
        return canResume ? "Resume" : "Download"
    }

    // MARK: - During

    @ViewBuilder
    private var progress: some View {
        let share = download.fraction

        title("Downloading \(download.holdsRecipes ? defaultName : coordinator.activeName)")
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout())
        layout {
            if let total = coordinator.activeBytes {
                Text("\((Double(total) * share / 1_000_000_000).formatted(.number.precision(.fractionLength(1)))) of \(total.gigabytes) GB")
            }
            if !textSize.isAccessibilitySize { Spacer() }
            Text(share, format: .downloaded)
        }
        .font(.body.weight(.semibold).monospacedDigit())
        .padding(.bottom, 14)

        text(status)
        Spacer(minLength: 24)
        Button("Pause", action: download.pause)
            .buttonStyle(.wide(.plain))
        Group {
            if download.holdsRecipes {
                Button("Settings") { settings = [] }
            } else {
                Button("Look at recipes", action: setup.leaveModelSetup)
            }
        }
        .buttonStyle(.wide(.bare))
        .padding(.top, 8)
    }

    private var status: String {
        switch obstacle {
        case .offline: "Waiting for the internet."
        case .cellular: "Waiting for Wi-Fi."
        default:
            download.background.isAllowed ? "You can use other apps while it downloads."
                : download.fraction > 0.99 && coordinator.downloadProgress?.fraction != 1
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
            device == "iPad" ? "Gemma 4 26B needs an iPad with an A17 Pro or M1 chip or newer." : TurboFieldfareError.unsupportedHardware.localizedDescription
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

//* the download as one bar at the bottom of the recipe list
struct DownloadBar: View {
    let onOpen: () -> Void

    private let download = ModelDownload.shared
    private let coordinator = ModelInstallCoordinator.shared

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 10) {
                Ring(fraction: download.fraction)
                    .motion(.easeOut(duration: 0.3), value: download.fraction)
                    .frame(width: 44, height: 44)
                Text("Downloading \(coordinator.activeName)")
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(download.fraction, format: .downloaded)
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
                    .contentTransition(.symbolEffect(.replace))
                    .font(.system(size: 10, weight: .black))
            }
        }
        .frame(width: 25, height: 25)
        .accessibilityHidden(true)
    }
}
