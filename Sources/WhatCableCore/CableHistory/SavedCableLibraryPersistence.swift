import Foundation

public enum SavedCableLibraryPersistenceError: LocalizedError, Equatable {
    case unsupportedSchema(found: Int, supported: Int)

    public var errorDescription: String? {
        switch self {
        case .unsupportedSchema(let found, let supported):
            return "This saved-cable library uses schema version \(found), but this app reads version \(supported). The existing file has been left unchanged."
        }
    }
}

/// Versioned, atomic JSON storage. The URL is injected so tests never touch a
/// user's Application Support folder.
public struct SavedCableLibraryPersistence: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func load() throws -> SavedCableLibrary {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return SavedCableLibrary()
        }
        let data = try Data(contentsOf: fileURL)
        let header = try JSONDecoder.whatCable.decode(SchemaHeader.self, from: data)
        guard header.schemaVersion == SavedCableLibrary.supportedSchemaVersion else {
            throw SavedCableLibraryPersistenceError.unsupportedSchema(
                found: header.schemaVersion,
                supported: SavedCableLibrary.supportedSchemaVersion
            )
        }
        return try JSONDecoder.whatCable.decode(SavedCableLibrary.self, from: data)
    }

    public func save(_ library: SavedCableLibrary) throws {
        guard library.schemaVersion == SavedCableLibrary.supportedSchemaVersion else {
            throw SavedCableLibraryPersistenceError.unsupportedSchema(
                found: library.schemaVersion,
                supported: SavedCableLibrary.supportedSchemaVersion
            )
        }
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder.whatCable.encode(library)
        try data.write(to: fileURL, options: .atomic)
    }

    private struct SchemaHeader: Decodable {
        let schemaVersion: Int
    }
}

private extension JSONEncoder {
    static var whatCable: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }
}

private extension JSONDecoder {
    static var whatCable: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }
}
