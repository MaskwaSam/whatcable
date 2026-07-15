import SwiftUI
import WhatCableAppKit
import WhatCableCore

/// Evidence-first cable quality summary. It deliberately avoids a numeric
/// score: capability, identity, and observed behaviour answer different
/// questions and should not be collapsed into false precision.
struct CableQualityCard: View {
    let assessment: CableQualityAssessment
    let trust: CableTrust?
    let identity: USBPDSOP?
    let dataLink: DataLinkDiagnostic?
    let ratedWatts: Int?
    let negotiatedWatts: Int?
    let resistanceEstimate: CableResistanceEstimate?
    let resistanceTier: CableResistanceEstimate.Tier?
    let connectionDiagnostic: ConnectionDiagnostic?
    let sessionVerdict: SessionMonitor.Verdict?
    let cioCapability: CIOCableCapability?

    @State private var isExpanded = false

    private enum Tone {
        case positive, neutral, caution, warning

        var color: Color {
            switch self {
            case .positive: return .green
            case .neutral: return .secondary
            case .caution: return Color(red: 0.85, green: 0.6, blue: 0)
            case .warning: return .orange
            }
        }
    }

    private var role: CalloutRole {
        switch assessment.status {
        case .verified: return .positive
        case .notFullyTested: return .info
        case .caution: return .caution
        case .needsAttention: return .warning
        }
    }

    private var icon: String {
        switch assessment.status {
        case .verified: return "checkmark.shield.fill"
        case .notFullyTested: return "gauge.with.dots.needle.33percent"
        case .caution: return "exclamationmark.circle.fill"
        case .needsAttention: return "exclamationmark.triangle.fill"
        }
    }

    private var title: String {
        switch assessment.status {
        case .verified: return "Performance verified on this connection"
        case .notFullyTested: return "No problem found; not fully tested"
        case .caution: return "Mixed cable-quality evidence"
        case .needsAttention: return "Cable or connection needs attention"
        }
    }

    private var summary: String {
        switch assessment.status {
        case .verified:
            let dimensions = assessment.verifiedDimensions
            if dimensions == [.data, .power] {
                return "The advertised data tier and full power contract were both reached."
            }
            if dimensions.contains(.data) {
                return "The cable reached its advertised data tier. Its full power rating may still be untested."
            }
            return "A contract at the cable's full power rating was negotiated. Its full data tier may still be untested."
        case .notFullyTested:
            return "A limited device or charger cannot prove the cable's maximum. Expand the evidence before judging it."
        case .caution:
            return "One result deserves review, but it is not enough by itself to call the cable bad."
        case .needsAttention:
            return "A concrete fault or electrical result was observed. Reseat the cable, inspect both ports, and compare with a known-good cable."
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(role.accent)
                .scaledFont(.callout)
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: title)
                    .scaledFont(.callout, weight: .bold)
                Text(verbatim: summary)
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                DisclosureGroup(isExpanded: $isExpanded) {
                    VStack(alignment: .leading, spacing: 8) {
                        dataEvidence
                        powerEvidence
                        resistanceEvidence
                        stabilityEvidence
                        identityEvidence
                        constructionEvidence

                        Text(verbatim: "Connection evidence is not lab certification. This Mac cannot measure shielding, bend life, connector plating, sustained payload throughput, or bit-error rate.")
                            .scaledFont(.caption2)
                            .foregroundStyle(.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 6)
                } label: {
                    Text(verbatim: "Quality evidence")
                        .scaledFont(.caption, weight: .semibold)
                }
            }
            Spacer(minLength: 0)
        }
        .calloutChrome(role: role)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var dataEvidence: some View {
        if let dataLink {
            let facts = dataLink.facts
            let confirmed = trust?.confirmedBy.contains(.data) == true
            evidenceRow(
                icon: confirmed ? "checkmark.circle.fill" : "arrow.left.arrow.right.circle",
                tone: confirmed ? .positive : (trust?.contradiction == true ? .caution : .neutral),
                title: confirmed ? "Advertised data tier reached" : "Data-link test",
                detail: dataReceipt(facts)
            )
        } else {
            evidenceRow(
                icon: "minus.circle",
                tone: .neutral,
                title: "Data rating not exercised",
                detail: "No active high-speed link is available to compare with the cable's claim."
            )
        }
    }

    @ViewBuilder
    private var powerEvidence: some View {
        if let ratedWatts, let negotiatedWatts {
            let confirmed = trust?.confirmedBy.contains(.power) == true
            evidenceRow(
                icon: confirmed ? "checkmark.circle.fill" : "bolt.circle",
                tone: confirmed ? .positive : .neutral,
                title: confirmed ? "Full power rating negotiated" : "Power contract below cable rating",
                detail: "Negotiated \(negotiatedWatts) W against a \(ratedWatts) W cable rating. A PD contract is a ceiling, not a sustained-load measurement."
            )
        } else if let ratedWatts {
            evidenceRow(
                icon: "bolt.circle",
                tone: .neutral,
                title: "Power rating not exercised",
                detail: "The e-marker advertises \(ratedWatts) W, but there is no live PD contract to test it."
            )
        }
    }

    @ViewBuilder
    private var resistanceEvidence: some View {
        if let estimate = resistanceEstimate {
            switch estimate.status {
            case .stable:
                let tier = resistanceTier ?? .marginal
                let tone: Tone = tier == .good ? .positive : (tier == .marginal ? .caution : .warning)
                let title = tier == .good
                    ? "Connection-loop resistance is comfortably in budget"
                    : (tier == .marginal
                       ? "Connection-loop resistance is near the limit"
                       : "Connection-loop resistance is over the expected budget")
                evidenceRow(
                    icon: tier == .good ? "checkmark.circle.fill" : "waveform.path.ecg",
                    tone: tone,
                    title: title,
                    detail: String(format: "%.0f mΩ from %d samples (fit %.0f%%). This includes the cable, both plugs, and the ground return.", estimate.milliohms, estimate.sampleCount, estimate.rSquared * 100)
                )
            case .insufficient:
                evidenceRow(
                    icon: "hourglass",
                    tone: .neutral,
                    title: "Collecting resistance samples",
                    detail: "\(estimate.sampleCount) samples collected; leave this window open while one cable is charging. At least 30 varied-load samples are needed."
                )
            case .converging:
                evidenceRow(
                    icon: "hourglass",
                    tone: .neutral,
                    title: "Resistance estimate is converging",
                    detail: "\(estimate.sampleCount) samples collected. This does not affect the verdict until the estimate is stable."
                )
            case .unreliable:
                evidenceRow(
                    icon: "waveform.path.ecg",
                    tone: .neutral,
                    title: "Resistance test needs more load variation",
                    detail: "The current did not vary enough for a trustworthy voltage-drop estimate. No quality conclusion was drawn."
                )
            }
        }
    }

    @ViewBuilder
    private var stabilityEvidence: some View {
        if let connectionDiagnostic {
            evidenceRow(
                icon: connectionDiagnostic.severity == .warning ? "exclamationmark.triangle.fill" : "exclamationmark.circle.fill",
                tone: connectionDiagnostic.severity == .warning ? .warning : .caution,
                title: connectionDiagnostic.summary,
                detail: connectionDiagnostic.detail
            )
        } else if sessionVerdict == .notPerforming {
            evidenceRow(
                icon: "exclamationmark.triangle.fill",
                tone: .warning,
                title: "Repeated or sustained under-performance observed",
                detail: "The link repeatedly fell below a capable path, resistance stayed over budget, or an overcurrent rose during this session. The cable or its connection needs comparison testing."
            )
        } else if sessionVerdict == .caution {
            evidenceRow(
                icon: "exclamationmark.circle.fill",
                tone: .caution,
                title: "Monitoring a possible transient",
                detail: "One below-claim or high-resistance observation was seen. It remains a caution unless it repeats or persists."
            )
        } else if sessionVerdict == nil {
            evidenceRow(
                icon: "hourglass",
                tone: .neutral,
                title: "Waiting for live observations",
                detail: "No connection-quality poll has completed yet, so no stability conclusion has been drawn."
            )
        } else {
            evidenceRow(
                icon: "checkmark.circle.fill",
                tone: .positive,
                title: "No connection faults observed",
                detail: "No repeated drops or overcurrent rise has been recorded since this connection began."
            )
        }
    }

    @ViewBuilder
    private var identityEvidence: some View {
        if let identity, !identity.vdos.isEmpty {
            let warnings = trust?.flags.filter { $0.severity == .warning } ?? []
            evidenceRow(
                icon: warnings.isEmpty ? "checkmark.circle" : "exclamationmark.circle.fill",
                tone: warnings.isEmpty ? .neutral : .caution,
                title: warnings.isEmpty ? "E-marker fields are internally consistent" : "E-marker has unusual fields",
                detail: warnings.isEmpty
                    ? "No reserved or contradictory capability encoding was found."
                    : "\(warnings.count) unusual field\(warnings.count == 1 ? "" : "s") detected; review the cable trust note below."
            )

            if let cert = identity.certStatVDO, cert.isPresent {
                evidenceRow(
                    icon: "number.circle",
                    tone: .neutral,
                    title: "USB-IF identity present",
                    detail: String(format: "The e-marker reports XID 0x%08X. An issued XID helps identify it, but does not by itself prove this retail cable is certified.", cert.xid)
                )
            } else {
                evidenceRow(
                    icon: "number.circle",
                    tone: .neutral,
                    title: "No USB-IF XID reported",
                    detail: "An XID is not always available to macOS, so its absence is identity context—not proof of a quality failure."
                )
            }

            let revision = identity.pdRevisionLabel ?? "PD revision not reported"
            evidenceRow(
                icon: "barcode",
                tone: .neutral,
                title: "Cable identity",
                detail: String(format: "VID 0x%04X, PID 0x%04X, device revision 0x%04X; %@.", identity.vendorID, identity.productID, identity.bcdDevice, revision)
            )
        } else {
            evidenceRow(
                icon: "questionmark.circle",
                tone: .neutral,
                title: "E-marker identity unavailable",
                detail: "The cable may be unmarked, or macOS did not read its identity on this connection. Quality cannot be inferred from that alone."
            )
        }
    }

    @ViewBuilder
    private var constructionEvidence: some View {
        if let identity, let cable = identity.cableVDO {
            evidenceRow(
                icon: "cable.connector",
                tone: .neutral,
                title: "Construction context",
                detail: constructionDescription(cable, identity: identity)
            )
        } else if cioCapability?.asymmetricModeSupported == true {
            evidenceRow(
                icon: "cable.connector",
                tone: .neutral,
                title: "Thunderbolt construction context",
                detail: "The controller reports support for Thunderbolt asymmetric mode."
            )
        }
    }

    private func evidenceRow(icon: String, tone: Tone, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: icon)
                .foregroundStyle(tone.color)
                .frame(width: 14)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: title)
                    .scaledFont(.caption, weight: .semibold)
                Text(verbatim: detail)
                    .scaledFont(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func dataReceipt(_ facts: DataLinkDiagnostic.Facts) -> String {
        var parts = ["active \(speed(facts.activeGbps))"]
        if let claim = facts.cableEmarkerGbps { parts.append("e-marker \(speed(claim))") }
        if let floor = facts.cableControllerGbps { parts.append("controller floor \(speed(floor))") }
        if let host = facts.hostGbps { parts.append("host \(speed(host))") }
        if let device = facts.deviceGbps {
            let name = facts.deviceName.map { "\($0) " } ?? "device "
            parts.append("\(name)\(speed(device))")
        }
        return parts.joined(separator: "; ") + ". A negotiated tier is not a sustained throughput or error-rate test."
    }

    private func speed(_ value: Double) -> String {
        if value < 1 { return "\(Int((value * 1_000).rounded())) Mb/s" }
        if value.rounded() == value { return "\(Int(value)) Gb/s" }
        return String(format: "%.1f Gb/s", value)
    }

    private func latencyDescription(_ cable: PDVDO.CableVDO, identity: USBPDSOP) -> String {
        guard let nanoseconds = cable.latencyNanoseconds else {
            return "latency class not available"
        }
        if identity.activeCableVDO2?.physicalConnection == .optical {
            return "e-marker latency class ~\(nanoseconds) ns (not an exact length)"
        }
        if cable.cableLatencyEncoded == 0b1000 {
            return "e-marker latency class >70 ns (roughly >7 m copper class, not an exact length)"
        }
        return "e-marker latency class ~\(nanoseconds) ns (roughly \(max(1, nanoseconds / 10)) m copper class, not an exact length)"
    }

    private func terminationDescription(_ cable: PDVDO.CableVDO) -> String {
        switch (cable.cableType, cable.cableTerminationEncoded) {
        case (.passive, 0): return "passive termination, no VCONN required"
        case (.passive, 1): return "passive termination, VCONN required"
        case (.active, 2): return "active termination at one end"
        case (.active, 3): return "active termination at both ends"
        default: return "termination encoding \(cable.cableTerminationEncoded) is unusual"
        }
    }

    private func constructionDescription(
        _ cable: PDVDO.CableVDO,
        identity: USBPDSOP
    ) -> String {
        let latency = latencyDescription(cable, identity: identity)
        let termination = terminationDescription(cable)
        let epr = cable.eprCapable ? "EPR advertised" : "SPR only"
        var detail = "\(latency); \(termination); \(epr)."
        if let active = identity.activeCableVDO2 {
            let temperature = active.maxOperatingTempC > 0
                ? ", max operating temperature \(active.maxOperatingTempC)°C"
                : ""
            detail += " Active electronics: \(active.activeElement.label.lowercased()), idle \(active.u3CLdPower.label)\(temperature)."
        }
        if cioCapability?.asymmetricModeSupported == true {
            detail += " Thunderbolt asymmetric mode is supported."
        }
        return detail
    }
}
