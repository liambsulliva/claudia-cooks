//
//  EngineLog.swift
//  claudia-cooks-ios
//

import Foundation
import os
import TurboFieldfareServerCore

//* measures each request to the engine, and keeps the last ones to say how long the next recipe takes
@MainActor
final class EngineLog {
    static let shared = EngineLog()

    struct Entry: Codable {
        let date: Date
        let promptTokens: Int
        let cachedTokens: Int
        let completionTokens: Int
        let firstTextSeconds: Double?
        let prefillSeconds: Double
        let decodeSeconds: Double
        let wallSeconds: Double
        let loadSeconds: Double?
        let lowestFreeMemoryMiB: Int
        let footprintMiB: Int
        let heat: Int
        let expertCacheSlots: Int
    }

    static let fileURL = RecipePreferenceCache.privateURL().appendingPathComponent("engine-log.json", isDirectory: false)
    private static let limit = 100
    //* the plan's upper limit, used until a recipe has been written on this phone
    private static let firstRecipeSeconds = 240.0
    private static let recipeTokens = 150

    private(set) var requestStarted = Date.now
    private var entries: [Entry]
    private var loadSeconds: Double?
    private var lowestFreeMemory = Int.max
    private var memoryTask: Task<Void, Never>?

    private init() {
        entries = (try? JSONDecoder().decode([Entry].self, from: Data(contentsOf: Self.fileURL))) ?? []
    }

    func requestBegan() {
        requestStarted = .now
        lowestFreeMemory = os_proc_available_memory()
        guard memoryTask == nil else { return }
        memoryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, await InferenceActivityTracker.shared.isBusy else { break }
                lowestFreeMemory = min(lowestFreeMemory, os_proc_available_memory())
            }
            self?.memoryTask = nil
        }
    }

    func modelLoaded(in seconds: Double) {
        loadSeconds = seconds
    }

    func record(_ completion: ServerCompletion, ttftMilliseconds: Int?) {
        memoryTask?.cancel()
        memoryTask = nil
        let entry = Entry(
            date: .now,
            promptTokens: completion.usage.promptTokens,
            cachedTokens: completion.usage.promptTokensDetails.cachedTokens,
            completionTokens: completion.usage.completionTokens,
            firstTextSeconds: ttftMilliseconds.map { Double($0) / 1000 },
            prefillSeconds: completion.prefillSeconds,
            decodeSeconds: completion.decodeSeconds,
            wallSeconds: Date.now.timeIntervalSince(requestStarted),
            loadSeconds: loadSeconds,
            lowestFreeMemoryMiB: min(lowestFreeMemory, os_proc_available_memory()) >> 20,
            footprintMiB: Self.footprint >> 20,
            heat: ProcessInfo.processInfo.thermalState.rawValue,
            expertCacheSlots: TurboFieldfareServerController.expertCacheSlots
        )
        loadSeconds = nil
        entries = (entries + [entry]).suffix(Self.limit)
        try? FileManager.default.createDirectory(at: Self.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(entries).write(to: Self.fileURL, options: .atomic)
    }

    //* the minutes a new recipe still needs, going by the last ones
    func minutesLeft(at date: Date) -> Int {
        let recent = entries.filter { $0.completionTokens >= Self.recipeTokens }.suffix(5).map(\.wallSeconds).sorted()
        let expected = recent.isEmpty ? Self.firstRecipeSeconds : recent[recent.count / 2]
        return max(1, Int(((expected - date.timeIntervalSince(requestStarted)) / 60).rounded(.up)))
    }

    //* the last request's numbers in one line, for the engine test
    var lastLine: String {
        guard let entry = entries.last, let data = try? JSONEncoder().encode(entry) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    private static var footprint: Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint) : 0
    }
}
