import Testing
@testable import WhatCableCore

@Suite("Cable quality assessment")
struct CableQualityAssessmentTests {
    private func trust(
        dataConfirmed: Bool = false,
        powerConfirmed: Bool = false,
        contradiction: Bool = false,
        sessionFailed: Bool = false
    ) -> CableTrust {
        CableTrust(
            flags: [],
            vendorRegistered: true,
            dataConfirmed: dataConfirmed,
            powerConfirmed: powerConfirmed,
            contradiction: contradiction,
            sessionFailed: sessionFailed
        )
    }

    @Test("Confirmed behaviour produces a verified assessment")
    func confirmedBehaviourIsVerified() {
        let assessment = CableQualityAssessment(
            trust: trust(dataConfirmed: true),
            resistanceTier: .good,
            connectionSeverity: nil,
            sessionVerdict: .performing
        )

        #expect(assessment.status == .verified)
        #expect(assessment.verifiedDimensions == [.data])
    }

    @Test("Amber trust remains not fully tested")
    func amberTrustIsNotFullyTested() {
        let assessment = CableQualityAssessment(
            trust: trust(),
            resistanceTier: .good,
            connectionSeverity: nil,
            sessionVerdict: .performing
        )

        #expect(assessment.status == .notFullyTested)
        #expect(assessment.verifiedDimensions.isEmpty)
    }

    @Test("Marginal resistance produces a caution")
    func marginalResistanceIsCaution() {
        let assessment = CableQualityAssessment(
            trust: trust(dataConfirmed: true),
            resistanceTier: .marginal,
            connectionSeverity: nil,
            sessionVerdict: .performing
        )

        #expect(assessment.status == .caution)
    }

    @Test("One stable high-resistance reading remains a caution")
    func oneHighResistanceReadingIsCaution() {
        let assessment = CableQualityAssessment(
            trust: trust(dataConfirmed: true),
            resistanceTier: .high,
            connectionSeverity: nil,
            sessionVerdict: .caution
        )

        #expect(assessment.status == .caution)
    }

    @Test("Conflicting live and e-marker data produces a caution")
    func contradictionIsCaution() {
        let assessment = CableQualityAssessment(
            trust: trust(contradiction: true),
            resistanceTier: .good,
            connectionSeverity: nil,
            sessionVerdict: .performing
        )

        #expect(assessment.status == .caution)
    }

    @Test("A cautionary session outranks verified behaviour")
    func sessionCautionOutranksVerified() {
        let assessment = CableQualityAssessment(
            trust: trust(dataConfirmed: true),
            resistanceTier: .good,
            connectionSeverity: nil,
            sessionVerdict: .caution
        )

        #expect(assessment.status == .caution)
    }

    @Test("A failed session needs attention")
    func failedSessionNeedsAttention() {
        let assessment = CableQualityAssessment(
            trust: trust(dataConfirmed: true),
            resistanceTier: .good,
            connectionSeverity: nil,
            sessionVerdict: .notPerforming
        )

        #expect(assessment.status == .needsAttention)
    }

    @Test("A connection warning needs attention")
    func connectionWarningNeedsAttention() {
        let assessment = CableQualityAssessment(
            trust: trust(dataConfirmed: true),
            resistanceTier: .good,
            connectionSeverity: .warning,
            sessionVerdict: .performing
        )

        #expect(assessment.status == .needsAttention)
    }

    @Test("A populated SOP-double-prime identity wins over an empty SOP-prime identity")
    func preferredCableIdentityUsesPopulatedEndpoint() {
        let emptyNearSide = USBPDSOP(
            id: 1,
            endpoint: .sopPrime,
            parentPortType: 2,
            parentPortNumber: 1,
            vendorID: 0,
            productID: 0,
            bcdDevice: 0,
            vdos: [],
            specRevision: 0
        )
        let populatedFarSide = USBPDSOP(
            id: 2,
            endpoint: .sopDoublePrime,
            parentPortType: 2,
            parentPortNumber: 1,
            vendorID: 0x05AC,
            productID: 0x1234,
            bcdDevice: 0x0100,
            vdos: [0x0000_05AC],
            specRevision: 3
        )

        let selected = USBPDSOP.preferredCableIdentity(
            in: [emptyNearSide, populatedFarSide]
        )

        #expect(selected?.id == populatedFarSide.id)
        #expect(selected?.endpoint == .sopDoublePrime)
        #expect(selected?.vdos == populatedFarSide.vdos)
    }
}
