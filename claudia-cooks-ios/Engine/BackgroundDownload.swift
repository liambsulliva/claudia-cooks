//
//  BackgroundDownload.swift
//  claudia-cooks-ios
//

import BackgroundTasks
import Observation
import UIKit

//* asks iOS to keep a download going in the background, where the system shows its progress in a Live Activity
@Observable
final class BackgroundDownload {
    //* true from when iOS took the request until the download ends or iOS stops it
    private(set) var isAllowed = false

    @ObservationIgnored private var task: BGContinuedProcessingTask?
    @ObservationIgnored private var reports: Task<Void, Never>?
    @ObservationIgnored private var isRegistered = false
    @ObservationIgnored private let coordinator = ModelInstallCoordinator.shared

    private static let identifier = "com.liambsullivan.claudia-cooks.download"
    private static let units: Int64 = 10_000

    //* does nothing while a request is running, and iOS only takes one while the app is open
    func begin() {
        guard !isAllowed, coordinator.isDownloading, UIApplication.shared.applicationState != .background else { return }
        if !isRegistered {
            isRegistered = BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.identifier, using: .main) { [weak self] task in
                MainActor.assumeIsolated {
                    guard let self, let task = task as? BGContinuedProcessingTask else { return task.setTaskCompleted(success: false) }
                    self.run(task)
                }
            }
        }
        guard isRegistered else { return }

        let request = BGContinuedProcessingTaskRequest(
            identifier: Self.identifier, title: "Downloading \(coordinator.activeName)", subtitle: subtitle(0)
        )
        request.strategy = .fail
        isAllowed = (try? BGTaskScheduler.shared.submit(request)) != nil
    }

    func end(finished: Bool) {
        guard isAllowed else { return }
        isAllowed = false
        reports?.cancel()
        reports = nil
        if let task {
            if finished { task.progress.completedUnitCount = Self.units }
            task.setTaskCompleted(success: finished)
        } else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.identifier)
        }
        task = nil
    }

    private func run(_ task: BGContinuedProcessingTask) {
        // the download can be paused or done before iOS starts the task
        guard isAllowed, coordinator.isDownloading else { return task.setTaskCompleted(success: !coordinator.isDownloading) }
        self.task = task
        task.progress.totalUnitCount = Self.units
        task.expirationHandler = { [weak self] in
            Task { @MainActor in self?.end(finished: false) }
        }

        //! a view's onChange can wait while the app is hidden, and iOS stops a task that reports no progress
        reports = Task { [weak self] in
            var shown = ""
            while !Task.isCancelled, let self, self.coordinator.isDownloading {
                let fraction = ModelDownload.shared.noteProgress()
                task.progress.completedUnitCount = Int64(fraction * Double(Self.units))
                let subtitle = self.subtitle(fraction)
                if subtitle != shown {
                    task.updateTitle("Downloading \(self.coordinator.activeName)", subtitle: subtitle)
                    shown = subtitle
                }
                try? await Task.sleep(for: .seconds(1))
            }
            // a pause and a new start in the same moment keep the task
            if !Task.isCancelled { self?.end(finished: self?.coordinator.downloadError == nil) }
        }
    }

    private func subtitle(_ fraction: Double) -> String {
        guard let total = coordinator.activeBytes else { return fraction.formatted(.percent.precision(.fractionLength(0))) }
        return "\(Int(Double(total) * fraction).gigabytes) of \(total.gigabytes) GB"
    }
}
