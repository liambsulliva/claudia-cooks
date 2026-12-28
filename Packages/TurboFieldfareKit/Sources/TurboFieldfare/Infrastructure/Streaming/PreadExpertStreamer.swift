import Darwin
import Foundation
import Metal

public struct ExpertIOAdviceResult: Sendable, Equatable {
    public let requested: Int
    public let failed: Int
    public let calls: Int
    public let bytes: UInt64
    public let skipped: Int
    public let maxCallNanos: UInt64

    public init(requested: Int,
                failed: Int,
                calls: Int? = nil,
                bytes: UInt64 = 0,
                skipped: Int = 0,
                maxCallNanos: UInt64 = 0) {
        self.requested = requested
        self.failed = failed
        self.calls = calls ?? requested
        self.bytes = bytes
        self.skipped = skipped
        self.maxCallNanos = maxCallNanos
    }

    public static func skipped(requested: Int, bytes: UInt64 = 0) -> ExpertIOAdviceResult {
        ExpertIOAdviceResult(requested: requested,
                             failed: 0,
                             calls: 0,
                             bytes: bytes,
                             skipped: requested)
    }

}

public struct ExpertCachePlan: Sendable, Equatable {
    public let experts: [Int]
    public let assignedSlots: [Int]
    public let misses: [Int]
    public let hits: Int

    public init(experts: [Int], assignedSlots: [Int], misses: [Int], hits: Int) {
        self.experts = experts
        self.assignedSlots = assignedSlots
        self.misses = misses
        self.hits = hits
    }
}

/// A slot-sized buffer outside every slot pool, which a routed expert is read
/// into before its layer is planned. Adopting it into a plan swaps it with the
/// slot the plan assigned to that expert, so afterwards this object holds the
/// buffer that left the slot. Every slot buffer frees its own memory, so a
/// buffer may move between layers' streamers.
public final class ExpertStagingBuffer: @unchecked Sendable {
    public fileprivate(set) var pointer: UnsafeMutableRawPointer
    public fileprivate(set) var buffer: MTLBuffer

    fileprivate init(pointer: UnsafeMutableRawPointer, buffer: MTLBuffer) {
        self.pointer = pointer
        self.buffer = buffer
    }
}

public enum ExpertCachePolicy: String, Sendable {
    case lru
    case lfu
}

/// `pread`-based routed-expert streamer with a fixed per-layer slot cache.
public final class PreadExpertStreamer: @unchecked Sendable {
    #if os(iOS)
    //! an iPhone app has a few GB of addresses, and wider steps between slots waste some of them
    public static let scratchAlignment = 16 * 1024
    #else
    public static let scratchAlignment = 2 * 1024 * 1024
    #endif
    public static var cachePolicyDefault: ExpertCachePolicy { .lfu }

    public let layout: StreamLayout
    public let slotCount: Int
    private let slotAllocationSize: Int
    public let cachePolicy: ExpertCachePolicy

    private let fd: Int32
    private var directFD: Int32?
    // Mutated only by `adoptStagedExpert`, under `cacheLock`.
    private var slotPointers: [UnsafeMutableRawPointer]
    private var slotBuffers: [MTLBuffer]

    //* experts bound where they lie in the mapped file, read into the file cache first when missing
    private var mappedExperts: MappedExperts?

    //! call with cacheLock held
    private func mapExperts() -> MappedExperts? {
        if mappedExperts == nil {
            mappedExperts = MappedExperts(fd: fd, layout: layout, device: slotBuffers[0].device, pageSize: Int(getpagesize()))
        }
        return mappedExperts
    }

    //! only once every command buffer that uses the mapped experts has finished
    func unmapExperts() {
        cacheLock.lock()
        mappedExperts = nil
        cacheLock.unlock()
    }

    //! the flag belongs to the open file, so a duplicate of the usual descriptor would turn its cache off too
    func readDirectly() {
        guard directFD == nil, layout.streamOffset % UInt64(getpagesize()) == 0 else { return }
        let opened = open(layout.path, O_RDONLY | O_CLOEXEC)
        guard opened >= 0 else { return }
        guard fcntl(opened, F_NOCACHE, 1) == 0 else { close(opened); return }
        directFD = opened
    }

    //* fills the file cache with every expert of the layer that isn't in it yet
    func readAhead() throws {
        _ = try mappedBuffers(experts: Array(0..<layout.expertsPerLayer))
    }

    private func readExpert(_ expert: Int, into destination: UnsafeMutableRawPointer) throws {
        let offset = layout.streamOffset + layout.expertOffset(layer: 0, expert: expert)
        guard let directFD, offset % UInt64(getpagesize()) == 0 else {
            return try readFull(into: destination, fileOffset: offset, count: Int(layout.expertStride))
        }
        let page = Int(getpagesize()), stride = Int(layout.expertStride)
        let part = (stride / MappedExperts.readSplit + page - 1) / page * page
        nonisolated(unsafe) let destination = destination
        nonisolated(unsafe) var failure: Error?
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: (stride + part - 1) / part) { index in
            let start = index * part
            do {
                try readFull(from: directFD, into: destination + start, fileOffset: offset + UInt64(start), count: min(part, stride - start))
            } catch { lock.lock(); failure = error; lock.unlock() }
        }
        if let failure { throw failure }
    }

    var canMapExperts: Bool {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return mapExperts() != nil
    }

    func mappedBuffers(experts: [Int]) throws -> [(buffer: MTLBuffer, offset: UInt64, size: UInt64)] {
        cacheLock.lock()
        let found = mapExperts()
        cacheLock.unlock()
        guard let mapped = found else { throw StreamerError.bufferWrapFailed }
        let missing = experts.filter { !mapped.isResident($0) }
        let stride = Int(layout.expertStride), page = Int(getpagesize())
        let part = (stride / MappedExperts.readSplit + page - 1) / page * page
        let parts = (stride + part - 1) / part
        nonisolated(unsafe) var failure: Error?
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: missing.count * parts) { index in
            do {
                let start = (index % parts) * part
                try mapped.withScratch(bytes: part) { scratch in
                    try readFull(into: scratch,
                                 fileOffset: layout.streamOffset + layout.expertOffset(layer: 0, expert: missing[index / parts]) + UInt64(start),
                                 count: min(part, stride - start))
                }
            } catch { lock.lock(); failure = error; lock.unlock() }
        }
        if let failure { throw failure }
        return experts.map { (mapped.buffers[$0], UInt64(0), layout.expertStride) }
    }

    private var nextSlot = 0
    private let cursorLock = NSLock()

    private var slotExpert: [Int]
    private var slotLastUse: [Int]
    private var expertUseCount: [Int]
    private var useClock = 0
    private let cacheLock = NSLock()

    public convenience init(layout: StreamLayout,
                            device: MTLDevice,
                            slotCount: Int,
                            cachePolicy: ExpertCachePolicy = .lfu) throws {
        try self.init(layout: layout,
                      device: device,
                      slotCount: slotCount,
                      cachePolicy: cachePolicy,
                      fileDescriptor: nil)
    }

    package init(layout: StreamLayout,
                 device: MTLDevice,
                 slotCount: Int,
                 cachePolicy: ExpertCachePolicy = .lfu,
                 fileDescriptor: Int32?) throws {
        precondition(slotCount > 0, "slotCount must be positive")
        self.layout = layout
        self.slotCount = slotCount
        self.cachePolicy = cachePolicy
        let pageSize = Int(getpagesize())

        let openedFD = fileDescriptor.map { fcntl($0, F_DUPFD_CLOEXEC, 0) }
            ?? open(layout.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard openedFD >= 0 else {
            throw StreamerError.openFailed(path: layout.path, errno: errno)
        }
        self.fd = openedFD
        var closeFDOnFailure = true
        defer { if closeFDOnFailure { close(openedFD) } }

        var fileStats = stat()
        guard fstat(openedFD, &fileStats) == 0,
              (fileStats.st_mode & S_IFMT) == S_IFREG,
              fileStats.st_size >= 0 else {
            throw StreamerError.openFailed(
                path: layout.path, errno: errno == 0 ? EINVAL : errno)
        }
        let (required, requiredOverflow) = layout.streamOffset
            .addingReportingOverflow(layout.streamSize)
        guard !requiredOverflow, UInt64(fileStats.st_size) >= required else {
            throw StreamerError.sizeMismatch(
                expected: requiredOverflow ? UInt64.max : required,
                actual: UInt64(fileStats.st_size))
        }
        guard layout.expertStride > 0,
              layout.expertStride <= UInt64(Int.max - (pageSize - 1)) else {
            throw StreamerError.invalidIOSplitConfiguration(
                "expertStride \(layout.expertStride) is not addressable")
        }

        let allocationSize = ((Int(layout.expertStride) + pageSize - 1) / pageSize) * pageSize
        self.slotAllocationSize = allocationSize
        var pointers: [UnsafeMutableRawPointer] = []
        var buffers: [MTLBuffer] = []
        pointers.reserveCapacity(slotCount)
        buffers.reserveCapacity(slotCount)

        func unwind() {
            for index in buffers.count..<pointers.count {
                free(pointers[index])
            }
        }

        for _ in 0..<slotCount {
            var raw: UnsafeMutableRawPointer?
            let result = posix_memalign(&raw, Self.scratchAlignment, allocationSize)
            guard result == 0, let pointer = raw else {
                unwind()
                throw StreamerError.allocFailed(errno: result)
            }
            pointers.append(pointer)
            guard let buffer = Self.wrapSlot(pointer, length: allocationSize, device: device) else {
                unwind()
                throw StreamerError.bufferWrapFailed
            }
            buffers.append(buffer)
        }

        self.slotPointers = pointers
        self.slotBuffers = buffers
        self.slotExpert = [Int](repeating: -1, count: slotCount)
        self.slotLastUse = [Int](repeating: 0, count: slotCount)
        self.expertUseCount = [Int](repeating: 0, count: max(1, layout.expertsPerLayer))
        closeFDOnFailure = false
    }

    deinit {
        close(fd)
        if let directFD { close(directFD) }
    }

    /// The buffer owns `pointer` from here on and frees it when released.
    private static func wrapSlot(_ pointer: UnsafeMutableRawPointer,
                                 length: Int,
                                 device: MTLDevice) -> MTLBuffer? {
        nonisolated(unsafe) let capturedPointer = pointer
        return device.makeBuffer(
            bytesNoCopy: pointer,
            length: length,
            options: .storageModeShared,
            deallocator: { _, _ in free(capturedPointer) })
    }

    /// A buffer allocated exactly like one of this streamer's slots.
    public func makeStagingBuffer() throws -> ExpertStagingBuffer {
        var raw: UnsafeMutableRawPointer?
        let result = posix_memalign(&raw, Self.scratchAlignment, slotAllocationSize)
        guard result == 0, let pointer = raw else {
            throw StreamerError.allocFailed(errno: result)
        }
        guard let buffer = Self.wrapSlot(pointer, length: slotAllocationSize,
                                         device: slotBuffers[0].device) else {
            free(pointer)
            throw StreamerError.bufferWrapFailed
        }
        return ExpertStagingBuffer(pointer: pointer, buffer: buffer)
    }

    /// Experts currently held in a slot.
    public func residentExperts() -> Set<Int> {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return Set(slotExpert.filter { $0 >= 0 })
    }

    /// Reads one expert into memory outside the slot pool, normally a staging
    /// buffer's `pointer` captured before any adoption could swap it.
    public func readEarly(expert: Int, into destination: UnsafeMutableRawPointer) throws {
        let regionOffset = layout.expertOffset(layer: 0, expert: expert)
        guard regionOffset + layout.expertStride <= layout.streamSize else {
            throw StreamerError.offsetOutOfRange(regionOffset)
        }
        try readExpert(expert, into: destination)
    }

    /// Puts `staging`'s buffer in the slot `plan` assigned to its miss at
    /// `index`, and leaves the slot's previous buffer in `staging`. Call it
    /// before the plan's buffers are bound, and execute the plan skipping
    /// `index`. The previous buffer was last used for an expert the plan
    /// evicted, the same condition under which a miss is read into it.
    public func adoptStagedExpert(_ staging: ExpertStagingBuffer,
                                  plan: ExpertCachePlan,
                                  index: Int) {
        precondition(plan.misses.contains(index), "only a planned miss can adopt a staged read")
        precondition(staging.buffer.length == slotAllocationSize,
                     "staging buffer size differs from this streamer's slots")
        let slot = plan.assignedSlots[index]
        cacheLock.lock()
        swap(&slotPointers[slot], &staging.pointer)
        swap(&slotBuffers[slot], &staging.buffer)
        cacheLock.unlock()
    }

    public func loadExpert(layer: Int, expert: Int) throws
        -> (buffer: MTLBuffer, offset: UInt64, size: UInt64) {
        cursorLock.lock()
        let slot = nextSlot
        nextSlot = (nextSlot + 1) % slotCount
        cursorLock.unlock()
        return try loadExpert(layer: layer, expert: expert, slot: slot)
    }

    public func loadExpert(layer: Int, expert: Int, slot: Int) throws
        -> (buffer: MTLBuffer, offset: UInt64, size: UInt64) {
        guard slot >= 0 && slot < slotCount else {
            throw StreamerError.slotOutOfRange(slot)
        }
        let regionOffset = layout.expertOffset(layer: layer, expert: expert)
        guard regionOffset + layout.expertStride <= layout.streamSize else {
            throw StreamerError.offsetOutOfRange(regionOffset)
        }
        if layer == 0 {
            try readExpert(expert, into: slotPointers[slot])
        } else {
            try readFull(into: slotPointers[slot], fileOffset: layout.streamOffset + regionOffset, count: Int(layout.expertStride))
        }
        return (slotBuffers[slot], 0, layout.expertStride)
    }

    public func loadExpertsCached(experts: [Int]) throws
        -> [(buffer: MTLBuffer, offset: UInt64, size: UInt64)] {
        try executeExpertCachePlan(planExpertsCached(experts: experts))
    }

    public func planExpertsCached(experts: [Int],
                                  avoidingSlots: Set<Int> = []) -> ExpertCachePlan {
        guard let plan = makeExpertCachePlan(experts: experts, avoidingSlots: avoidingSlots) else {
            preconditionFailure("expert cache cannot place requested misses")
        }
        return plan
    }

    public func planExpertsCachedIfPossible(experts: [Int],
                                            avoidingSlots: Set<Int> = []) -> ExpertCachePlan? {
        makeExpertCachePlan(experts: experts, avoidingSlots: avoidingSlots)
    }

    private func makeExpertCachePlan(experts: [Int],
                                     avoidingSlots rawAvoidingSlots: Set<Int>) -> ExpertCachePlan? {
        precondition(experts.count <= slotCount,
                     "expert cache needs at least \(experts.count) slots")
        let avoidingSlots = Set(rawAvoidingSlots.filter { $0 >= 0 && $0 < slotCount })

        cacheLock.lock()
        defer { cacheLock.unlock() }

        let clock = useClock + 1
        var assignedSlots = [Int](repeating: -1, count: experts.count)
        var reserved = [Bool](repeating: false, count: slotCount)

        for index in experts.indices {
            for slot in 0..<slotCount
                where !reserved[slot] && slotExpert[slot] == experts[index] {
                assignedSlots[index] = slot
                reserved[slot] = true
                break
            }
        }
        for slot in avoidingSlots where !reserved[slot] {
            reserved[slot] = true
        }

        let misses = experts.indices.filter { assignedSlots[$0] == -1 }
        let evictable = (0..<slotCount)
            .filter { !reserved[$0] }
            .sorted { shouldEvictSlot($0, before: $1) }
        guard misses.count <= evictable.count else { return nil }

        useClock = clock
        for expert in experts where expert >= 0 && expert < expertUseCount.count {
            expertUseCount[expert] &+= 1
        }
        for slot in assignedSlots where slot >= 0 {
            slotLastUse[slot] = clock
        }
        for (offset, index) in misses.enumerated() {
            let slot = evictable[offset]
            assignedSlots[index] = slot
            reserved[slot] = true
            slotExpert[slot] = -1
            slotLastUse[slot] = clock
        }

        return ExpertCachePlan(
            experts: experts,
            assignedSlots: assignedSlots,
            misses: misses,
            hits: experts.count - misses.count)
    }

    public func executeExpertCachePlan(_ plan: ExpertCachePlan) throws
        -> [(buffer: MTLBuffer, offset: UInt64, size: UInt64)] {
        try executeExpertCachePlan(plan, skippingMisses: [], beforeAdmitting: {})
    }

    /// Reads the plan's misses except `skippingMisses`, whose bytes arrive by
    /// another route (an adopted staged read). `beforeAdmitting` runs after
    /// this plan's reads and before any miss is marked resident; it must not
    /// return until the skipped misses' bytes are in place. It also runs when
    /// a foreground read fails, so no adopted writer can outlive recovery.
    public func executeExpertCachePlan(_ plan: ExpertCachePlan,
                                       skippingMisses: Set<Int>,
                                       beforeAdmitting: () throws -> Void) throws
        -> [(buffer: MTLBuffer, offset: UInt64, size: UInt64)] {
        precondition(plan.experts.count <= slotCount,
                     "expert cache plan exceeds slot count")
        precondition(plan.assignedSlots.count == plan.experts.count,
                     "expert cache plan slot count mismatch")

        let toRead = plan.misses.filter { !skippingMisses.contains($0) }
        let errorLock = NSLock()
        nonisolated(unsafe) var firstError: Error?
        DispatchQueue.concurrentPerform(iterations: toRead.count) { missOffset in
            let index = toRead[missOffset]
            do {
                _ = try self.loadExpert(
                    layer: 0,
                    expert: plan.experts[index],
                    slot: plan.assignedSlots[index])
            } catch {
                errorLock.lock()
                if firstError == nil { firstError = error }
                errorLock.unlock()
            }
        }
        let admission: Result<Void, any Error>
        do { try beforeAdmitting(); admission = .success(()) }
        catch { admission = .failure(error) }
        if let firstError {
            if case .failure(let drain) = admission {
                throw RequestCompletionFailure(primary: firstError, drain: drain)
            }
            throw firstError
        }
        try admission.get()

        cacheLock.lock()
        for index in plan.misses {
            slotExpert[plan.assignedSlots[index]] = plan.experts[index]
        }
        cacheLock.unlock()

        return expertCachePlanBuffers(plan)
    }

    public func expertCachePlanBuffers(_ plan: ExpertCachePlan)
        -> [(buffer: MTLBuffer, offset: UInt64, size: UInt64)] {
        precondition(plan.assignedSlots.count == plan.experts.count,
                     "expert cache plan slot count mismatch")
        cacheLock.lock()
        let buffers = slotBuffers
        cacheLock.unlock()
        return plan.assignedSlots.map { slot in
            (buffers[slot], UInt64(0), layout.expertStride)
        }
    }

    public func adviseExpertCachePlanMisses(_ plan: ExpertCachePlan) -> ExpertIOAdviceResult {
        let experts = plan.misses.map { plan.experts[$0] }
        return adviseRanges(expertAdviceRanges(experts: experts), requested: experts.count)
    }

    public func adviseExperts(experts: [Int]) -> ExpertIOAdviceResult {
        adviseRanges(expertAdviceRanges(experts: experts), requested: experts.count)
    }

    public func adviseExpertMisses(experts: [Int]) -> ExpertIOAdviceResult {
        cacheLock.lock()
        let misses = experts.filter { !slotExpert.contains($0) }
        cacheLock.unlock()
        return adviseRanges(expertAdviceRanges(experts: misses), requested: misses.count)
    }

    static func coalescedAdjacentAdviceRanges(_ ranges: [(offset: UInt64, count: UInt64)])
        -> [(offset: UInt64, count: UInt64)] {
        let sorted = ranges.filter { $0.count > 0 }.sorted {
            $0.offset == $1.offset ? $0.count < $1.count : $0.offset < $1.offset
        }
        var result: [(offset: UInt64, count: UInt64)] = []
        for range in sorted {
            guard var last = result.popLast() else {
                result.append(range)
                continue
            }
            let lastEnd = last.offset &+ last.count
            let rangeEnd = range.offset &+ range.count
            if range.offset <= lastEnd {
                last.count = max(lastEnd, rangeEnd) - last.offset
                result.append(last)
            } else {
                result.append(last)
                result.append(range)
            }
        }
        return result
    }

    private func shouldEvictSlot(_ lhs: Int, before rhs: Int) -> Bool {
        if cachePolicy == .lru {
            return slotLastUse[lhs] < slotLastUse[rhs]
        }
        let lhsExpert = slotExpert[lhs]
        let rhsExpert = slotExpert[rhs]
        if lhsExpert < 0 || rhsExpert < 0 {
            return lhsExpert < rhsExpert
        }
        let lhsCount = lhsExpert < expertUseCount.count ? expertUseCount[lhsExpert] : 0
        let rhsCount = rhsExpert < expertUseCount.count ? expertUseCount[rhsExpert] : 0
        if lhsCount != rhsCount { return lhsCount < rhsCount }
        return slotLastUse[lhs] < slotLastUse[rhs]
    }

    private func expertAdviceRanges(experts: [Int]) -> [(offset: UInt64, count: UInt64)] {
        experts.compactMap { expert in
            let regionOffset = layout.expertOffset(layer: 0, expert: expert)
            guard regionOffset + layout.expertStride <= layout.streamSize else { return nil }
            return (layout.streamOffset + regionOffset, layout.expertStride)
        }
    }

    private func adviseRanges(_ ranges: [(offset: UInt64, count: UInt64)],
                              requested: Int) -> ExpertIOAdviceResult {
        let coalesced = Self.coalescedAdjacentAdviceRanges(ranges)
        var failed = 0
        var bytes: UInt64 = 0
        var maxCallNanos: UInt64 = 0
        for range in coalesced {
            let result = RDAdvice.call(fd: fd, offset: range.offset, byteCount: range.count)
            if !result.succeeded { failed += 1 }
            bytes &+= result.requestedBytes
            maxCallNanos = max(maxCallNanos, result.elapsedNanos)
        }
        return ExpertIOAdviceResult(
            requested: requested,
            failed: failed,
            calls: coalesced.count,
            bytes: bytes,
            maxCallNanos: maxCallNanos)
    }

    private func readFull(from descriptor: Int32? = nil,
                          into destination: UnsafeMutableRawPointer,
                          fileOffset: UInt64,
                          count: Int) throws {
        var filled = 0
        while filled < count {
            let readCount = pread(
                descriptor ?? fd,
                destination.advanced(by: filled),
                count - filled,
                off_t(fileOffset) + off_t(filled))
            if readCount < 0 {
                // A signal can interrupt a read, and nothing was lost.
                if errno == EINTR { continue }
                throw StreamerError.preadFailed(errno: errno)
            }
            if readCount == 0 {
                throw StreamerError.sizeMismatch(expected: UInt64(count), actual: UInt64(filled))
            }
            filled += readCount
        }
    }

    /// Model-derived CPU-side scratch owned by this streamer: its aligned
    /// slot allocation. Diagnostic metadata for residency reporting, not an
    /// ownership or lifetime API.
    public var diagnosticSlotScratchBytes: UInt64 {
        UInt64(slotCount) * UInt64(slotAllocationSize)
    }
}

/// A routed-expert layer file mapped read-only, with one no-copy Metal buffer
/// per expert. Adapted from zw5/ane-fieldfare's MappedExpertLayer (Apache 2.0).
final class MappedExperts: @unchecked Sendable {
    // SAFETY: every stored property is a `let`. The buffers alias a
    // `PROT_READ` mapping, so neither the CPU nor the GPU can write through
    // them, and each buffer's deallocator keeps the mapping alive.

    /// Owns the mapping. Unmapped when the last expert buffer is released,
    /// so a command buffer still in flight never reads unmapped memory.
    private final class Mapping: @unchecked Sendable {
        let base: UnsafeMutableRawPointer
        let bytes: Int
        init(base: UnsafeMutableRawPointer, bytes: Int) {
            self.base = base
            self.bytes = bytes
        }
        deinit { munmap(base, bytes) }
    }

    /// Each expert read is split into this many concurrent `pread`s; one
    /// read at queue depth 1 leaves most SSD bandwidth idle.
    static let readSplit = 4
    /// Pages probed per residency check. An expert's pages are read and used
    /// together, so they age out together; a spread sample decides as well
    /// as every page, at a fraction of the `mincore` cost.
    static let residencyProbes = 8

    //* left free for everything else the app allocates
    static let spareAddressBytes = 512 * 1024 * 1024

    //* whether one free range of addresses is that long, which takes no memory to find out
    static func hasAddresses(for bytes: Int) -> Bool {
        guard let range = mmap(nil, bytes, PROT_NONE, MAP_PRIVATE | MAP_ANON, -1, 0), range != MAP_FAILED else { return false }
        munmap(range, bytes)
        return true
    }

    let buffers: [MTLBuffer]
    private let mapping: Mapping
    private let expertStarts: [UnsafeMutableRawPointer]
    private let pageSize: Int
    private let expertPages: Int
    private let scratchLock = NSLock()
    private var scratch: [UnsafeMutableRawPointer] = []

    /// Nil when the layout cannot be mapped expert by expert: an expert that
    /// does not start on a page boundary, or a mapping or buffer refused.
    init?(fd: Int32, layout: StreamLayout, device: MTLDevice, pageSize: Int) {
        let stride = Int(layout.expertStride)
        let length = (stride + pageSize - 1) / pageSize * pageSize
        guard stride > 0, layout.expertsPerLayer > 0,
              layout.streamOffset % UInt64(pageSize) == 0 else { return nil }
        let offsets = (0..<layout.expertsPerLayer).map { layout.expertOffset(layer: 0, expert: $0) }
        guard offsets.allSatisfy({ $0 % UInt64(pageSize) == 0 }),
              let last = offsets.max(), last + UInt64(length) <= layout.streamSize + UInt64(pageSize) else {
            return nil
        }
        let mappedBytes = Int(last) + length
        guard Self.hasAddresses(for: mappedBytes + Self.spareAddressBytes),
              let raw = mmap(nil, mappedBytes, PROT_READ, MAP_SHARED, fd, off_t(layout.streamOffset)),
              raw != MAP_FAILED else { return nil }
        let mapping = Mapping(base: raw, bytes: mappedBytes)
        var buffers: [MTLBuffer] = []
        buffers.reserveCapacity(offsets.count)
        for (expert, offset) in offsets.enumerated() {
            guard let buffer = device.makeBuffer(
                bytesNoCopy: raw + Int(offset), length: length, options: .storageModeShared,
                deallocator: { _, _ in withExtendedLifetime(mapping) {} }) else { return nil }
            buffer.label = "\((layout.path as NSString).lastPathComponent).e\(expert)"
            buffers.append(buffer)
        }
        self.mapping = mapping
        self.buffers = buffers
        self.expertStarts = offsets.map { raw + Int($0) }
        self.pageSize = pageSize
        self.expertPages = length / pageSize
    }

    deinit {
        for pointer in scratch { free(pointer) }
    }

    func isResident(_ expert: Int, probes requested: Int = MappedExperts.residencyProbes) -> Bool {
        guard expert >= 0, expert < expertStarts.count else { return false }
        let probes = max(1, min(requested, expertPages))
        var state: CChar = 0
        for probe in 0..<probes {
            let page = probe * (expertPages - 1) / max(1, probes - 1)
            guard mincore(expertStarts[expert] + page * pageSize, pageSize, &state) == 0,
                  state & CChar(MINCORE_INCORE) != 0 else { return false }
        }
        return true
    }

    /// A reusable destination for page-cache fills.
    func withScratch<T>(bytes: Int, _ body: (UnsafeMutableRawPointer) throws -> T) throws -> T {
        scratchLock.lock()
        var buffer = scratch.popLast()
        scratchLock.unlock()
        if buffer == nil {
            var raw: UnsafeMutableRawPointer?
            let result = posix_memalign(&raw, pageSize, bytes)
            guard result == 0, let raw else { throw StreamerError.allocFailed(errno: result) }
            buffer = raw
        }
        defer {
            scratchLock.lock()
            scratch.append(buffer!)
            scratchLock.unlock()
        }
        return try body(buffer!)
    }
}
