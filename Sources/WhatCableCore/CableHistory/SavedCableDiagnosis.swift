import Foundation

/// Conservative comparison of explicit tests across distinct setup names.
public struct SavedCableDiagnosis: Equatable, Sendable {
    public enum Verdict: String, Codable, Equatable, Sendable {
        case needsMoreEvidence
        /// A concrete fault was observed, but only one setup implicates the
        /// cable/connection so causality is not yet established.
        case problemNeedsConfirmation
        case performingAcrossSetups
        case likelyCableOrConnection
        case setupSpecific
        case mixedEvidence
    }

    public let verdict: Verdict
    public let testCount: Int
    public let setupCount: Int
    public let problemSetupCount: Int
    public let verifiedSetupCount: Int
    public let cautionSetupCount: Int

    public init(sessions: [CableTestSession]) {
        enum SetupState { case neutral, verified, caution, problem }
        let grouped = Dictionary(grouping: sessions, by: \.setupKey)
        let states = grouped.values.map { tests -> SetupState in
            let ordered = tests.sorted { $0.recordedAt < $1.recordedAt }
            guard let latest = ordered.last else { return .neutral }
            if latest.hasConcreteCableOrConnectionProblem { return .problem }
            // A successful retest changes the current setup verdict, but an old
            // concrete fault remains visible as mixed/intermittent evidence.
            if ordered.dropLast().contains(where: \.hasConcreteCableOrConnectionProblem) {
                return .caution
            }
            if latest.hasVerifiedEvidence { return .verified }
            if latest.hasCautionEvidence { return .caution }
            return .neutral
        }
        let problems = states.filter { if case .problem = $0 { true } else { false } }.count
        let verified = states.filter { if case .verified = $0 { true } else { false } }.count
        let cautions = states.filter { if case .caution = $0 { true } else { false } }.count

        self.testCount = sessions.count
        self.setupCount = grouped.count
        self.problemSetupCount = problems
        self.verifiedSetupCount = verified
        self.cautionSetupCount = cautions

        if problems >= 2 {
            verdict = .likelyCableOrConnection
        } else if problems == 1, verified >= 1 {
            verdict = .setupSpecific
        } else if problems == 1 {
            verdict = .problemNeedsConfirmation
        } else if verified >= 2 {
            verdict = .performingAcrossSetups
        } else if cautions >= 2 || (cautions >= 1 && verified >= 1) {
            verdict = .mixedEvidence
        } else {
            verdict = .needsMoreEvidence
        }
    }
}
