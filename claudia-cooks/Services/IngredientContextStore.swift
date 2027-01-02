//
//  IngredientContextStore.swift
//  claudia-cooks
//

import Foundation
import Observation

//* the model work the store hands out, so a test can stand in for the model
struct IngredientContextBackend {
    //* streams one text, reporting the text so far, and returns the whole of it
    typealias Write = (IdleModelRequest, @escaping @Sendable (String) -> Void) async throws -> String

    var isReady: () async -> Bool
    var write: Write
    //* called when the queue runs empty after some writing
    var didDrain: () -> Void = {}
    //* true while only the work someone is waiting for may run
    var holdsBackground: () -> Bool = { false }
}

//* other background writing that shares the queue, runs ahead of the recipe texts and is stopped the same way
struct IdleModelWork {
    let id: String
    //* waits until the model has been idle for a while and the recipe texts are written
    var isBackground = false
    //* throws when the model's reply is no use, which drops the work
    var run: (IngredientContextBackend.Write) async throws -> Void
    //* the user took the model mid-request, and the work runs again afterwards
    var didStop: () -> Void = {}
    //* the work left the queue without finishing
    var didDrop: () -> Void = {}
}

/// Holds the text about each ingredient of a recipe, and writes the missing ones while the model has nothing else to do.
/// One request runs at a time, and a recipe generation or an edit prompt stops it at once.
@MainActor
@Observable
final class IngredientContextStore {
    static let maxAttempts = 2

    private struct Entry {
        var subject: IngredientContextSubject
        var texts: [String: String]
        var pending: [String]
        var failures: [String: Int] = [:]
    }

    private struct Job: Equatable, Hashable {
        let recipeID: UUID
        let key: String
    }

    private var entries: [UUID: Entry] = [:]
    private var activeJob: Job?
    private var partialText = ""

    @ObservationIgnored var settleDelay: Duration = .seconds(2)
    @ObservationIgnored var idleGraceDelay: Duration = .seconds(15)
    @ObservationIgnored var resumeDelay: Duration = .milliseconds(800)
    @ObservationIgnored var retryDelay: Duration = .seconds(30)

    @ObservationIgnored private let archive: IngredientContextArchive
    @ObservationIgnored private let backend: IngredientContextBackend
    //* recipes in the order their texts are written, the one that settled last first
    @ObservationIgnored private var order: [UUID] = []
    @ObservationIgnored private var runTask: Task<Void, Never>?
    @ObservationIgnored private var runID = 0
    @ObservationIgnored private var userWorkCount = 0
    @ObservationIgnored private var quietUntil = ContinuousClock.now
    @ObservationIgnored private var backgroundGraceUntil = ContinuousClock.now
    @ObservationIgnored private var prioritisedJobs: Set<Job> = []
    @ObservationIgnored private var hasWrittenSinceDrain = false
    @ObservationIgnored private var works: [IdleModelWork] = []
    @ObservationIgnored private var activeWorkID: String?

    init(
        archive: IngredientContextArchive,
        backend: IngredientContextBackend,
        idleGraceDelay: Duration = .seconds(15)
    ) {
        self.archive = archive
        self.backend = backend
        self.idleGraceDelay = idleGraceDelay
    }

    func state(of ingredient: String, in recipeID: UUID) -> IngredientContextState {
        guard let entry = entries[recipeID], let key = entry.subject.key(matching: ingredient) else {
            return .none
        }
        if let text = entry.texts[key] {
            return .done(text)
        }
        if activeJob == Job(recipeID: recipeID, key: key) {
            return .writing(partialText)
        }
        return entry.pending.contains(key) ? .waiting : .none
    }

    //* true while a recipe generation or an edit prompt has the model
    var isPaused: Bool {
        userWorkCount > 0
    }

    /// Takes a recipe whose text has stopped changing: after a generation, an accepted edit, typing, or opening it from the library.
    /// Text written for the same recipe text is kept, and text written for an older one is dropped and queued again.
    func recipeDidSettle(_ subject: IngredientContextSubject) {
        let recipeID = subject.recipeID
        moveToFront(recipeID)

        if var entry = entries[recipeID], entry.subject.fingerprint == subject.fingerprint {
            let pending = entry.subject.ingredients.map(\.key).filter { key in
                entry.texts[key] == nil && entry.failures[key, default: 0] < Self.maxAttempts
            }
            let ordered = entry.pending.filter(pending.contains) + pending.filter { !entry.pending.contains($0) }
            if entry.subject.selection != subject.selection || entry.pending != ordered {
                entry.subject.selection = subject.selection
                entry.pending = ordered
                entries[recipeID] = entry
            }
            pump()
            return
        }

        if activeJob?.recipeID == recipeID {
            stopRun()
        }
        prioritisedJobs = prioritisedJobs.filter { $0.recipeID != recipeID }

        var texts: [String: String] = [:]
        if let stored = archive.load(recipeID) {
            if stored.fingerprint == subject.fingerprint {
                texts = stored.texts.filter { text in subject.ingredients.contains { $0.key == text.key } }
            } else {
                archive.remove(recipeID)
            }
        }

        entries[recipeID] = Entry(
            subject: subject,
            texts: texts,
            pending: subject.ingredients.map(\.key).filter { texts[$0] == nil }
        )
        holdBackground(for: max(idleGraceDelay, settleDelay))
        pump()
    }

    //* drops a recipe's texts, for a page that was cleared or deleted
    func forget(_ recipeID: UUID) {
        if activeJob?.recipeID == recipeID {
            stopRun()
        }
        prioritisedJobs = prioritisedJobs.filter { $0.recipeID != recipeID }
        if entries.removeValue(forKey: recipeID) != nil {
            order.removeAll { $0 == recipeID }
        }
        archive.remove(recipeID)
        pump()
    }

    func prune(keeping recipeIDs: Set<UUID>) {
        for recipeID in entries.keys where !recipeIDs.contains(recipeID) {
            forget(recipeID)
        }
        archive.prune(keeping: recipeIDs)
    }

    //* writes this ingredient next, starting right away during the idle grace window or once the running request finishes
    func prioritise(_ ingredient: String, in recipeID: UUID) {
        guard var entry = entries[recipeID],
              let key = entry.subject.key(matching: ingredient),
              let index = entry.pending.firstIndex(of: key) else {
            return
        }

        if index > 0 {
            entry.pending.remove(at: index)
            entry.pending.insert(key, at: 0)
            entries[recipeID] = entry
        }
        prioritisedJobs.insert(Job(recipeID: recipeID, key: key))
        moveToFront(recipeID)
        wakeSleepingRun()
        pump()
    }

    //* queues work the user is waiting on, such as the facts of an ingredient whose modal is open
    func enqueue(_ work: IdleModelWork) {
        guard !works.contains(where: { $0.id == work.id }) else {
            return
        }
        works.append(work)
        wakeSleepingRun()
        pump()
    }

    //* a generation or an edit prompt takes the model, so the running request stops here and keeps its place in the queue
    func userWorkDidBegin() {
        userWorkCount += 1
        stopRun()
    }

    func userWorkDidEnd() {
        userWorkCount = max(0, userWorkCount - 1)
        guard userWorkCount == 0 else {
            return
        }
        //* queued edit prompts start one after another, and the grace window keeps follow-up edits on the warm recipe cache
        hold(for: resumeDelay)
        holdBackground(for: idleGraceDelay)
        pump()
    }

    //* the texts say nothing about nutrition, so they stay when only that was added to a recipe's page
    func nutritionWasAdded(to recipeID: UUID, from original: String, page: String) {
        let old = IngredientContextSubject.fingerprint(of: original), new = IngredientContextSubject.fingerprint(of: page)
        if entries[recipeID]?.subject.fingerprint == old {
            entries[recipeID]?.subject.fingerprint = new
        }
        if let stored = archive.load(recipeID), stored.fingerprint == old {
            archive.save(IngredientContextRecord(fingerprint: new, texts: stored.texts), for: recipeID)
        }
    }

    //* starts the writing that waited for a charger
    func powerDidChange() {
        pump()
    }

    private var nextWork: IdleModelWork? {
        works.first { !$0.isBackground } ?? (nextJob == nil && !backend.holdsBackground() ? works.first : nil)
    }

    private var nextJob: Job? {
        if backend.holdsBackground() {
            return order.lazy.compactMap { recipeID in
                self.entries[recipeID]?.pending.lazy.map { Job(recipeID: recipeID, key: $0) }.first(where: self.prioritisedJobs.contains)
            }.first
        }
        for recipeID in order {
            if let key = entries[recipeID]?.pending.first {
                return Job(recipeID: recipeID, key: key)
            }
        }
        return nil
    }

    private func moveToFront(_ recipeID: UUID) {
        guard order.first != recipeID else {
            return
        }
        order.removeAll { $0 == recipeID }
        order.insert(recipeID, at: 0)
    }

    private func hold(for delay: Duration) {
        quietUntil = max(quietUntil, ContinuousClock.now + delay)
    }

    private func holdBackground(for delay: Duration) {
        backgroundGraceUntil = max(backgroundGraceUntil, ContinuousClock.now + delay)
    }

    //* cancels a run that is only sleeping on the grace window, never one that is already streaming from the model
    private func wakeSleepingRun() {
        guard runTask != nil, activeJob == nil, activeWorkID == nil else {
            return
        }
        stopRun()
    }

    private func stopRun() {
        runID += 1
        runTask?.cancel()
        runTask = nil
        if let activeWorkID {
            self.activeWorkID = nil
            works.first { $0.id == activeWorkID }?.didStop()
        }
        if activeJob != nil {
            activeJob = nil
            partialText = ""
        }
    }

    private func pump() {
        guard runTask == nil, userWorkCount == 0 else {
            return
        }
        guard nextJob != nil || nextWork != nil else {
            if hasWrittenSinceDrain {
                hasWrittenSinceDrain = false
                backend.didDrain()
            }
            return
        }

        runID += 1
        let id = runID
        runTask = Task { [weak self] in
            await self?.run(id)
        }
    }

    //! every await may hand the model to the user, so each step checks that this run is still the current one
    private func run(_ id: Int) async {
        while true {
            let now = ContinuousClock.now
            let deadline: ContinuousClock.Instant
            if works.contains(where: { !$0.isBackground }) {
                deadline = quietUntil
            } else if let job = nextJob, prioritisedJobs.contains(job) {
                deadline = quietUntil
            } else {
                deadline = max(quietUntil, backgroundGraceUntil)
            }
            guard deadline > now else {
                break
            }
            try? await Task.sleep(for: deadline - now)
            guard id == runID else {
                return
            }
        }

        let isReady = await backend.isReady()
        guard id == runID else {
            return
        }
        guard isReady else {
            //* with no model to write them, the queued texts go back to nothing until the recipe settles again
            for recipeID in entries.keys where entries[recipeID]?.pending.isEmpty == false {
                entries[recipeID]?.pending = []
            }
            let dropped = works
            works = []
            prioritisedJobs = []
            runTask = nil
            dropped.forEach { $0.didDrop() }
            return
        }

        if let work = nextWork {
            activeWorkID = work.id
            let write: IngredientContextBackend.Write = { [weak self] request, onPartialText in
                guard let self, id == self.runID else {
                    throw CancellationError()
                }
                let raw = try await self.backend.write(request) { [weak self] partial in
                    Task { @MainActor [weak self] in
                        guard let self, id == self.runID else {
                            return
                        }
                        onPartialText(partial)
                    }
                }
                guard id == self.runID else {
                    throw CancellationError()
                }
                return raw
            }
            var didFail = false
            do {
                try await work.run(write)
            } catch {
                didFail = true
            }
            guard id == runID else {
                return
            }

            activeWorkID = nil
            works.removeAll { $0.id == work.id }
            hasWrittenSinceDrain = true
            runTask = nil
            if didFail {
                work.didDrop()
            }
            pump()
            return
        }

        guard let job = nextJob, let request = entries[job.recipeID]?.subject.request(for: job.key) else {
            runTask = nil
            pump()
            return
        }

        activeJob = job
        partialText = ""
        var didFail = false

        do {
            let raw = try await backend.write(request.modelRequest) { [weak self] partial in
                Task { @MainActor [weak self] in
                    self?.show(IngredientContextText.clean(partial, allowsSwap: request.allowsSwap), run: id)
                }
            }
            guard id == runID else {
                return
            }

            let text = IngredientContextText.clean(raw, allowsSwap: request.allowsSwap)
            if text.isEmpty {
                fail(job)
            } else {
                finish(job, with: text)
            }
        } catch {
            guard id == runID else {
                return
            }
            fail(job)
            didFail = true
        }

        activeJob = nil
        partialText = ""
        runTask = nil
        if didFail {
            hold(for: retryDelay)
        }
        pump()
    }

    private func show(_ partial: String, run id: Int) {
        guard id == runID, activeJob != nil else {
            return
        }
        partialText = partial
    }

    private func finish(_ job: Job, with text: String) {
        prioritisedJobs.remove(job)
        guard var entry = entries[job.recipeID] else {
            return
        }

        entry.texts[job.key] = text
        entry.pending.removeAll { $0 == job.key }
        entries[job.recipeID] = entry
        hasWrittenSinceDrain = true
        archive.save(
            IngredientContextRecord(fingerprint: entry.subject.fingerprint, texts: entry.texts),
            for: job.recipeID
        )
    }

    //* a failed ingredient goes to the back of its recipe's queue, and leaves it after the last attempt
    private func fail(_ job: Job) {
        prioritisedJobs.remove(job)
        guard var entry = entries[job.recipeID] else {
            return
        }

        entry.failures[job.key, default: 0] += 1
        entry.pending.removeAll { $0 == job.key }
        if entry.failures[job.key, default: 0] < Self.maxAttempts {
            entry.pending.append(job.key)
        }
        entries[job.recipeID] = entry
    }
}
