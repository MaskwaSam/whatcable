import Combine
import Foundation
import WhatCableCore

enum SavedCableStoreError: LocalizedError {
    case libraryUnavailable(String)
    case libraryChanged
    case cableNotFound
    case emptyName
    case emptySetupName

    var errorDescription: String? {
        switch self {
        case .libraryUnavailable(let reason):
            return "The saved-cable library is read-only until this problem is resolved: \(reason)"
        case .libraryChanged:
            return "The saved-cable library changed in another app instance. Close the other copy of WhatCable and reopen this one before saving again."
        case .cableNotFound:
            return "That saved cable no longer exists."
        case .emptyName:
            return "Give the cable a name before saving it."
        case .emptySetupName:
            return "Give this test setup a name before recording it."
        }
    }
}

/// Main-actor facade over the versioned local JSON library. Mutations are
/// written atomically before the published in-memory value changes, so a disk
/// error can never make the UI claim a test was saved when it was not.
@MainActor
final class SavedCableStore: ObservableObject {
    static let shared = SavedCableStore()

    @Published private(set) var library: SavedCableLibrary
    @Published private(set) var loadError: String?

    let fileURL: URL
    private let persistence: SavedCableLibraryPersistence
    private var writesBlocked = false

    init(fileURL: URL = SavedCableStore.defaultFileURL()) {
        self.fileURL = fileURL
        self.persistence = SavedCableLibraryPersistence(fileURL: fileURL)
        do {
            self.library = try persistence.load()
            self.loadError = nil
        } catch {
            // Do not silently replace a newer or damaged file with an empty
            // library. The user can preserve/recover it before trying again.
            self.library = SavedCableLibrary()
            self.loadError = error.localizedDescription
            self.writesBlocked = true
        }
    }

    var cables: [SavedCableRecord] {
        library.cables.sorted {
            if $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    func cable(id: UUID) -> SavedCableRecord? {
        library.cables.first { $0.id == id }
    }

    func matches(for signature: CableHardwareSignature?) -> CableMatchResult {
        library.matches(for: signature)
    }

    func reload() {
        do {
            library = try persistence.load()
            loadError = nil
            writesBlocked = false
        } catch {
            loadError = error.localizedDescription
            writesBlocked = true
        }
    }

    @discardableResult
    func createAndRecord(
        name: String,
        note: String?,
        signature: CableHardwareSignature?,
        session: CableTestSession
    ) throws -> UUID {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { throw SavedCableStoreError.emptyName }
        guard !session.setupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SavedCableStoreError.emptySetupName
        }

        var next = library
        var id = UUID()
        while next.cables.contains(where: { $0.shortCode == SavedCableRecord.makeShortCode(for: id) }) {
            id = UUID()
        }
        var record = SavedCableRecord(
            id: id,
            name: cleanName,
            note: cleanOptional(note),
            knownSignatures: signature.map { [$0] } ?? []
        )
        record.append(session, signature: signature)
        next.cables.append(record)
        try commit(next)
        return id
    }

    func record(
        session: CableTestSession,
        for cableID: UUID,
        signature: CableHardwareSignature?
    ) throws {
        guard !session.setupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SavedCableStoreError.emptySetupName
        }
        var next = library
        guard let index = next.cables.firstIndex(where: { $0.id == cableID }) else {
            throw SavedCableStoreError.cableNotFound
        }
        next.cables[index].append(session, signature: signature)
        try commit(next)
    }

    func rename(cableID: UUID, name: String, note: String?) throws {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { throw SavedCableStoreError.emptyName }
        var next = library
        guard let index = next.cables.firstIndex(where: { $0.id == cableID }) else {
            throw SavedCableStoreError.cableNotFound
        }
        next.cables[index].name = cleanName
        next.cables[index].note = cleanOptional(note)
        next.cables[index].updatedAt = Date()
        try commit(next)
    }

    func delete(cableID: UUID) throws {
        var next = library
        guard next.cables.contains(where: { $0.id == cableID }) else {
            throw SavedCableStoreError.cableNotFound
        }
        next.cables.removeAll { $0.id == cableID }
        try commit(next)
    }

    private func commit(_ proposed: SavedCableLibrary) throws {
        if writesBlocked {
            throw SavedCableStoreError.libraryUnavailable(loadError ?? "Unknown storage error")
        }
        if FileManager.default.fileExists(atPath: fileURL.path) {
            let diskLibrary = try persistence.load()
            guard diskLibrary.revision == library.revision else {
                throw SavedCableStoreError.libraryChanged
            }
        }
        var next = proposed
        next.revision = UUID()
        try persistence.save(next)
        library = next
        loadError = nil
    }

    private func cleanOptional(_ value: String?) -> String? {
        guard let value else { return nil }
        let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

    nonisolated private static func defaultFileURL() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WhatCable", isDirectory: true)
            .appendingPathComponent("saved-cables.json", isDirectory: false)
    }
}
