import Foundation

/// A conservative, evidence-based quality headline for one live connection.
///
/// Capability and quality are intentionally separate: a 10 Gb/s cable can be
/// excellent when it reliably delivers 10 Gb/s, while an 80 Gb/s cable is not
/// "better" until its own claims have actually been exercised. The assessment
/// therefore has no opaque score and never uses vendor registration, XID
/// presence, or tidy e-marker fields as proof of performance.
public struct CableQualityAssessment: Equatable, Sendable {
    public enum Status: String, Equatable, Sendable {
        /// At least one advertised capability was reached on this connection.
        case verified
        /// No concrete fault is present, but the cable's claims were not fully exercised.
        case notFullyTested
        /// Mixed evidence worth reviewing, without enough proof to call a failure.
        case caution
        /// A concrete connection fault or corroborated non-delivery was observed.
        case needsAttention
    }

    public let status: Status
    public let verifiedDimensions: Set<CableTrust.Dimension>

    public init(
        trust: CableTrust?,
        resistanceTier: CableResistanceEstimate.Tier?,
        connectionSeverity: ConnectionDiagnostic.Severity?,
        sessionVerdict: SessionMonitor.Verdict? = nil
    ) {
        self.verifiedDimensions = trust?.confirmedBy ?? []

        if trust?.tier == .red
            || sessionVerdict == .notPerforming
            || connectionSeverity == .warning {
            self.status = .needsAttention
        } else if resistanceTier == .high
                    || resistanceTier == .marginal
                    || sessionVerdict == .caution
                    || connectionSeverity == .caution
                    || trust?.contradiction == true {
            self.status = .caution
        } else if trust?.tier == .green {
            self.status = .verified
        } else {
            self.status = .notFullyTested
        }
    }
}
