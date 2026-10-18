#if os(macOS)
import Foundation

/// Keeps automatic last-window quit out of an in-progress native file handoff.
/// Tokens overlap when an Open or New action replaces the browser with a document.
@MainActor
final class MacDocumentPresentationActivity {
    private var operations: Set<UUID> = []
    var didChange: (@MainActor () -> Void)?

    var isActive: Bool { !operations.isEmpty }

    @discardableResult
    func begin() -> UUID {
        let operation = UUID()
        operations.insert(operation)
        didChange?()
        return operation
    }

    func finish(_ operation: UUID) {
        guard operations.remove(operation) != nil else { return }
        didChange?()
    }
}
#endif
