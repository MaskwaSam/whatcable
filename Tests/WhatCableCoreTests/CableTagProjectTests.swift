import Foundation
import Testing
@testable import WhatCableCore

@Suite("Cable tag project")
struct CableTagProjectTests {
    @Test("E-marker maximum labels the cable rating")
    func advertisedRatingWinsAboveObservedLink() throws {
        let speed = try #require(CableTagSpeed(advertisedGbps: 80, confirmedGbps: 40))
        #expect(speed.megabitsPerSecond == 80_000)
        #expect(speed.evidence == .advertisedMaximum)
        #expect(speed.plateLabel == "80 Gb/s")
        #expect(speed.badge == "80G")
    }

    @Test("Observed speed wins when it disproves a lower e-marker claim")
    func observedSpeedWinsOverLowerClaim() throws {
        let speed = try #require(CableTagSpeed(advertisedGbps: 20, confirmedGbps: 40))
        #expect(speed.megabitsPerSecond == 40_000)
        #expect(speed.evidence == .testedMinimum)
        #expect(speed.plateLabel == "40 Gb/s+")
    }

    @Test("An unmarked cable uses honest tested-minimum wording")
    func observedOnlySpeed() throws {
        let usb2 = try #require(CableTagSpeed(advertisedGbps: nil, confirmedGbps: 0.48))
        #expect(usb2.megabitsPerSecond == 480)
        #expect(usb2.evidence == .testedMinimum)
        #expect(usb2.plateLabel == "480 Mb/s+")
        #expect(usb2.badge == "480M")
    }

    @Test("No tag speed is invented without evidence")
    func noEvidenceProducesNoSpeed() {
        #expect(CableTagSpeed(advertisedGbps: nil, confirmedGbps: nil) == nil)
        #expect(CableTagSpeed(advertisedGbps: 0, confirmedGbps: -1) == nil)
    }

    @Test("Default plate dimensions are printable and valid")
    func defaultParametersValidate() throws {
        let speed = try #require(CableTagSpeed(advertisedGbps: 40, confirmedGbps: 40))
        let parameters = CableTagParameters(speed: speed)
        try parameters.validate()
        #expect(parameters.suggestedDirectoryName == "Cable-40G-Rated-Tag")
        #expect(parameters.outputStem == "Cable-40G-Rated")
    }

    @Test("A string hole must leave material around the edge")
    func rejectsOversizedHole() throws {
        let speed = try #require(CableTagSpeed(advertisedGbps: 10, confirmedGbps: 10))
        var parameters = CableTagParameters(speed: speed)
        parameters.holeDiameterMM = 16
        #expect(throws: CableTagParameters.ValidationError.invalidHole) {
            try parameters.validate()
        }
    }

    @Test("Project writer creates a transparent offline recipe")
    func writerCreatesProject() throws {
        let speed = try #require(CableTagSpeed(advertisedGbps: nil, confirmedGbps: 10))
        let parameters = CableTagParameters(speed: speed)
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CableTagProjectTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        try CableTagProjectWriter.write(parameters: parameters, to: directory)

        let parametersURL = directory.appendingPathComponent(CableTagProjectWriter.parametersFilename)
        let generatorURL = directory.appendingPathComponent(CableTagProjectWriter.generatorFilename)
        let readmeURL = directory.appendingPathComponent(CableTagProjectWriter.instructionsFilename)
        #expect(FileManager.default.fileExists(atPath: parametersURL.path))
        #expect(FileManager.default.fileExists(atPath: generatorURL.path))
        #expect(FileManager.default.fileExists(atPath: readmeURL.path))

        let decoded = try JSONDecoder().decode(
            CableTagParameters.self,
            from: Data(contentsOf: parametersURL)
        )
        #expect(decoded == parameters)

        let generator = try String(contentsOf: generatorURL, encoding: .utf8)
        #expect(generator.contains("doc.saveAs(fcstd_path)"))
        #expect(generator.contains("Part.export([result], step_path)"))
        #expect(generator.contains("mesh.write(stl_path)"))
        #expect(!generator.contains("requests."))
        #expect(!generator.contains("urllib"))

        let readme = try String(contentsOf: readmeURL, encoding: .utf8)
        #expect(readme.contains("no account, subscription"))
        #expect(readme.contains("freecadcmd generate_tag.py"))
    }

    @Test("Negotiated link tiers expose numeric tested minima")
    func linkSpeedNumericValue() {
        #expect(LinkSpeed(tier: .usb2, badge: "480M").gigabitsPerSecond == 0.48)
        #expect(LinkSpeed(tier: .usb20g, badge: "20G").gigabitsPerSecond == 20)
        #expect(LinkSpeed(tier: .tb80, badge: "80G").gigabitsPerSecond == 80)
    }
}
