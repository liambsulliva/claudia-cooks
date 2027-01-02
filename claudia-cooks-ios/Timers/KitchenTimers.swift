//
//  KitchenTimers.swift
//  claudia-cooks-ios
//

import ActivityKit
import AlarmKit
import AudioToolbox
import Observation
import SwiftUI

struct KitchenTimer: Identifiable, Codable, Equatable {
    enum Phase: Codable, Equatable {
        case running(end: Date)
        case paused(remaining: TimeInterval)
        case finished
    }

    let id: UUID
    //* a new one after the time changes, since an alarm can't be edited
    var alarmID: UUID
    var recipeID: UUID?
    var text: String
    var line: String
    var language: RecipeGenerationLanguage
    var duration: TimeInterval
    var phase: Phase
    //* true once Apple's alarm system has it, so an alarm that is gone means it was stopped there
    var isInSystem = false

    func remaining(at now: Date) -> TimeInterval {
        switch phase {
        case .running(let end): min(max(end.timeIntervalSince(now), 0), duration)
        case .paused(let remaining): remaining
        case .finished: 0
        }
    }

    var isRunning: Bool { end != nil }

    var end: Date? {
        if case .running(let end) = phase { end } else { nil }
    }

    var chip: InspectedChip {
        InspectedChip(kind: .time, text: text, line: line, recipeID: recipeID, language: language)
    }

    func belongs(to chip: InspectedChip) -> Bool {
        recipeID == chip.recipeID && text == chip.text && line == chip.line
    }
}

//* the timers of every recipe, each with an alarm that rings while the app is closed
@MainActor
@Observable
final class KitchenTimers {
    static let shared = KitchenTimers()

    private(set) var timers: [KitchenTimer] = [] {
        didSet { if timers != oldValue { save() } }
    }
    private(set) var isAllowed = AlarmManager.shared.authorizationState != .denied

    @ObservationIgnored private var ends: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var following: Task<Void, Never>?
    private static let storageKey = "kitchenTimers"

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode([KitchenTimer].self, from: data) {
            timers = saved
        }
    }

    func appDidOpen() {
        for timer in timers where timer.isRunning { waitForEnd(of: timer) }
        follow()
    }

    //* follows the alarms, which can be paused and stopped from the lock screen
    private func follow() {
        //! reading the alarms asks for permission, so it waits until a timer has asked
        guard following == nil, AlarmManager.shared.authorizationState == .authorized else { return }
        if let alarms = try? AlarmManager.shared.alarms { sync(with: alarms) }
        following = Task { [weak self] in
            for await alarms in AlarmManager.shared.alarmUpdates { self?.sync(with: alarms) }
        }
    }

    func timer(for chip: InspectedChip) -> KitchenTimer? {
        timers.first { $0.belongs(to: chip) }
    }

    func start(_ chip: InspectedChip, duration: TimeInterval) {
        let timer = KitchenTimer(
            id: UUID(), alarmID: UUID(), recipeID: chip.recipeID, text: chip.text, line: chip.line, language: chip.language,
            duration: duration, phase: .running(end: .now + duration)
        )
        timers.removeAll { $0.belongs(to: chip) }
        timers.append(timer)
        run(timer)
    }

    func pause(_ timer: KitchenTimer) {
        guard timer.isRunning else { return }
        update(timer.id) { $0.phase = .paused(remaining: timer.remaining(at: .now)) }
        ends[timer.id]?.cancel()
        if timer.isInSystem { try? AlarmManager.shared.pause(id: timer.alarmID) }
    }

    func resume(_ timer: KitchenTimer) {
        guard case .paused(let remaining) = timer.phase else { return }
        update(timer.id) { $0.phase = .running(end: .now + remaining) }
        guard let resumed = timers.first(where: { $0.id == timer.id }) else { return }
        if resumed.isInSystem, (try? AlarmManager.shared.resume(id: resumed.alarmID)) != nil {
            waitForEnd(of: resumed)
        } else {
            run(resumed)
        }
    }

    func add(_ seconds: TimeInterval, to timer: KitchenTimer) {
        let remaining = max(timer.remaining(at: .now) + seconds, 1)
        cancelAlarm(of: timer)
        update(timer.id) {
            $0.alarmID = UUID()
            $0.isInSystem = false
            $0.duration = max($0.duration + seconds, remaining)
            $0.phase = timer.isRunning ? .running(end: .now + remaining) : .paused(remaining: remaining)
        }
        if let changed = timers.first(where: { $0.id == timer.id }), changed.isRunning { run(changed) }
    }

    func remove(_ timer: KitchenTimer) {
        cancelAlarm(of: timer)
        ends.removeValue(forKey: timer.id)?.cancel()
        timers.removeAll { $0.id == timer.id }
    }

    // MARK: - Alarms

    private func run(_ timer: KitchenTimer) {
        waitForEnd(of: timer)
        Task { await schedule(timer) }
    }

    private func schedule(_ timer: KitchenTimer) async {
        let isAuthorized = (try? await AlarmManager.shared.requestAuthorization()) == .authorized
        isAllowed = isAuthorized
        // the first timer waits for the permission, and could be paused or gone by the time it is given
        guard isAuthorized, let current = current(timer), current.isRunning else { return }

        let attributes = AlarmAttributes(
            presentation: Self.presentation(for: current),
            metadata: KitchenTimerMetadata(line: current.line),
            tintColor: Color(nsColor: ThemeColor.hex(0xF1B272).nsColor)
        )
        let remaining = max(current.remaining(at: .now), 1)
        guard (try? await AlarmManager.shared.schedule(id: current.alarmID, configuration: .timer(duration: remaining, attributes: attributes))) != nil else {
            isAllowed = false
            return
        }
        guard let scheduled = self.current(timer) else {
            try? AlarmManager.shared.cancel(id: current.alarmID)
            return
        }
        update(scheduled.id) { $0.isInSystem = true }
        follow()
        if !scheduled.isRunning { try? AlarmManager.shared.pause(id: scheduled.alarmID) }
    }

    //* the same timer now, or nil once it was removed or its time was changed
    private func current(_ timer: KitchenTimer) -> KitchenTimer? {
        timers.first { $0.id == timer.id && $0.alarmID == timer.alarmID }
    }

    private static func presentation(for timer: KitchenTimer) -> AlarmPresentation {
        let words = timer.language.chipWords
        let title: LocalizedStringResource = "\(timer.line)"
        let alert: AlarmPresentation.Alert
        if #available(iOS 26.1, *) {
            alert = AlarmPresentation.Alert(title: title)
        } else {
            alert = AlarmPresentation.Alert(
                title: title, stopButton: AlarmButton(text: "\(words.done)", textColor: .white, systemImageName: "checkmark")
            )
        }
        return AlarmPresentation(
            alert: alert,
            countdown: AlarmPresentation.Countdown(
                title: title, pauseButton: AlarmButton(text: "\(words.pause)", textColor: .white, systemImageName: "pause.fill")
            ),
            paused: AlarmPresentation.Paused(
                title: title, resumeButton: AlarmButton(text: "\(words.resume)", textColor: .white, systemImageName: "play.fill")
            )
        )
    }

    private func cancelAlarm(of timer: KitchenTimer) {
        guard timer.isInSystem else { return }
        if timer.phase == .finished {
            try? AlarmManager.shared.stop(id: timer.alarmID)
        } else {
            try? AlarmManager.shared.cancel(id: timer.alarmID)
        }
    }

    private func sync(with alarms: [Alarm]) {
        for timer in timers where timer.isInSystem {
            guard let alarm = alarms.first(where: { $0.id == timer.alarmID }) else {
                ends.removeValue(forKey: timer.id)?.cancel()
                timers.removeAll { $0.id == timer.id }
                continue
            }
            switch alarm.state {
            case .alerting:
                finish(timer.id)
            case .paused where timer.isRunning:
                ends[timer.id]?.cancel()
                update(timer.id) { $0.phase = .paused(remaining: Self.systemRemaining(of: timer) ?? timer.remaining(at: .now)) }
            case .countdown where !timer.isRunning && timer.phase != .finished:
                update(timer.id) { $0.phase = .running(end: .now + (Self.systemRemaining(of: timer) ?? timer.remaining(at: .now))) }
                if let resumed = timers.first(where: { $0.id == timer.id }) { waitForEnd(of: resumed) }
            default:
                break
            }
        }
    }

    //* an alarm only says that it is paused, and its Live Activity holds the time that was left
    private static func systemRemaining(of timer: KitchenTimer) -> TimeInterval? {
        let state = Activity<AlarmAttributes<KitchenTimerMetadata>>.activities.first { $0.content.state.alarmID == timer.alarmID }?.content.state
        return switch state?.mode {
        case .paused(let paused): max(paused.totalCountdownDuration - paused.previouslyElapsedDuration, 0)
        case .countdown(let countdown): max(countdown.fireDate.timeIntervalSinceNow, 0)
        default: nil
        }
    }

    // MARK: - In the app

    private func waitForEnd(of timer: KitchenTimer) {
        ends[timer.id]?.cancel()
        let remaining = timer.remaining(at: .now)
        ends[timer.id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(remaining), tolerance: .milliseconds(100), clock: .continuous)
            guard !Task.isCancelled else { return }
            self?.finish(timer.id)
        }
    }

    private func finish(_ id: UUID) {
        guard let timer = timers.first(where: { $0.id == id }), timer.phase != .finished else { return }
        ends.removeValue(forKey: id)?.cancel()
        update(id) { $0.phase = .finished }
        // without permission nothing else would ring
        if !timer.isInSystem { AudioServicesPlayAlertSound(1005) }
    }

    private func update(_ id: UUID, _ change: (inout KitchenTimer) -> Void) {
        guard let index = timers.firstIndex(where: { $0.id == id }) else { return }
        change(&timers[index])
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(timers), forKey: Self.storageKey)
    }
}
