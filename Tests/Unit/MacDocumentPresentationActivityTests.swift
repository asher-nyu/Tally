#if os(macOS)
import Foundation
import Testing
@testable import Tally

@MainActor
struct MacDocumentPresentationActivityTests {
    @Test func cancellingTheOnlyBrowserLeavesNoPendingPresentation() {
        let activity = MacDocumentPresentationActivity()
        var observations: [Bool] = []
        activity.didChange = { observations.append(activity.isActive) }
        let browser = activity.begin()
        #expect(activity.isActive)
        activity.finish(browser)
        #expect(!activity.isActive)
        #expect(observations == [true, false])
    }

    @Test func newDocumentKeepsTheHandoffActiveAfterTheBrowserDismisses() {
        let activity = MacDocumentPresentationActivity()
        var idleTransitions = 0
        activity.didChange = { if !activity.isActive { idleTransitions += 1 } }
        let browser = activity.begin()
        let creation = activity.begin()
        activity.finish(browser)
        #expect(activity.isActive)
        #expect(idleTransitions == 0)

        activity.finish(creation)
        #expect(!activity.isActive)
        #expect(idleTransitions == 1)
    }

    @Test func openingSeveralFilesRetainsTheBatchBetweenNativeCompletions() {
        let activity = MacDocumentPresentationActivity()
        let browser = activity.begin()
        let batch = activity.begin()
        activity.finish(browser)
        let firstFile = activity.begin()
        activity.finish(firstFile)
        #expect(activity.isActive)
        let secondFile = activity.begin()
        activity.finish(secondFile)
        #expect(activity.isActive)

        activity.finish(batch)
        #expect(!activity.isActive)
    }

    @Test func anOldOrRepeatedCompletionCannotFinishANewerOperation() {
        let activity = MacDocumentPresentationActivity()
        var changes = 0
        activity.didChange = { changes += 1 }
        let first = activity.begin()
        activity.finish(first)
        let second = activity.begin()
        activity.finish(first)
        activity.finish(UUID())
        #expect(activity.isActive)
        #expect(changes == 3)

        activity.finish(second)
        #expect(!activity.isActive)
        #expect(changes == 4)
    }

    @Test func replacingAnOperationDuringIdleNotificationKeepsItsOwnToken() throws {
        let activity = MacDocumentPresentationActivity()
        var replacement: UUID?
        activity.didChange = {
            if !activity.isActive, replacement == nil { replacement = activity.begin() }
        }
        let initial = activity.begin()
        activity.finish(initial)
        #expect(activity.isActive)
        #expect(replacement != nil)

        activity.didChange = nil
        activity.finish(try #require(replacement))
        #expect(!activity.isActive)
    }
}
#endif
