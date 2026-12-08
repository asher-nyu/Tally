#if os(macOS) && DEBUG
import AppKit
import SwiftUI

/// A new beta file keeps the shared Tally file type and default application.
nonisolated struct MacBetaLedgerWriter: DocumentWriter {
    let standardWriter: FileWrapperDocumentWriter<Ledger>
    let initialLedgerID: UUID
    let artwork: MacBetaDocumentArtwork

    @concurrent func write(
        snapshot: sending Ledger, to destination: sending URL,
        previous: sending Ledger?, progress: consuming Subprogress
    ) async throws {
        let createdHere = snapshot.id == initialLedgerID
        try await standardWriter.write(snapshot: snapshot, to: destination, previous: previous, progress: progress)
        if createdHere {
            await artwork.applyOnFirstSave(to: destination)
        }
    }
}

@MainActor
final class MacBetaDocumentArtwork {
    private static let image: NSImage? = {
        guard let source = Bundle.main.url(forResource: "TallyBetaDocument", withExtension: "icns") else { return nil }
        return NSImage(contentsOf: source)
    }()

    private var assigned = false

    func applyOnFirstSave(to url: URL) {
        // Native safe saves preserve Finder metadata, including a replacement icon chosen by the user.
        guard !assigned, let image = Self.image else { return }
        assigned = NSWorkspace.shared.setIcon(image, forFile: url.path, options: [])
    }
}
#endif
