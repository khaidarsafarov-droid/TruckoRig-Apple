import BackgroundTasks
import Foundation

/// Calls `setTaskCompleted` once. The expiration handler and the finished work can both try to
/// complete the same `BGTask`; the system expects exactly one call.
final class BackgroundTaskOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    /// `true` the first time only.
    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }

    func complete(_ task: BGTask, success: Bool) {
        if claim() { task.setTaskCompleted(success: success) }
    }
}
