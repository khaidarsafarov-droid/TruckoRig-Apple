import Foundation
import Observation
import SwiftUI

/// Soft delete with Undo: the row hides at once and is removed (with its receipt file) only when
/// the toast expires. A killed app never ran the removal, so the row is still there.
@MainActor
@Observable
final class ExpenseUndoController {
    static let shared = ExpenseUndoController()

    struct Pending: Equatable {
        let id: UUID
        let token: UUID
    }

    private(set) var pending: Pending?
    private(set) var hiddenIDs: Set<UUID> = []
    @ObservationIgnored private var commit: (() -> Void)?

    /// Starts the window for `id`. An earlier pending delete is committed first.
    func start(_ id: UUID, commit: @escaping () -> Void) {
        finishNow()
        let token = UUID()
        hiddenIDs.insert(id)
        self.commit = commit
        withAnimation { pending = Pending(id: id, token: token) }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(ExpenseRecordRules.undoWindowSeconds))
            guard let self, self.pending?.token == token else { return }
            self.finishNow()
        }
    }

    func undo() {
        guard let pending else { return }
        commit = nil
        hiddenIDs.remove(pending.id)
        withAnimation { self.pending = nil }
    }

    /// Runs the pending removal now (the toast expired, or a second delete started).
    func finishNow() {
        guard let pending else { return }
        let action = commit
        commit = nil
        action?()
        hiddenIDs.remove(pending.id)
        withAnimation { self.pending = nil }
    }
}
