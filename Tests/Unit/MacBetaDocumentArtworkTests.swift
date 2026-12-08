#if os(macOS) && DEBUG
import AppKit
import Testing
import UniformTypeIdentifiers
@testable import Tally

@MainActor
struct MacBetaDocumentArtworkTests {
    @Test func subsequentSavesRespectAUserAssignedIcon() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let document = directory.appending(path: "Example.tally")
        try LedgerCodec.encode(Ledger()).write(to: document)
        let resourceFork = document.appending(path: "..namedfork/rsrc")
        let artwork = MacBetaDocumentArtwork()
        artwork.applyOnFirstSave(to: document)
        let betaIcon = try Data(contentsOf: resourceFork)
        #expect(!betaIcon.isEmpty)

        let replacement = NSWorkspace.shared.icon(for: .folder)
        try #require(NSWorkspace.shared.setIcon(replacement, forFile: document.path, options: []))
        let userIcon = try Data(contentsOf: resourceFork)
        #expect(userIcon != betaIcon)
        artwork.applyOnFirstSave(to: document)
        #expect(try Data(contentsOf: resourceFork) == userIcon)
    }
}
#endif
