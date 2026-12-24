import Foundation

/// Caps concurrent requests and spaces out their starts, so the app never sends
/// Weibo a burst; backs off further when Weibo signals rate limiting.
actor RequestThrottle {
    let maxConcurrent: Int
    let minInterval: Duration
    private let clock = ContinuousClock()

    private var running = 0
    /// Waiters for a slot, first come first served.
    /// batch12 H15: waiters carry an id so a cancelled task
    /// can be removed instead of holding its slot until
    /// release reaches it.
    private var waiters: [(id: UUID, continuation: CheckedContinuation<Void, Error>)] = []
    private var nextStart: ContinuousClock.Instant?
    private var backOffUntil: ContinuousClock.Instant?
    private var backOff: Duration = .zero

    private static let firstBackOff: Duration = .seconds(5)
    private static let maxBackOff: Duration = .seconds(60)

    init(maxConcurrent: Int = 2, minInterval: Duration = .milliseconds(500)) {
        self.maxConcurrent = maxConcurrent
        self.minInterval = minInterval
    }

    /// Waits for a free slot and the next allowed start time.
    ///
    /// Every call that returns must be paired with exactly one [release].
    /// batch12 H15: throws CancellationError when the waiting
    /// task is cancelled (waiter removed, no slot consumed) or
    /// when cancelled during the spacing sleep (slot released
    /// before throwing). Callers must not pair a throw with
    /// [release]. The old version ignored cancellation: a
    /// cancelled waiter kept its place, took the slot, and
    /// `try?` swallowed the sleep cancellation, so pages that
    /// had already gone away still queued real requests.
    func acquire() async throws {
        try Task.checkCancellation()
        if running < maxConcurrent {
            running += 1
        } else {
            // [release] hands its slot straight over.
            let id = UUID()
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    waiters.append((id: id, continuation: continuation))
                }
            } onCancel: {
                Task { await self.cancelWaiter(id) }
            }
            // Cancelled after the slot was handed over but
            // before resuming here: give the slot back.
            if Task.isCancelled {
                release()
                throw CancellationError()
            }
        }
        let now = clock.now
        var start = now
        if let nextStart { start = max(start, nextStart) }
        if let backOffUntil { start = max(start, backOffUntil) }
        nextStart = start + minInterval
        if start > now {
            do {
                try await clock.sleep(until: start)
            } catch {
                release()
                throw CancellationError()
            }
        }
    }

    private func cancelWaiter(_ id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: index).continuation.resume(throwing: CancellationError())
    }

    func release() {
        if waiters.isEmpty {
            running = max(0, running - 1)
        } else {
            waiters.removeFirst().continuation.resume()
        }
    }

    /// Delays later requests, doubling the pause on each consecutive call.
    func backOffMore() {
        backOff = backOff == .zero ? Self.firstBackOff : min(backOff * 2, Self.maxBackOff)
        backOffUntil = clock.now + backOff
    }

    func resetBackOff() {
        backOff = .zero
        // batch12: also clear the deadline, or a reset still
        // waits out the old backOffUntil.
        backOffUntil = nil
    }
}
