//
//  UnfinishedPrompts.swift
//  claudia-cooks-ios
//

import Foundation
import Observation

//* keeps the running prompts of every window on disk, since iOS can close the app while a recipe waits for its return
@MainActor
final class UnfinishedPrompts {
    static let shared = UnfinishedPrompts(
        fileURL: RecipePreferenceCache.privateURL().appendingPathComponent("unfinished-prompts.json", isDirectory: false)
    )

    private struct Record: Codable, Equatable {
        let prompt: UnfinishedPrompt
        //* set once this prompt was sent again, until the app is left alive
        var wasResumed = false
    }

    //* holds on to the session while it has prompts, so they finish even after their window is closed
    private struct Window {
        let session: RecipeSessionController
        var records: [Record]
    }

    private let fileURL: URL
    private var windows: [Window] = []
    private var hasRead = false

    init(fileURL: URL) { self.fileURL = fileURL }

    //* the first window takes the prompts left from the last launch, and each window's own are kept from here on
    func follow(_ session: RecipeSessionController) {
        if !hasRead {
            hasRead = true
            resume(in: session)
        }
        watch(session)
    }

    //! a prompt that crashes the app would do so at every launch, so it is only sent again once
    private func resume(in session: RecipeSessionController) {
        guard let data = try? Data(contentsOf: fileURL), let saved = try? JSONDecoder().decode([Record].self, from: data) else { return }
        let fresh = saved.filter { !$0.wasResumed }.map(\.prompt)
        windows = [Window(session: session, records: fresh.map { Record(prompt: $0, wasResumed: true) })]
        write()
        session.returnToDraft(saved.filter(\.wasResumed).map(\.prompt))
        session.resume(fresh)
    }

    private func watch(_ session: RecipeSessionController) {
        let prompts = withObservationTracking {
            session.unfinishedPrompts
        } onChange: { [weak self, weak session] in
            Task { @MainActor [weak self, weak session] in
                if let self, let session { self.watch(session) }
            }
        }
        save(prompts, of: session)
    }

    private func save(_ prompts: [UnfinishedPrompt], of session: RecipeSessionController) {
        let earlier = windows.first { $0.session === session }?.records ?? []
        let records = prompts.map { prompt in
            Record(prompt: prompt, wasResumed: earlier.contains { $0.wasResumed && $0.prompt.isSameRequest(as: prompt) })
        }
        guard records != earlier else { return }
        windows.removeAll { $0.session === session }
        if !records.isEmpty { windows.append(Window(session: session, records: records)) }
        write()
    }

    //* an app that made it to the background didn't crash, so iOS closing it there doesn't count
    func appDidLeave() {
        guard windows.contains(where: { $0.records.contains(where: \.wasResumed) }) else { return }
        for window in windows.indices {
            for record in windows[window].records.indices { windows[window].records[record].wasResumed = false }
        }
        write()
    }

    private func write() {
        let records = windows.flatMap(\.records)
        guard !records.isEmpty else {
            try? FileManager.default.removeItem(at: fileURL)
            return
        }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(records).write(to: fileURL, options: .atomic)
    }
}
