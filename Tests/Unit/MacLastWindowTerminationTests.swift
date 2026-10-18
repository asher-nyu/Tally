#if os(macOS)
import AppKit
import Foundation
import Testing
import UserNotifications
@testable import Tally

@MainActor
struct MacLastWindowTerminationTests {
    @Test func pendingReminderAdditionFinishesBeforeTerminationReply() async {
        let system = TerminationNotificationSystem()
        system.addGate = TerminationGate()
        system.coordinator.attach(system.ledger)
        let replies = TerminationReplies()
        let termination = termination(system, replies: replies)

        #expect(termination.request() == .terminateLater)
        #expect(await settle { system.addGate?.waiters == 1 })
        #expect(replies.values.isEmpty)
        #expect(system.requests.isEmpty)
        #expect(system.cache.first?.id == system.ledger.id)

        system.addGate?.open()
        #expect(await settle { replies.values == [true] })
        #expect(system.requests.count == 1)
        #expect(system.requests.values.first?.content.title == "Fictional membership")
        #expect(system.permissionRequests == 0)
    }

    @Test func pendingReminderRemovalFinishesBeforeTerminationReply() async {
        let system = TerminationNotificationSystem()
        system.coordinator.attach(system.ledger)
        await system.coordinator.reconcileNow()
        #expect(system.requests.count == 1)

        system.inspectionGate = TerminationGate()
        var disabled = system.ledger
        disabled.expenses[0].reminder = nil
        system.coordinator.attach(disabled)
        let replies = TerminationReplies()
        let termination = termination(system, replies: replies)
        #expect(termination.request() == .terminateLater)
        #expect(await settle { system.inspectionGate?.waiters == 1 })
        #expect(replies.values.isEmpty)
        #expect(system.requests.count == 1)

        system.inspectionGate?.open()
        #expect(await settle { replies.values == [true] })
        #expect(system.requests.isEmpty)
        #expect(system.removedIdentifiers.count == 1)
        #expect(system.cache.isEmpty)
    }

    @Test func anIdleDrainDoesNotRefreshUnchangedNotifications() async {
        let system = TerminationNotificationSystem()
        system.coordinator.attach(system.ledger)
        await system.coordinator.reconcileNow()
        let addCount = system.addCount
        let inspectionCount = system.inspectionCount
        let replies = TerminationReplies()
        let termination = termination(system, replies: replies)

        #expect(termination.request() == .terminateLater)
        #expect(await settle { replies.values == [true] })
        #expect(system.addCount == addCount)
        #expect(system.inspectionCount == inspectionCount)
        #expect(system.requests.count == 1)
    }

    @Test func backgroundSchedulingAndBookmarksFinishBeforeApproval() async {
        let background = TerminationGate()
        let bookmarks = TerminationGate()
        let replies = TerminationReplies()
        let termination = MacLastWindowTermination(dependencies: .init(
            finishReminders: {},
            finishBackgroundScheduling: { await background.wait() },
            finishBookmarks: { await bookmarks.wait() },
            hasOpenWindow: { false },
            reply: { replies.values.append($0) }
        ))

        #expect(termination.request() == .terminateLater)
        #expect(await settle { background.waiters == 1 })
        #expect(bookmarks.waiters == 0)
        #expect(replies.values.isEmpty)
        background.open()
        #expect(await settle { bookmarks.waiters == 1 })
        #expect(replies.values.isEmpty)
        bookmarks.open()
        #expect(await settle { replies.values == [true] })
    }

    @Test func repeatedQuitCallbacksShareOnePendingDrainAndOneReply() async {
        let gate = TerminationGate()
        let replies = TerminationReplies()
        var drains = 0
        let termination = MacLastWindowTermination(dependencies: .init(
            finishReminders: { drains += 1; await gate.wait() },
            finishBackgroundScheduling: {}, finishBookmarks: {},
            hasOpenWindow: { false }, reply: { replies.values.append($0) }
        ))

        #expect(termination.request() == .terminateLater)
        #expect(termination.request() == .terminateLater)
        #expect(await settle { gate.waiters == 1 })
        #expect(drains == 1)
        #expect(replies.values.isEmpty)
        gate.open()
        #expect(await settle { replies.values == [true] })
        #expect(drains == 1)
    }

    @Test func reopeningAWindowCancelsQuitWithoutCancellingSharedReminderWork() async {
        let system = TerminationNotificationSystem()
        system.addGate = TerminationGate()
        system.coordinator.attach(system.ledger)
        let replies = TerminationReplies()
        let termination = termination(system, replies: replies)

        #expect(termination.request() == .terminateLater)
        #expect(await settle { system.addGate?.waiters == 1 })
        replies.hasWindow = true
        termination.cancelIfWindowReopened()
        termination.cancelIfWindowReopened()
        #expect(replies.values == [false])

        system.addGate?.open()
        await system.coordinator.waitForPendingReconciliation()
        for _ in 0..<10 { await Task.yield() }
        #expect(system.requests.count == 1)
        #expect(replies.values == [false])
    }

    @Test func staleCompletionCannotApproveANewerQuitAttempt() async {
        let first = TerminationGate()
        let second = TerminationGate()
        let replies = TerminationReplies()
        var drains = 0
        let termination = MacLastWindowTermination(dependencies: .init(
            finishReminders: {
                drains += 1
                if drains == 1 { await first.wait() }
                else { await second.wait() }
            },
            finishBackgroundScheduling: {}, finishBookmarks: {},
            hasOpenWindow: { replies.hasWindow }, reply: { replies.values.append($0) }
        ))

        #expect(termination.request() == .terminateLater)
        #expect(await settle { first.waiters == 1 })
        replies.hasWindow = true
        termination.cancelIfWindowReopened()
        #expect(replies.values == [false])
        replies.hasWindow = false
        #expect(termination.request() == .terminateLater)
        #expect(await settle { second.waiters == 1 })
        first.open()
        for _ in 0..<10 { await Task.yield() }
        #expect(replies.values == [false])
        second.open()
        #expect(await settle { replies.values == [false, true] })
    }

    @Test func finalWindowRecheckWithdrawsQuitWithoutAnObserverCallback() async {
        let gate = TerminationGate()
        let replies = TerminationReplies()
        let termination = MacLastWindowTermination(dependencies: .init(
            finishReminders: { await gate.wait() },
            finishBackgroundScheduling: {}, finishBookmarks: {},
            hasOpenWindow: { replies.hasWindow }, reply: { replies.values.append($0) }
        ))
        #expect(termination.request() == .terminateLater)
        #expect(await settle { gate.waiters == 1 })
        replies.hasWindow = true
        gate.open()
        #expect(await settle { replies.values == [false] })
    }

    private func termination(_ system: TerminationNotificationSystem, replies: TerminationReplies) -> MacLastWindowTermination {
        MacLastWindowTermination(dependencies: .init(
            finishReminders: { await system.coordinator.waitForPendingReconciliation() },
            finishBackgroundScheduling: {}, finishBookmarks: {},
            hasOpenWindow: { replies.hasWindow }, reply: { replies.values.append($0) }
        ))
    }

    private func settle(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<200 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }
}

@MainActor
private final class TerminationReplies {
    var values: [Bool] = []
    var hasWindow = false
}

@MainActor
private final class TerminationGate {
    private var continuations: [CheckedContinuation<Void, Never>] = []
    private var isOpen = false
    var waiters: Int { continuations.count }

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { continuations.append($0) }
    }

    func open() {
        isOpen = true
        let pending = continuations
        continuations.removeAll()
        for continuation in pending { continuation.resume() }
    }
}

@MainActor
private final class TerminationNotificationSystem {
    let ledger = Ledger(expenses: [
        Expense(merchant: "Fictional membership", amountMinor: 1_200, billingDay: 15,
                reminder: PaymentReminder())
    ])
    var requests: [String: UNNotificationRequest] = [:]
    var cache: [Ledger] = []
    var addGate: TerminationGate?
    var inspectionGate: TerminationGate?
    var addCount = 0
    var inspectionCount = 0
    var permissionRequests = 0
    var removedIdentifiers: [String] = []

    lazy var coordinator: NotificationCoordinator = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(year: 2026, month: 10, day: 1, hour: 12))!
        return NotificationCoordinator(dependencies: .init(
            authorization: { .authorized },
            requestAuthorization: { self.permissionRequests += 1; return true },
            pendingIdentifiers: {
                self.inspectionCount += 1
                await self.inspectionGate?.wait()
                return Array(self.requests.keys)
            },
            add: { request in
                self.addCount += 1
                await self.addGate?.wait()
                self.requests[request.identifier] = request
            },
            remove: { identifiers in
                self.removedIdentifiers += identifiers
                for identifier in identifiers { self.requests.removeValue(forKey: identifier) }
            },
            configure: { _ in }, loadCache: { self.cache }, saveCache: { self.cache = $0 },
            openWebsite: { _ in true }, now: { now }, calendar: { calendar }
        ), debounceNanoseconds: 0)
    }()
}
#endif
