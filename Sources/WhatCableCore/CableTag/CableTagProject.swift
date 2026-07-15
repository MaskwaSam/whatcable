import Foundation

/// The speed printed on a physical cable tag and the evidence behind it.
///
/// A cable's e-marker is a claimed maximum. A negotiated link only proves that
/// the cable carried at least that speed, so those two cases intentionally use
/// different wording. When the observed speed exceeds the e-marker claim, the
/// observation wins: the cable has demonstrably carried more than it claimed.
public struct CableTagSpeed: Codable, Equatable, Hashable, Sendable {
    public enum Evidence: String, Codable, Equatable, Hashable, Sendable {
        case advertisedMaximum = "advertised_maximum"
        case testedMinimum = "tested_minimum"
    }

    /// Speed stored as an integer to keep generated JSON stable and exact.
    public let megabitsPerSecond: Int
    public let evidence: Evidence

    public init?(advertisedGbps: Double?, confirmedGbps: Double?) {
        let advertised = Self.validMegabits(fromGbps: advertisedGbps)
        let confirmed = Self.validMegabits(fromGbps: confirmedGbps)

        switch (advertised, confirmed) {
        case let (claim?, observed?) where claim >= observed:
            self.megabitsPerSecond = claim
            self.evidence = .advertisedMaximum
        case let (_, observed?):
            self.megabitsPerSecond = observed
            self.evidence = .testedMinimum
        case let (claim?, nil):
            self.megabitsPerSecond = claim
            self.evidence = .advertisedMaximum
        case (nil, nil):
            return nil
        }
    }

    /// Compact, ASCII-only text for robust font outlines in headless FreeCAD.
    /// A trailing plus means the cable was observed at *at least* this speed.
    public var plateLabel: String {
        let base: String
        if megabitsPerSecond < 1_000 {
            base = "\(megabitsPerSecond) Mb/s"
        } else if megabitsPerSecond.isMultiple(of: 1_000) {
            base = "\(megabitsPerSecond / 1_000) Gb/s"
        } else {
            base = String(format: "%.1f Gb/s", Double(megabitsPerSecond) / 1_000)
        }
        return evidence == .testedMinimum ? base + "+" : base
    }

    public var badge: String {
        if megabitsPerSecond < 1_000 {
            return "\(megabitsPerSecond)M"
        }
        if megabitsPerSecond.isMultiple(of: 1_000) {
            return "\(megabitsPerSecond / 1_000)G"
        }
        return String(format: "%.1fG", Double(megabitsPerSecond) / 1_000)
    }

    public var evidenceDescription: String {
        switch evidence {
        case .advertisedMaximum:
            return "The cable's e-marker advertises this maximum speed."
        case .testedMinimum:
            return "The cable carried at least this speed in the current connection; + means it may support more."
        }
    }

    private static func validMegabits(fromGbps value: Double?) -> Int? {
        guard let value, value.isFinite, value > 0 else { return nil }
        return Int((value * 1_000).rounded())
    }
}

/// Human-editable inputs consumed by the bundled FreeCAD generator.
public struct CableTagParameters: Codable, Equatable, Sendable {
    public static let schemaVersion = 1

    public var schema: Int = Self.schemaVersion
    public var label: String
    public var speedMbps: Int
    public var evidence: CableTagSpeed.Evidence
    public var lengthMM: Double
    public var widthMM: Double
    public var thicknessMM: Double
    public var holeDiameterMM: Double
    public var textHeightMM: Double
    public var embossDepthMM: Double

    public init(
        speed: CableTagSpeed,
        label: String? = nil,
        lengthMM: Double = 56,
        widthMM: Double = 18,
        thicknessMM: Double = 2.4,
        holeDiameterMM: Double = 4.5,
        textHeightMM: Double = 5.5,
        embossDepthMM: Double = 0.6
    ) {
        self.label = label ?? speed.plateLabel
        self.speedMbps = speed.megabitsPerSecond
        self.evidence = speed.evidence
        self.lengthMM = lengthMM
        self.widthMM = widthMM
        self.thicknessMM = thicknessMM
        self.holeDiameterMM = holeDiameterMM
        self.textHeightMM = textHeightMM
        self.embossDepthMM = embossDepthMM
    }

    public enum ValidationError: LocalizedError, Equatable {
        case emptyLabel
        case labelTooLong
        case invalidLength
        case invalidWidth
        case invalidThickness
        case invalidHole
        case invalidTextHeight
        case invalidEmbossDepth

        public var errorDescription: String? {
            switch self {
            case .emptyLabel: return "Enter text for the tag."
            case .labelTooLong: return "Keep the tag text to 24 characters or fewer."
            case .invalidLength: return "Length must be 40-120 mm and leave room beside the string hole."
            case .invalidWidth: return "Width must be 14-40 mm."
            case .invalidThickness: return "Thickness must be 1.5-8 mm."
            case .invalidHole: return "The string hole must be 2-12 mm and leave at least 2 mm of material around it."
            case .invalidTextHeight: return "Text height must be 3 mm or larger and fit inside the plate."
            case .invalidEmbossDepth: return "Raised text must be 0.2-2 mm high."
            }
        }
    }

    public func validate() throws {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ValidationError.emptyLabel }
        guard trimmed.count <= 24 else { throw ValidationError.labelTooLong }
        guard (14...40).contains(widthMM) else { throw ValidationError.invalidWidth }
        guard (40...120).contains(lengthMM), lengthMM >= widthMM + 22 else {
            throw ValidationError.invalidLength
        }
        guard (1.5...8).contains(thicknessMM) else { throw ValidationError.invalidThickness }
        guard (2...12).contains(holeDiameterMM), holeDiameterMM <= widthMM - 4 else {
            throw ValidationError.invalidHole
        }
        guard textHeightMM >= 3, textHeightMM <= widthMM - 5 else {
            throw ValidationError.invalidTextHeight
        }
        guard (0.2...2).contains(embossDepthMM) else {
            throw ValidationError.invalidEmbossDepth
        }
    }

    public var suggestedDirectoryName: String {
        let suffix = evidence == .advertisedMaximum ? "Rated" : "Tested"
        return "Cable-\(speedBadge)-\(suffix)-Tag"
    }

    public var outputStem: String {
        suggestedDirectoryName.replacingOccurrences(of: "-Tag", with: "")
    }

    private var speedBadge: String {
        if speedMbps < 1_000 { return "\(speedMbps)M" }
        if speedMbps.isMultiple(of: 1_000) { return "\(speedMbps / 1_000)G" }
        return String(format: "%.1fG", Double(speedMbps) / 1_000)
    }

    enum CodingKeys: String, CodingKey {
        case schema
        case label
        case speedMbps = "speed_mbps"
        case evidence
        case lengthMM = "length_mm"
        case widthMM = "width_mm"
        case thicknessMM = "thickness_mm"
        case holeDiameterMM = "hole_diameter_mm"
        case textHeightMM = "text_height_mm"
        case embossDepthMM = "emboss_depth_mm"
    }
}

/// Writes the reproducible portion of a cable-tag job. FreeCAD itself is an
/// optional external tool; the app may run `generate_tag.py` after this folder
/// has been staged, or the user can run it later without any paid service.
public enum CableTagProjectWriter {
    public static let generatorFilename = "generate_tag.py"
    public static let parametersFilename = "parameters.json"
    public static let instructionsFilename = "README.txt"

    public static func write(parameters: CableTagParameters, to directory: URL) throws {
        try parameters.validate()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(parameters)
        try data.write(to: directory.appendingPathComponent(parametersFilename), options: .atomic)

        let script = try generatorSource()
        try Data(script.utf8).write(
            to: directory.appendingPathComponent(generatorFilename),
            options: .atomic
        )

        try Data(instructions(for: parameters).utf8).write(
            to: directory.appendingPathComponent(instructionsFilename),
            options: .atomic
        )
    }

    public static func generatorSource() throws -> String {
        // SwiftPM may flatten `.process` resources into the bundle root. Keep
        // the subdirectory lookup for other build systems, then use the root.
        guard let url = Bundle.module.url(
            forResource: "generate_tag",
            withExtension: "py",
            subdirectory: "cable-tag"
        ) ?? Bundle.module.url(
            forResource: "generate_tag",
            withExtension: "py"
        ) else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    public static func instructions(for parameters: CableTagParameters) -> String {
        """
        CABLE SPEED TAG - LOCAL FREECAD PROJECT

        Label: \(parameters.label)
        Evidence: \(parameters.evidence.rawValue)

        This folder is completely local. It uses no account, subscription,
        cloud API, or paid service.

        The app can run generate_tag.py automatically when FreeCAD 1.1 or newer
        is installed. To run it yourself on macOS:

          /Applications/FreeCAD.app/Contents/Resources/bin/freecadcmd generate_tag.py

        Generated files:
          \(parameters.outputStem).FCStd  editable FreeCAD document
          \(parameters.outputStem).step   portable solid model
          \(parameters.outputStem).stl    print-ready mesh
          result.json                     validation and version details

        Edit parameters.json and run the command again to change the dimensions
        or label. The plate uses millimetres, raised text, and one through-hole
        for a string or small cable tie.

        Speed wording:
          advertised_maximum = the cable e-marker's claimed maximum
          tested_minimum      = observed on this connection; a + means at least
        """
    }
}
