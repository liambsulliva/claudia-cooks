//
//  ModelDownload.swift
//  claudia-cooks-ios
//

import Network
import Observation
import UIKit

//* picks a model download up again after the app was closed or left, and knows what would hold one up
@MainActor
@Observable
final class ModelDownload {
    static let shared = ModelDownload()

    enum Connection {
        case wifi, cellular, offline
    }

    private(set) var connection = Connection.wifi
    //* the last share that was reported, since checking the finished files reports none
    private(set) var fraction = 0.0
    let background = BackgroundDownload()

    //* the recipes wait behind the download page until Gemma is there
    var holdsRecipes: Bool {
        coordinator.activeDownloadModelName.map(TurboFieldfareModelStore.isTurboFieldfareModel) ?? false
    }

    @ObservationIgnored private var setup: MLXSetupViewModel?
    @ObservationIgnored private let coordinator = ModelInstallCoordinator.shared
    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var leftAt: Date?
    @ObservationIgnored private var progressedAt = Date.now

    private static let unfinishedKey = "unfinishedModelDownload"
    private static let offeredKey = "offeredModelDownload"

    private var unfinished: String? {
        get { UserDefaults.standard.string(forKey: Self.unfinishedKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.unfinishedKey) }
    }

    func attach(to setup: MLXSetupViewModel) {
        guard self.setup == nil else { return }
        self.setup = setup
        // the page opens by itself only the first time, and after that when a recipe needs the model
        if UserDefaults.standard.bool(forKey: Self.offeredKey) { setup.leaveModelSetup() }

        monitor.pathUpdateHandler = { [weak self] path in
            let connection: Connection = path.status != .satisfied ? .offline
                : path.usesInterfaceType(.cellular) ? .cellular : .wifi
            Task { @MainActor in self?.connection = connection }
        }
        monitor.start(queue: .global(qos: .utility))

        observe(UIApplication.didEnterBackgroundNotification) { $0.leftAt = .now }
        observe(UIApplication.willEnterForegroundNotification) { $0.appDidReturn() }
        observe(UIApplication.didBecomeActiveNotification) { $0.background.begin() }
        if let unfinished { begin(unfinished) }
    }

    func pageDidOpen() {
        UserDefaults.standard.set(true, forKey: Self.offeredKey)
    }

    func start(_ modelName: String = TurboFieldfareModelStore.modelIdentifier) {
        unfinished = modelName
        begin(modelName)
    }

    func pause() {
        unfinished = nil
        MLXModelSettingsViewModel.shared.cancelDownload()
        background.end(finished: false)
    }

    //* a session keeps the network rules it started with
    func cellularRuleDidChange() {
        guard let modelName = coordinator.activeDownloadModelName else { return }
        coordinator.cancelDownload()
        begin(modelName)
    }

    func progressDidChange() {
        noteProgress()
        guard !coordinator.isDownloading else { return }
        if coordinator.downloadError == nil { unfinished = nil }
        background.end(finished: coordinator.downloadError == nil)
    }

    @discardableResult
    func noteProgress() -> Double {
        if let fraction = coordinator.downloadProgress?.fraction, fraction != self.fraction {
            self.fraction = fraction
            progressedAt = .now
        }
        return fraction
    }

    private func begin(_ modelName: String) {
        fraction = 0
        coordinator.clearError()
        if TurboFieldfareModelStore.isTurboFieldfareModel(modelName) {
            // the page is still there after a pause or an error, and offers the download again
            setup?.showModelSetupSheet = true
            setup?.downloadModel()
        } else {
            MLXModelSettingsViewModel.shared.downloadModel(named: modelName)
        }
        background.begin()
    }

    //! iOS drops the connection while the app is suspended, and a dropped one only reports back after minutes
    private func appDidReturn() {
        defer { leftAt = nil }
        guard let unfinished, let leftAt, Date.now.timeIntervalSince(leftAt) > 5 else { return }
        // a task of the system can go on by name only while the phone is locked
        guard !background.isAllowed || Date.now.timeIntervalSince(progressedAt) > 20 else { return }
        coordinator.cancelDownload()
        begin(unfinished)
    }

    private func observe(_ name: Notification.Name, _ action: @escaping @MainActor (ModelDownload) -> Void) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self { action(self) }
            }
        })
    }
}

extension ModelDownload {
    //* what stands between the phone and the download, with the numbers the page shows
    enum Obstacle: Equatable {
        case unsupported
        case room(free: UInt64, missing: UInt64)
        case cellular
        case offline
    }

    func obstacle(allowsCellular: Bool, needsSpace: Bool) -> Obstacle? {
        guard TurboFieldfareModelStore.isHardwareSupported else { return .unsupported }
        let needed = TurboFieldfareModelStore.requiredFreeDiskBytes
        if needsSpace, let free = TurboFieldfareModelStore.availableDiskBytes, free < needed {
            return .room(free: free, missing: needed - free)
        }
        switch connection {
        case .offline: return .offline
        case .cellular where !allowsCellular: return .cellular
        default: return nil
        }
    }
}

extension MLXSetupViewModel {
    var showsDownloadPage: Bool { showModelSetupSheet || ModelDownload.shared.holdsRecipes }
}

extension FormatStyle where Self == FloatingPointFormatStyle<Double>.Percent {
    //* rounds down, so 100% means that all of it is here
    static var downloaded: Self { .percent.precision(.fractionLength(0)).rounded(rule: .down) }
}

extension BinaryInteger {
    var gigabytes: String { String(format: "%.1f", Double(self) / 1_000_000_000) }
}
