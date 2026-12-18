// A folder switch can also unblock cold start. Snapshot the queue before invoking
// any completion so reentrant switches enqueue work for the next landing.
final class GGFolderSwitchCompletions {
    private var pending: [() -> Void] = []

    func append(_ completion: @escaping () -> Void) {
        self.pending.append(completion)
    }

    func take(including completion: (() -> Void)?) -> (() -> Void)? {
        guard !self.pending.isEmpty else { return completion }
        let queued = self.pending
        self.pending = []
        return {
            completion?()
            queued.forEach { $0() }
        }
    }
}
