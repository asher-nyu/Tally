#if os(macOS)
import AppKit
import Foundation

/// Finishes app-owned work after the final user window or file browser closes.
/// Document saving and explicit Quit remain under the native document controller.
@MainActor
final class MacLastWindowTermination {
    struct Dependencies {
        var finishReminders: @MainActor () async -> Void
        var finishBackgroundScheduling: @MainActor () async -> Void
        var finishBookmarks: @MainActor () async -> Void
        var hasOpenWindow: @MainActor () -> Bool
        var reply: @MainActor (Bool) -> Void
    }

    private let dependencies: Dependencies
    private var task: Task<Void, Never>?
    private var attempt = UUID()

    init(dependencies: Dependencies) { self.dependencies = dependencies }

    func request() -> NSApplication.TerminateReply {
        guard task == nil else { return .terminateLater }
        let attempt = UUID()
        self.attempt = attempt
        task = Task { [weak self] in
            guard let self else { return }
            await dependencies.finishReminders()
            guard !Task.isCancelled, self.attempt == attempt else { return }
            await dependencies.finishBackgroundScheduling()
            guard !Task.isCancelled, self.attempt == attempt else { return }
            await dependencies.finishBookmarks()
            guard !Task.isCancelled, self.attempt == attempt else { return }
            task = nil
            dependencies.reply(!dependencies.hasOpenWindow())
        }
        return .terminateLater
    }

    /// A new window or document presentation withdraws only this automatic quit.
    /// Shared notification work continues independently of the cancelled waiter.
    func cancelIfWindowReopened() {
        guard task != nil, dependencies.hasOpenWindow() else { return }
        attempt = UUID()
        task?.cancel()
        task = nil
        dependencies.reply(false)
    }
}
#endif
