#if os(macOS)
import AppKit
import Foundation
import OSLog

enum MacLaunchEnvironment {
    static let defaults: UserDefaults = {
        #if DEBUG
        if MacLaunchTestSupport.isEnabled,
           let token = ProcessInfo.processInfo.environment["TALLY_LAUNCH_TEST_SESSION"],
           let session = UUID(uuidString: token) {
            return UserDefaults(suiteName: "TallyLaunchSettingsTests.\(session.uuidString)")!
        }
        #endif
        return .standard
    }()

    static var isEnabled: Bool {
        #if DEBUG
        if MacLaunchTestSupport.isEnabled { return true }
        if ProcessInfo.processInfo.arguments.contains("--ui-testing")
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil { return false }
        #endif
        return true
    }
}

final class TallyMacAppDelegate: NSObject, NSApplicationDelegate {
    private var automaticTerminationRequested = false
    private var isTerminating = false
    private var windowObservers: [NSObjectProtocol] = []
    private var routedOpenItems: [RoutedOpenItem] = []
    private lazy var lastWindowTermination = MacLastWindowTermination(dependencies: .init(
        finishReminders: { await NotificationCoordinator.shared.waitForPendingReconciliation() },
        finishBackgroundScheduling: { await ReminderBackgroundRefresh.shared.waitForScheduling() },
        finishBookmarks: { await MacLaunchCoordinator.shared.waitForPendingBookmarks() },
        hasOpenWindow: { [weak self] in self?.hasActiveUserInterface ?? false },
        reply: { [weak self] shouldTerminate in
            self?.automaticTerminationRequested = false
            NSApp.reply(toApplicationShouldTerminate: shouldTerminate)
        }
    ))

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Closing a file panel's temporary sheet or replacing the browser with
        // a document is not the user closing Tally's last window.
        guard !hasActiveUserInterface else { return false }
        automaticTerminationRequested = true
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // AppKit has already reviewed any document saves before this callback.
        // Only automatic last-window quit needs this app-work completion step.
        guard automaticTerminationRequested else { return .terminateNow }
        return lastWindowTermination.request()
    }

    func applicationWillTerminate(_ notification: Notification) {
        // This notification is only sent after native quit/save decisions have
        // completed. A cancelled explicit Quit must not leave a keepalive flag.
        isTerminating = true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        for name in [NSWindow.didBecomeMainNotification, NSWindow.didBecomeKeyNotification] {
            windowObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.routeDocumentOpenCommands()
                    self?.lastWindowTermination.cancelIfWindowReopened()
                }
            })
        }
        for name in [NSApplication.didBecomeActiveNotification, NSMenu.didBeginTrackingNotification] {
            windowObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.routeDocumentOpenCommands() }
            })
        }
        let coordinator = MacLaunchCoordinator.shared
        coordinator.presentationStateDidChange = { [weak self] in
            guard let self, !self.isTerminating else { return }
            if self.hasActiveUserInterface {
                self.lastWindowTermination.cancelIfWindowReopened()
            } else {
                self.requestAutomaticTerminationIfIdle()
            }
        }
        coordinator.startTracking()
        routeDocumentOpenCommands()
        // Finder opens and printing are handled by the native document controller.
        // Only an ordinary app launch should apply the launch preference.
        let isDefaultLaunch = (notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? NSNumber)?.boolValue ?? true
        if isDefaultLaunch { coordinator.openFromAppIcon() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard MacLaunchEnvironment.isEnabled else { return true }
        let documents = NSDocumentController.shared.documents
        if let document = documents.first(where: { $0.windowControllers.contains { $0.window?.isMainWindow == true } }) ?? documents.last {
            document.showWindows()
            return false
        }
        MacLaunchCoordinator.shared.openFromAppIcon()
        return false
    }

    @IBAction func openDocument(_ sender: Any?) {
        MacLaunchCoordinator.shared.showFileBrowser()
    }

    private var hasActiveUserInterface: Bool {
        MacLaunchCoordinator.shared.hasPendingPresentation || NSApp.windows.contains {
            // Keep native Open/Save panels alive, but unrelated utility panels
            // do not change AppKit's last-window policy.
            (!($0 is NSPanel) || $0 is NSSavePanel) && ($0.isVisible || $0.isMiniaturized)
        }
    }

    private func requestAutomaticTerminationIfIdle() {
        guard !automaticTerminationRequested, !isTerminating,
              !hasActiveUserInterface else { return }
        automaticTerminationRequested = true
        NSApp.terminate(nil)
    }

    /// Replace only the public Open action; the native File menu and its recent
    /// documents, saving, moving, and other commands remain owned by SwiftUI.
    private func routeDocumentOpenCommands() {
        let openAction = #selector(NSDocumentController.openDocument(_:))
        routedOpenItems.removeAll { entry in
            guard let item = entry.item else { return true }
            guard item.action != openAction else { return false }
            // SwiftUI may repurpose an existing item. Do not leave our target
            // attached to its new action or overwrite that new action.
            if (item.target as AnyObject?) === self { item.target = entry.nativeTarget }
            return true
        }
        func route(_ menu: NSMenu) {
            for item in menu.items {
                if item.action == openAction, (item.target as AnyObject?) !== self {
                    let entry = RoutedOpenItem(item: item, nativeTarget: item.target as AnyObject?)
                    if let index = routedOpenItems.firstIndex(where: { $0.item === item }) {
                        routedOpenItems[index] = entry
                    } else {
                        routedOpenItems.append(entry)
                    }
                    item.target = self
                }
                if let submenu = item.submenu { route(submenu) }
            }
        }
        if let menu = NSApp.mainMenu { route(menu) }
    }

    private struct RoutedOpenItem {
        weak var item: NSMenuItem?
        weak var nativeTarget: AnyObject?
    }
}

/// Owns the launch choice and file-access grants, while NSDocument owns the files.
@MainActor
final class MacLaunchCoordinator: NSObject {
    static let shared = MacLaunchCoordinator()
    nonisolated private static let logger = Logger(subsystem: "com.asherbloom.Tally", category: "Launch")
    private let store = MacLastUsedFileStore(defaults: MacLaunchEnvironment.defaults)
    private let fileQueue = DispatchQueue(label: "com.asherbloom.Tally.last-file", qos: .utility)
    private var observers: [NSObjectProtocol] = []
    private weak var lastDocument: NSDocument?
    private var lastRecordedURL: URL?
    private var launchTask: Task<Void, Never>?
    private var browserPresented = false
    private var browserPanel: NSOpenPanel?
    private let presentationActivity = MacDocumentPresentationActivity()
    private var pendingNewDocuments: [ObjectIdentifier: PendingNewDocument] = [:]
    private var retainedAccess: [ObjectIdentifier: MacLastUsedFileStore.ResolvedFile] = [:]

    var presentationStateDidChange: (@MainActor () -> Void)?
    var hasPendingPresentation: Bool { presentationActivity.isActive }

    private override init() {
        super.init()
        presentationActivity.didChange = { [weak self] in self?.presentationStateDidChange?() }
    }

    func startTracking() {
        guard MacLaunchEnvironment.isEnabled, observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSWindow.didBecomeMainNotification, object: nil, queue: .main) { [weak self] notification in
            guard let window = notification.object as? NSWindow else { return }
            Task { @MainActor [weak self, weak window] in
                guard let window, let document = NSDocumentController.shared.document(for: window) else { return }
                self?.record(document)
                self?.finishPresentedNewDocuments()
            }
        })
        observers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                await Task.yield()
                self?.releaseClosedDocuments()
            }
        })
    }

    /// Called when the native document becomes available or changes its location.
    func documentLocationChanged(_ document: NSDocument) {
        guard MacLaunchEnvironment.isEnabled else { return }
        if document === lastDocument || document.windowControllers.contains(where: { $0.window?.isMainWindow == true }) {
            record(document)
        }
    }

    private func record(_ document: NSDocument) {
        guard MacLaunchEnvironment.isEnabled, let url = document.fileURL else { return }
        guard document !== lastDocument || url != lastRecordedURL else { return }
        lastDocument = document
        lastRecordedURL = url
        let store = store
        // Keep requests ordered without blocking the interface on a file provider.
        fileQueue.async { [weak self, weak document] in
            do { try store.remember(url) }
            catch {
                Self.logger.notice("Could not remember a document: \(error.localizedDescription, privacy: .private)")
                Task { @MainActor [weak self, weak document] in
                    guard let self, let document, self.lastDocument === document,
                          self.lastRecordedURL == url else { return }
                    self.lastRecordedURL = nil
                }
            }
        }
        releaseClosedDocuments()
    }

    func openFromAppIcon() {
        guard MacLaunchEnvironment.isEnabled, launchTask == nil, !browserPresented else { return }
        guard NSDocumentController.shared.documents.isEmpty else { return }
        let presentation = presentationActivity.begin()
        launchTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.launchTask = nil
                self.presentationActivity.finish(presentation)
            }
            let behavior = TallyLaunchBehavior(rawValue: MacLaunchEnvironment.defaults.string(forKey: TallyLaunchBehavior.preferenceKey) ?? "") ?? .lastUsedFile
            let hadBookmark = MacLaunchEnvironment.defaults.data(forKey: MacLastUsedFileStore.bookmarkKey) != nil
            if behavior == .lastUsedFile, let access = await self.resolveLastFile() {
                guard !Task.isCancelled, NSDocumentController.shared.documents.isEmpty else {
                    access.stopAccessing()
                    return
                }
                if let document = await self.open(access.url) {
                    self.retainedAccess[ObjectIdentifier(document)] = access
                    self.record(document)
                    return
                }
                access.stopAccessing()
            }
            // Earlier versions relied on AppKit's recent documents and did not
            // save our bookmark. Adopt that existing selection only on upgrade;
            // an unavailable saved bookmark must never open a different file.
            if behavior == .lastUsedFile, !hadBookmark,
               let recent = self.upgradeRecentFile(), await self.canReopen(recent) {
                guard !Task.isCancelled, NSDocumentController.shared.documents.isEmpty else { return }
                if let document = await self.open(recent) {
                    self.record(document)
                    return
                }
            }
            guard !Task.isCancelled, NSDocumentController.shared.documents.isEmpty else { return }
            self.showFileBrowser()
        }
    }

    private func resolveLastFile() async -> MacLastUsedFileStore.ResolvedFile? {
        let store = store
        return await withCheckedContinuation { continuation in
            fileQueue.async {
                do { continuation.resume(returning: try store.resolve()) }
                catch {
                    Self.logger.notice("Could not resolve the previous document: \(error.localizedDescription, privacy: .private)")
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func upgradeRecentFile() -> URL? {
        #if DEBUG
        // The native recent list belongs to the user even when preferences use
        // an isolated suite. Launch tests must never consume that history.
        if MacLaunchTestSupport.isEnabled { return MacLaunchTestSupport.legacyRecentFileURL }
        #endif
        guard let url = NSDocumentController.shared.recentDocumentURLs.first,
              url.isFileURL, url.pathExtension.lowercased() == "tally" else { return nil }
        return url
    }

    private func canReopen(_ url: URL) async -> Bool {
        await withCheckedContinuation { continuation in
            fileQueue.async {
                switch MacDocumentLifetimeInspection.inspect(url) {
                case .missing, .inTrash: continuation.resume(returning: false)
                case .present, .evicted, .unknown: continuation.resume(returning: true)
                }
            }
        }
    }

    private func open(_ url: URL, presentErrors: Bool = false) async -> NSDocument? {
        let presentation = presentationActivity.begin()
        return await withCheckedContinuation { continuation in
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { document, _, error in
                if let error {
                    Self.logger.notice("Could not open a document: \(error.localizedDescription, privacy: .private)")
                    if presentErrors { NSApp.presentError(error) }
                }
                self.presentationActivity.finish(presentation)
                continuation.resume(returning: document)
            }
        }
    }

    func showFileBrowser() {
        guard !browserPresented else { return }
        browserPresented = true
        let presentation = presentationActivity.begin()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = TallyDocument.readableContentTypes
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        #if DEBUG
        if MacLaunchTestSupport.isEnabled { panel.directoryURL = MacLaunchTestSupport.fixtureDirectoryURL }
        #endif
        let create = NSButton(title: "New Document", target: self, action: #selector(createDocumentFromBrowser(_:)))
        create.setAccessibilityIdentifier("newDocumentFromBrowserButton")
        create.sizeToFit()
        panel.accessoryView = create
        panel.isAccessoryViewDisclosed = true
        browserPanel = panel
        panel.begin { [weak self, weak panel] response in
            guard let self else { return }
            self.browserPresented = false
            self.browserPanel = nil
            if response == .OK, let urls = panel?.urls, !urls.isEmpty {
                // Transfer activity before finishing the panel callback, so an
                // automatic quit cannot slip between dismissal and Task start.
                let opening = self.presentationActivity.begin()
                Task { @MainActor in
                    defer { self.presentationActivity.finish(opening) }
                    for url in urls { _ = await self.open(url, presentErrors: true) }
                }
            }
            self.presentationActivity.finish(presentation)
        }
    }

    @objc private func createDocumentFromBrowser(_ sender: Any?) {
        guard let panel = browserPanel, browserPresented else { return }
        // The browser's ordinary Cancel result cannot tell SwiftUI's New action
        // from cancellation. Own this public action and its handoff explicitly.
        let presentation = presentationActivity.begin()
        panel.cancel(nil)
        do {
            let document = try NSDocumentController.shared.openUntitledDocumentAndDisplay(true)
            pendingNewDocuments[ObjectIdentifier(document)] = PendingNewDocument(document: document, presentation: presentation)
            finishPresentedNewDocuments()
        } catch {
            NSApp.presentError(error)
            presentationActivity.finish(presentation)
        }
    }

    private func finishPresentedNewDocuments() {
        let openIDs = Set(NSDocumentController.shared.documents.map(ObjectIdentifier.init))
        for (id, pending) in pendingNewDocuments {
            let hasPresentedWindow = pending.document?.windowControllers.contains { controller in
                guard controller.isWindowLoaded, let window = controller.window else { return false }
                return window.isVisible || window.isMiniaturized
            } ?? false
            if hasPresentedWindow || pending.document == nil || !openIDs.contains(id) {
                pendingNewDocuments.removeValue(forKey: id)
                presentationActivity.finish(pending.presentation)
            }
        }
    }

    private struct PendingNewDocument {
        weak var document: NSDocument?
        let presentation: UUID
    }

    private func releaseClosedDocuments() {
        finishPresentedNewDocuments()
        let openIDs = Set(NSDocumentController.shared.documents.map(ObjectIdentifier.init))
        for id in retainedAccess.keys where !openIDs.contains(id) {
            retainedAccess.removeValue(forKey: id)?.stopAccessing()
        }
    }

    /// Drain the ordered bookmark queue without blocking AppKit's termination loop.
    func waitForPendingBookmarks() async {
        guard MacLaunchEnvironment.isEnabled else { return }
        await withCheckedContinuation { continuation in
            fileQueue.async { continuation.resume() }
        }
    }
}
#endif
