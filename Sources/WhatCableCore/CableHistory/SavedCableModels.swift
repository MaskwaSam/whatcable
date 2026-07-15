import Foundation

/// A reusable *product/signature hint* from a populated USB-PD cable e-marker.
///
/// USB-PD does not expose a per-unit cable serial number. Several physical
/// cables can therefore share this exact value. A `SavedCableRecord.id` is the
/// authoritative identity; this signature is used only to suggest candidates.
public struct CableHardwareSignature: Codable, Hashable, Sendable {
    public let vendorID: Int
    public let productID: Int
    public let bcdDevice: Int
    public let rawVDOs: [UInt32]

    public init(vendorID: Int, productID: Int, bcdDevice: Int, rawVDOs: [UInt32]) {
        self.vendorID = vendorID
        self.productID = productID
        self.bcdDevice = bcdDevice
        self.rawVDOs = rawVDOs
    }

    /// Returns nil for a partner endpoint, an unread response, or an unmarked
    /// cable. Port coordinates, registry IDs, endpoint side, and HPM UUID are
    /// deliberately excluded so moving a cable does not change its signature.
    public init?(identity: USBPDSOP?) {
        guard let identity,
              identity.endpoint == .sopPrime || identity.endpoint == .sopDoublePrime,
              // ID Header + Cert Stat + Product + Cable VDO are the minimum
              // useful product-level signature. A shorter/partial read is too
              // collision-prone to suggest a physical saved record.
              identity.vdos.count >= 4 else { return nil }
        self.init(
            vendorID: identity.vendorID,
            productID: identity.productID,
            bcdDevice: identity.bcdDevice,
            rawVDOs: identity.vdos
        )
    }
}

/// One explicit, privacy-safe test snapshot recorded by the user.
///
/// It intentionally stores evidence summaries rather than raw IOKit objects.
/// In particular there are no device serial numbers, registry IDs, HPM UUIDs,
/// raw port properties, or Thunderbolt hardware UIDs.
public struct CableTestSession: Codable, Hashable, Identifiable, Sendable {
    public struct HostContext: Codable, Hashable, Sendable {
        public let model: String
        public let operatingSystem: String
        public let portLabel: String

        public init(model: String, operatingSystem: String, portLabel: String) {
            self.model = model
            self.operatingSystem = operatingSystem
            self.portLabel = portLabel
        }
    }

    public struct DeviceContext: Codable, Hashable, Sendable {
        public let name: String
        public let vendorID: Int?
        public let productID: Int?

        public init(name: String, vendorID: Int? = nil, productID: Int? = nil) {
            self.name = name
            self.vendorID = vendorID
            self.productID = productID
        }
    }

    public struct ChargerContext: Codable, Hashable, Sendable {
        public let name: String
        /// The source/charger's advertised ceiling, not measured delivery.
        public let advertisedWatts: Int?

        public init(name: String, advertisedWatts: Int? = nil) {
            self.name = name
            self.advertisedWatts = advertisedWatts
        }
    }

    public struct DataEvidence: Codable, Hashable, Sendable {
        public enum Outcome: String, Codable, Hashable, Sendable {
            /// The link reached the cable's own claim.
            case deliveredClaim
            /// Repeated/sustained evidence that a capable path stayed below it.
            case belowClaim
            case hostLimited
            case deviceLimited
            case securityBlocked
            case signalContradiction
            case inconclusive
        }

        public let outcome: Outcome
        public let hostGbps: Double?
        public let cableAdvertisedGbps: Double?
        /// A demonstrated floor from a live controller/link, never a cap.
        public let cableConfirmedGbps: Double?
        public let deviceGbps: Double?
        /// Negotiated signalling rate, not sustained payload throughput.
        public let activeGbps: Double?
        public let summary: String

        public init(
            outcome: Outcome,
            hostGbps: Double? = nil,
            cableAdvertisedGbps: Double? = nil,
            cableConfirmedGbps: Double? = nil,
            deviceGbps: Double? = nil,
            activeGbps: Double? = nil,
            summary: String
        ) {
            self.outcome = outcome
            self.hostGbps = hostGbps
            self.cableAdvertisedGbps = cableAdvertisedGbps
            self.cableConfirmedGbps = cableConfirmedGbps
            self.deviceGbps = deviceGbps
            self.activeGbps = activeGbps
            self.summary = summary
        }
    }

    public struct PowerEvidence: Codable, Hashable, Sendable {
        public enum Outcome: String, Codable, Hashable, Sendable {
            case deliveredRating
            /// An honest lower cable rating was the capability ceiling; this is
            /// not by itself a quality fault.
            case cableRatingLimit
            case hostLimited
            case chargerLimited
            case standby
            case inconclusive
        }

        public let outcome: Outcome
        public let cableRatedWatts: Int?
        public let chargerAdvertisedWatts: Int?
        /// The winning PD contract's ceiling, not sustained power delivery.
        public let negotiatedCeilingWatts: Int?
        public let summary: String

        public init(
            outcome: Outcome,
            cableRatedWatts: Int? = nil,
            chargerAdvertisedWatts: Int? = nil,
            negotiatedCeilingWatts: Int? = nil,
            summary: String
        ) {
            self.outcome = outcome
            self.cableRatedWatts = cableRatedWatts
            self.chargerAdvertisedWatts = chargerAdvertisedWatts
            self.negotiatedCeilingWatts = negotiatedCeilingWatts
            self.summary = summary
        }
    }

    public struct ResistanceEvidence: Codable, Hashable, Sendable {
        public enum Tier: String, Codable, Hashable, Sendable {
            case good
            case marginal
            case high
        }

        /// Stable VBUS + ground connection-loop resistance. This includes both
        /// plugs and contacts; it is not a cable-body-only measurement.
        public let milliohms: Double
        public let sampleCount: Int
        public let rSquared: Double
        public let tier: Tier

        public init(milliohms: Double, sampleCount: Int, rSquared: Double, tier: Tier) {
            self.milliohms = milliohms
            self.sampleCount = sampleCount
            self.rSquared = rSquared
            self.tier = tier
        }
    }

    public struct StabilityEvidence: Codable, Hashable, Sendable {
        public enum Verdict: String, Codable, Hashable, Sendable {
            /// The snapshot was taken before the first live observation.
            case notObserved
            case performing
            case caution
            case notPerforming
        }

        public let verdict: Verdict
        public let observationCount: Int
        public let repeatedDropCount: Int
        public let overcurrentEventCount: Int

        public init(
            verdict: Verdict,
            observationCount: Int,
            repeatedDropCount: Int = 0,
            overcurrentEventCount: Int = 0
        ) {
            self.verdict = verdict
            self.observationCount = observationCount
            self.repeatedDropCount = repeatedDropCount
            self.overcurrentEventCount = overcurrentEventCount
        }
    }

    public struct DisplayEvidence: Codable, Hashable, Sendable {
        public let summary: String

        public init(summary: String) {
            self.summary = summary
        }
    }

    public enum QualityOutcome: String, Codable, Hashable, Sendable {
        case verified
        case notFullyTested
        case caution
        case needsAttention
    }

    public let id: UUID
    public let recordedAt: Date
    public var setupName: String
    public var setupNote: String?
    public let host: HostContext
    public let device: DeviceContext?
    public let charger: ChargerContext?
    public let data: DataEvidence?
    public let power: PowerEvidence?
    public let resistance: ResistanceEvidence?
    public let stability: StabilityEvidence
    public let quality: QualityOutcome
    public let displays: [DisplayEvidence]

    public init(
        id: UUID = UUID(),
        recordedAt: Date = Date(),
        setupName: String,
        setupNote: String? = nil,
        host: HostContext,
        device: DeviceContext? = nil,
        charger: ChargerContext? = nil,
        data: DataEvidence? = nil,
        power: PowerEvidence? = nil,
        resistance: ResistanceEvidence? = nil,
        stability: StabilityEvidence,
        quality: QualityOutcome,
        displays: [DisplayEvidence] = []
    ) {
        self.id = id
        self.recordedAt = recordedAt
        self.setupName = setupName
        self.setupNote = setupNote
        self.host = host
        self.device = device
        self.charger = charger
        self.data = data
        self.power = power
        self.resistance = resistance
        self.stability = stability
        self.quality = quality
        self.displays = displays
    }

    /// Stable comparison bucket. A user-supplied setup name wins; the fallback
    /// combines only human-readable context and never private hardware IDs.
    public var setupKey: String {
        let named = Self.normalized(setupName)
        if !named.isEmpty { return named }
        return [host.model, host.portLabel, device?.name, charger?.name]
            .compactMap { $0 }
            .map(Self.normalized)
            .joined(separator: "|")
    }

    public var hasConcreteCableOrConnectionProblem: Bool {
        data?.outcome == .belowClaim
            || resistance?.tier == .high
            || stability.verdict == .notPerforming
            || stability.repeatedDropCount >= ConnectionDiagnostic.dropThreshold
            || stability.overcurrentEventCount > 0
    }

    public var hasVerifiedEvidence: Bool {
        quality == .verified
            || data?.outcome == .deliveredClaim
            || power?.outcome == .deliveredRating
    }

    public var hasCautionEvidence: Bool {
        quality == .caution || resistance?.tier == .marginal || stability.verdict == .caution
    }

    private static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(
                options: [.caseInsensitive, .diacriticInsensitive],
                locale: Locale(identifier: "en_US_POSIX")
            )
    }
}

/// One physical cable as named by the user. Its UUID and printed `shortCode`
/// distinguish physical copies; e-marker signatures are hints only.
public struct SavedCableRecord: Codable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public let shortCode: String
    public var name: String
    public var note: String?
    public var knownSignatures: [CableHardwareSignature]
    public let createdAt: Date
    public var updatedAt: Date
    public var sessions: [CableTestSession]

    public init(
        id: UUID = UUID(),
        shortCode: String? = nil,
        name: String,
        note: String? = nil,
        knownSignatures: [CableHardwareSignature] = [],
        createdAt: Date = Date(),
        updatedAt: Date? = nil,
        sessions: [CableTestSession] = []
    ) {
        self.id = id
        self.shortCode = shortCode ?? Self.makeShortCode(for: id)
        self.name = name
        self.note = note
        self.knownSignatures = Array(Set(knownSignatures)).sorted {
            if $0.vendorID != $1.vendorID { return $0.vendorID < $1.vendorID }
            if $0.productID != $1.productID { return $0.productID < $1.productID }
            if $0.bcdDevice != $1.bcdDevice { return $0.bcdDevice < $1.bcdDevice }
            return $0.rawVDOs.lexicographicallyPrecedes($1.rawVDOs)
        }
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.sessions = sessions
    }

    public mutating func append(_ session: CableTestSession, signature: CableHardwareSignature?) {
        sessions.append(session)
        if let signature, !knownSignatures.contains(signature) {
            knownSignatures.append(signature)
        }
        updatedAt = max(updatedAt, session.recordedAt)
    }

    public static func makeShortCode(for id: UUID) -> String {
        let compact = id.uuidString.replacingOccurrences(of: "-", with: "")
        return "C-\(compact.prefix(4).uppercased())"
    }
}

public struct SavedCableLibrary: Codable, Hashable, Sendable {
    public static let supportedSchemaVersion = 1

    public var schemaVersion: Int
    /// Optimistic-concurrency token. A store rotates this after every complete
    /// write so a second app instance cannot silently replace newer history.
    public var revision: UUID
    public var cables: [SavedCableRecord]

    public init(
        schemaVersion: Int = Self.supportedSchemaVersion,
        revision: UUID = UUID(),
        cables: [SavedCableRecord] = []
    ) {
        self.schemaVersion = schemaVersion
        self.revision = revision
        self.cables = cables
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case revision
        case cables
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        // Early development builds wrote schema 1 without the concurrency
        // token. A deterministic zero token lets that file migrate on the next
        // successful write without making two loads disagree spuriously.
        revision = try container.decodeIfPresent(UUID.self, forKey: .revision)
            ?? UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
        cables = try container.decodeIfPresent([SavedCableRecord].self, forKey: .cables) ?? []
    }

    public func matches(for signature: CableHardwareSignature?) -> CableMatchResult {
        guard let signature else { return .unavailable }
        let ids = cables.filter { $0.knownSignatures.contains(signature) }.map(\.id)
        switch ids.count {
        case 0: return .none
        case 1: return .likely(ids[0])
        default: return .ambiguous(ids)
        }
    }
}

/// A matching suggestion, never an assertion of physical identity.
public enum CableMatchResult: Equatable, Sendable {
    /// No populated e-marker signature exists; manual selection is required.
    case unavailable
    case none
    /// One record shares the signature. The user still confirms it.
    case likely(UUID)
    /// Several physical records share the signature; no automatic choice.
    case ambiguous([UUID])
}
