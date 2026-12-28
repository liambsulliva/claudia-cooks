//
//  KitchenTimerActions.swift
//  claudia-cooks-ios-timers
//

import AlarmKit
import AppIntents

//* the step a timer belongs to, which the lock screen shows beside its time
nonisolated struct KitchenTimerMetadata: AlarmMetadata {
    var line: String
}

struct PauseKitchenTimer: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pause timer"
    static let isDiscoverable = false

    @Parameter(title: "Timer") var alarmID: String

    init() {}

    init(_ alarmID: UUID) {
        self.alarmID = alarmID.uuidString
    }

    func perform() throws -> some IntentResult {
        if let id = UUID(uuidString: alarmID) { try AlarmManager.shared.pause(id: id) }
        return .result()
    }
}

struct ResumeKitchenTimer: LiveActivityIntent {
    static let title: LocalizedStringResource = "Resume timer"
    static let isDiscoverable = false

    @Parameter(title: "Timer") var alarmID: String

    init() {}

    init(_ alarmID: UUID) {
        self.alarmID = alarmID.uuidString
    }

    func perform() throws -> some IntentResult {
        if let id = UUID(uuidString: alarmID) { try AlarmManager.shared.resume(id: id) }
        return .result()
    }
}

struct CancelKitchenTimer: LiveActivityIntent {
    static let title: LocalizedStringResource = "Cancel timer"
    static let isDiscoverable = false

    @Parameter(title: "Timer") var alarmID: String

    init() {}

    init(_ alarmID: UUID) {
        self.alarmID = alarmID.uuidString
    }

    func perform() throws -> some IntentResult {
        if let id = UUID(uuidString: alarmID) { try AlarmManager.shared.cancel(id: id) }
        return .result()
    }
}
