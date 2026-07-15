import Foundation
import Testing
@testable import WhatCableCore

@Suite("Cable history")
struct CableHistoryTests {
    @Test("Cable signature ignores runtime, port, and cable endpoint details")
    func signatureIsStableAcrossConnectionsAndCableEndpoints() throws {
        let vdos: [UInt32] = [0x1800_05AC, 0x0000_1234, 0x0001_0002, 0x0000_2043]
        let nearSide = USBPDSOP(
            id: 101,
            endpoint: .sopPrime,
            parentPortType: 2,
            parentPortNumber: 1,
            vendorID: 0x05AC,
            productID: 0x1234,
            bcdDevice: 0x0102,
            vdos: vdos,
            specRevision: 2,
            hpmControllerUUID: "11111111-2222-3333-4444-555555555555"
        )
        let farSideAfterReconnect = USBPDSOP(
            id: 9_999_999,
            endpoint: .sopDoublePrime,
            parentPortType: 8,
            parentPortNumber: 4,
            vendorID: 0x05AC,
            productID: 0x1234,
            bcdDevice: 0x0102,
            vdos: vdos,
            specRevision: 3,
            hpmControllerUUID: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"
        )

        let nearSignature = try #require(CableHardwareSignature(identity: nearSide))
        let farSignature = try #require(CableHardwareSignature(identity: farSideAfterReconnect))

        #expect(nearSignature == farSignature)
        #expect(nearSignature.vendorID == 0x05AC)
        #expect(nearSignature.productID == 0x1234)
        #expect(nearSignature.bcdDevice == 0x0102)
        #expect(nearSignature.rawVDOs == vdos)
    }

    @Test("Unread and partner identities do not produce cable signatures")
    func unreadAndPartnerIdentitiesHaveNoSignature() {
        let unreadCable = makeIdentity(endpoint: .sopPrime, vdos: [])
        let partialCable = makeIdentity(endpoint: .sopPrime, vdos: [0x1800_05AC])
        let partner = makeIdentity(endpoint: .sop, vdos: [0x1800_05AC])

        #expect(CableHardwareSignature(identity: unreadCable) == nil)
        #expect(CableHardwareSignature(identity: partialCable) == nil)
        #expect(CableHardwareSignature(identity: partner) == nil)
    }

    @Test("Unmarked cable matching is unavailable")
    func unmarkedCableMatchingIsUnavailable() {
        let noIdentity: USBPDSOP? = nil
        let signature = CableHardwareSignature(identity: noIdentity)
        let library = SavedCableLibrary(cables: [makeRecord(name: "Known cable")])

        #expect(signature == nil)
        #expect(library.matches(for: signature) == .unavailable)
    }

    @Test("A shared hardware signature is an ambiguous hint, not an identity")
    func duplicateHardwareSignatureIsAmbiguous() throws {
        let signature = try #require(CableHardwareSignature(identity: makeIdentity()))
        let first = makeRecord(
            id: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!,
            shortCode: "C-ONE1",
            name: "Desk cable",
            signatures: [signature]
        )
        let second = makeRecord(
            id: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
            shortCode: "C-TWO2",
            name: "Travel cable",
            signatures: [signature]
        )
        let library = SavedCableLibrary(cables: [first, second])

        #expect(first.id != second.id)
        #expect(first.knownSignatures == second.knownSignatures)
        #expect(library.matches(for: signature) == .ambiguous([first.id, second.id]))
    }

    @Test("Saved cable library round-trips through Codable and persistence")
    func codableAndPersistenceRoundTrip() throws {
        let library = try makePopulatedLibrary()

        let encoded = try JSONEncoder().encode(library)
        let decoded = try JSONDecoder().decode(SavedCableLibrary.self, from: encoded)
        #expect(decoded == library)

        let directory = temporaryDirectory(named: #function)
        defer { try? FileManager.default.removeItem(at: directory) }
        let persistence = SavedCableLibraryPersistence(
            fileURL: directory.appendingPathComponent("saved-cables.json")
        )

        try persistence.save(library)
        #expect(try persistence.load() == library)
    }

    @Test("A newer on-disk schema is rejected without changing its bytes")
    func newerOnDiskSchemaIsRejectedWithoutOverwrite() throws {
        let directory = temporaryDirectory(named: #function)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("saved-cables.json")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let newerVersion = SavedCableLibrary.supportedSchemaVersion + 1
        let newerJSON = Data("""
        {
          "schemaVersion": \(newerVersion),
          "cables": [],
          "futureField": "must survive a failed load"
        }
        """.utf8)
        try newerJSON.write(to: fileURL)
        let persistence = SavedCableLibraryPersistence(fileURL: fileURL)

        #expect(
            throws: SavedCableLibraryPersistenceError.unsupportedSchema(
                found: newerVersion,
                supported: SavedCableLibrary.supportedSchemaVersion
            )
        ) {
            _ = try persistence.load()
        }
        #expect(try Data(contentsOf: fileURL) == newerJSON)
    }

    @Test("Saving an unsupported schema cannot overwrite an existing library")
    func unsupportedSavePreservesExistingLibrary() throws {
        let directory = temporaryDirectory(named: #function)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("saved-cables.json")
        let persistence = SavedCableLibraryPersistence(fileURL: fileURL)
        let original = try makePopulatedLibrary()
        try persistence.save(original)
        let bytesBeforeRejectedSave = try Data(contentsOf: fileURL)
        let newerVersion = SavedCableLibrary.supportedSchemaVersion + 1

        #expect(
            throws: SavedCableLibraryPersistenceError.unsupportedSchema(
                found: newerVersion,
                supported: SavedCableLibrary.supportedSchemaVersion
            )
        ) {
            try persistence.save(SavedCableLibrary(schemaVersion: newerVersion))
        }

        #expect(try Data(contentsOf: fileURL) == bytesBeforeRejectedSave)
        #expect(try persistence.load() == original)
    }

    @Test("Concrete problems in two setups point to the cable or connection")
    func concreteProblemsAcrossSetups() {
        let slowLink = makeSession(setup: "Desk dock", dataOutcome: .belowClaim)
        let highResistance = makeSession(setup: "Lab charger", resistanceTier: .high)
        let diagnosis = SavedCableDiagnosis(sessions: [slowLink, highResistance])

        #expect(slowLink.hasConcreteCableOrConnectionProblem)
        #expect(highResistance.hasConcreteCableOrConnectionProblem)
        #expect(diagnosis.verdict == .likelyCableOrConnection)
        #expect(diagnosis.setupCount == 2)
        #expect(diagnosis.problemSetupCount == 2)
    }

    @Test("A problem in one setup and success in another is setup-specific")
    func oneProblemAndOneSuccessIsSetupSpecific() {
        let problem = makeSession(setup: "Desk dock", dataOutcome: .belowClaim)
        let success = makeSession(
            setup: "Direct to Mac",
            dataOutcome: .deliveredClaim,
            quality: .verified
        )
        let diagnosis = SavedCableDiagnosis(sessions: [problem, success])

        #expect(diagnosis.verdict == .setupSpecific)
        #expect(diagnosis.problemSetupCount == 1)
        #expect(diagnosis.verifiedSetupCount == 1)
    }

    @Test("One concrete problem stays visibly cautionary while awaiting comparison")
    func oneProblemNeedsConfirmation() {
        let problem = makeSession(setup: "Only setup", resistanceTier: .high)
        let diagnosis = SavedCableDiagnosis(sessions: [problem])

        #expect(diagnosis.verdict == .problemNeedsConfirmation)
        #expect(diagnosis.problemSetupCount == 1)
        #expect(diagnosis.setupCount == 1)
    }

    @Test("Successful retests do not leave old failures as current cross-setup faults")
    func successfulRetestsTemperOldFailures() {
        let oldA = makeSession(setup: "Setup A", recordedAt: 100, dataOutcome: .belowClaim)
        let newA = makeSession(setup: "Setup A", recordedAt: 200, dataOutcome: .deliveredClaim, quality: .verified)
        let oldB = makeSession(setup: "Setup B", recordedAt: 100, resistanceTier: .high)
        let newB = makeSession(setup: "Setup B", recordedAt: 200, dataOutcome: .deliveredClaim, quality: .verified)
        let diagnosis = SavedCableDiagnosis(sessions: [oldA, newA, oldB, newB])

        #expect(diagnosis.verdict == .mixedEvidence)
        #expect(diagnosis.problemSetupCount == 0)
        #expect(diagnosis.cautionSetupCount == 2)
    }

    @Test("Verified results in two setups mean performing across setups")
    func verifiedAcrossSetupsIsPerforming() {
        let first = makeSession(
            setup: "Desk dock",
            dataOutcome: .deliveredClaim,
            quality: .verified
        )
        let second = makeSession(
            setup: "Direct to Mac",
            powerOutcome: .deliveredRating,
            quality: .verified
        )
        let diagnosis = SavedCableDiagnosis(sessions: [first, second])

        #expect(diagnosis.verdict == .performingAcrossSetups)
        #expect(diagnosis.problemSetupCount == 0)
        #expect(diagnosis.verifiedSetupCount == 2)
    }

    @Test("Host and device limits remain neutral and do not blame the cable")
    func hostAndDeviceLimitsAreNeutral() {
        let hostLimited = makeSession(
            setup: "Older host",
            dataOutcome: .hostLimited,
            powerOutcome: .hostLimited
        )
        let deviceLimited = makeSession(setup: "USB 2 accessory", dataOutcome: .deviceLimited)
        let diagnosis = SavedCableDiagnosis(sessions: [hostLimited, deviceLimited])

        #expect(!hostLimited.hasConcreteCableOrConnectionProblem)
        #expect(!deviceLimited.hasConcreteCableOrConnectionProblem)
        #expect(diagnosis.verdict == .needsMoreEvidence)
        #expect(diagnosis.problemSetupCount == 0)
        #expect(diagnosis.verifiedSetupCount == 0)
    }

    @Test("A snapshot before the first live poll remains neutral")
    func zeroObservationsAreNotPerformingEvidence() throws {
        let session = CableTestSession(
            setupName: "Just connected",
            host: .init(model: "Mac test host", operatingSystem: "macOS test", portLabel: "Left port"),
            stability: .init(verdict: .notObserved, observationCount: 0),
            quality: .notFullyTested
        )

        #expect(session.stability.verdict == .notObserved)
        #expect(!session.hasConcreteCableOrConnectionProblem)
        #expect(!session.hasVerifiedEvidence)
        #expect(!session.hasCautionEvidence)
        #expect(SavedCableDiagnosis(sessions: [session]).verdict == .needsMoreEvidence)

        let encoded = try JSONEncoder().encode(session)
        let decoded = try JSONDecoder().decode(CableTestSession.self, from: encoded)
        #expect(decoded.stability.verdict == .notObserved)
        #expect(decoded.stability.observationCount == 0)
    }

    @Test("Encoded history excludes runtime and private port identifiers")
    func encodedJSONExcludesPrivateIdentifiers() throws {
        let runtimeRegistryID: UInt64 = 18_446_744_073_709_551_557
        let privateHPMUUID = "DEADC0DE-DEAD-C0DE-DEAD-C0DEDEADC0DE"
        let privatePortKey = "931/947"
        let identity = makeIdentity(
            id: runtimeRegistryID,
            parentPortType: 931,
            parentPortNumber: 947,
            hpmControllerUUID: privateHPMUUID
        )
        let signature = try #require(CableHardwareSignature(identity: identity))
        let record = makeRecord(name: "Privacy sample", signatures: [signature])
        let data = try JSONEncoder().encode(SavedCableLibrary(cables: [record]))
        let json = try #require(String(data: data, encoding: .utf8))

        #expect(!json.contains(String(runtimeRegistryID)))
        #expect(!json.contains(privateHPMUUID))
        #expect(!json.contains(privatePortKey))
        #expect(!json.contains("hpmControllerUUID"))
        #expect(!json.contains("parentPortType"))
        #expect(!json.contains("parentPortNumber"))
    }

    private func makeIdentity(
        id: UInt64 = 42,
        endpoint: USBPDSOP.Endpoint = .sopPrime,
        parentPortType: Int = 2,
        parentPortNumber: Int = 1,
        vdos: [UInt32] = [0x1800_05AC, 0x0000_1234, 0x0001_0002, 0x0000_2043],
        hpmControllerUUID: String? = "12345678-1234-1234-1234-123456789ABC"
    ) -> USBPDSOP {
        USBPDSOP(
            id: id,
            endpoint: endpoint,
            parentPortType: parentPortType,
            parentPortNumber: parentPortNumber,
            vendorID: 0x05AC,
            productID: 0x1234,
            bcdDevice: 0x0102,
            vdos: vdos,
            specRevision: 3,
            hpmControllerUUID: hpmControllerUUID
        )
    }

    private func makeRecord(
        id: UUID = UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!,
        shortCode: String = "C-AAAA",
        name: String,
        signatures: [CableHardwareSignature] = []
    ) -> SavedCableRecord {
        SavedCableRecord(
            id: id,
            shortCode: shortCode,
            name: name,
            knownSignatures: signatures,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_700_000_100)
        )
    }

    private func makeSession(
        setup: String,
        recordedAt: TimeInterval = 1_700_000_200,
        dataOutcome: CableTestSession.DataEvidence.Outcome? = nil,
        powerOutcome: CableTestSession.PowerEvidence.Outcome? = nil,
        resistanceTier: CableTestSession.ResistanceEvidence.Tier? = nil,
        quality: CableTestSession.QualityOutcome = .notFullyTested
    ) -> CableTestSession {
        CableTestSession(
            recordedAt: Date(timeIntervalSince1970: recordedAt),
            setupName: setup,
            host: .init(model: "Mac test host", operatingSystem: "macOS test", portLabel: "Left port"),
            device: .init(name: "Test device", vendorID: 0x1234, productID: 0x5678),
            charger: .init(name: "Test charger", advertisedWatts: 100),
            data: dataOutcome.map {
                .init(
                    outcome: $0,
                    hostGbps: 40,
                    cableAdvertisedGbps: 40,
                    deviceGbps: 40,
                    activeGbps: $0 == .belowClaim ? 10 : 40,
                    summary: "Data-path evidence"
                )
            },
            power: powerOutcome.map {
                .init(
                    outcome: $0,
                    cableRatedWatts: 100,
                    chargerAdvertisedWatts: 100,
                    negotiatedCeilingWatts: 100,
                    summary: "Power-path evidence"
                )
            },
            resistance: resistanceTier.map {
                .init(milliohms: $0 == .high ? 310 : 90, sampleCount: 12, rSquared: 0.98, tier: $0)
            },
            stability: .init(verdict: .performing, observationCount: 20),
            quality: quality
        )
    }

    private func makePopulatedLibrary() throws -> SavedCableLibrary {
        let signature = try #require(CableHardwareSignature(identity: makeIdentity()))
        let session = CableTestSession(
            id: UUID(uuidString: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB")!,
            recordedAt: Date(timeIntervalSince1970: 1_700_000_200),
            setupName: "Desk setup",
            setupNote: "Direct connection",
            host: .init(model: "MacBook Pro", operatingSystem: "macOS", portLabel: "Left rear"),
            device: .init(name: "External SSD", vendorID: 0x1234, productID: 0x5678),
            charger: .init(name: "100 W charger", advertisedWatts: 100),
            data: .init(
                outcome: .deliveredClaim,
                hostGbps: 40,
                cableAdvertisedGbps: 40,
                cableConfirmedGbps: 40,
                deviceGbps: 40,
                activeGbps: 40,
                summary: "Delivered the advertised data rate"
            ),
            power: .init(
                outcome: .deliveredRating,
                cableRatedWatts: 100,
                chargerAdvertisedWatts: 100,
                negotiatedCeilingWatts: 100,
                summary: "Reached the cable rating"
            ),
            resistance: .init(milliohms: 82.5, sampleCount: 15, rSquared: 0.99, tier: .good),
            stability: .init(verdict: .performing, observationCount: 30),
            quality: .verified,
            displays: [.init(summary: "4K display remained stable")]
        )
        let record = SavedCableRecord(
            id: UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!,
            shortCode: "C-AAAA",
            name: "Desk cable",
            note: "Known-good reference",
            knownSignatures: [signature],
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_700_000_200),
            sessions: [session]
        )
        return SavedCableLibrary(cables: [record])
    }

    private func temporaryDirectory(named testName: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("CableHistoryTests-\(testName)-\(UUID().uuidString)", isDirectory: true)
    }
}
