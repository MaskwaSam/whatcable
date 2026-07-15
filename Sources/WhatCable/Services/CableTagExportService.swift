import AppKit
import Foundation
import WhatCableCore

/// The only AppKit boundary in the tag workflow: SwiftUI has no simple native
/// API for choosing a parent directory and then creating a multi-file job in it.
@MainActor
enum CableTagDirectoryPicker {
    static func chooseParentDirectory() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Choose where to save the cable tag"
        panel.message = "A new folder containing the FreeCAD project and print files will be created here."
        panel.prompt = "Choose Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }
}

struct CableTagExportOutcome: Sendable {
    enum State: Sendable {
        case generated
        case waitingForFreeCAD
        case generatorFailed(String)
    }

    let folderURL: URL
    let state: State
    let outputURLs: [URL]
}

enum CableTagExportService {
    private struct ProcessResult: Sendable {
        let exitCode: Int32
        let output: String
        let didTimeout: Bool
    }

    private final class TimeoutMarker: @unchecked Sendable {
        private let lock = NSLock()
        private var fired = false

        func markFired() {
            lock.lock()
            fired = true
            lock.unlock()
        }

        var didFire: Bool {
            lock.lock()
            defer { lock.unlock() }
            return fired
        }
    }

    static func export(
        parameters: CableTagParameters,
        to parentDirectory: URL
    ) async throws -> CableTagExportOutcome {
        try parameters.validate()

        let fileManager = FileManager.default
        let finalURL = uniqueDirectoryURL(
            in: parentDirectory,
            preferredName: parameters.suggestedDirectoryName,
            fileManager: fileManager
        )
        let stagingURL = parentDirectory.appendingPathComponent(
            ".cordreader-cable-tag-\(UUID().uuidString)",
            isDirectory: true
        )

        var didMoveStagingDirectory = false
        defer {
            if !didMoveStagingDirectory {
                try? fileManager.removeItem(at: stagingURL)
            }
        }

        try CableTagProjectWriter.write(parameters: parameters, to: stagingURL)

        let scriptURL = stagingURL.appendingPathComponent(CableTagProjectWriter.generatorFilename)
        let outputBase = stagingURL.appendingPathComponent(parameters.outputStem)
        let state: CableTagExportOutcome.State

        if let freeCAD = freeCADExecutable(fileManager: fileManager) {
            do {
                let result = try await runFreeCAD(
                    executableURL: freeCAD,
                    scriptURL: scriptURL,
                    outputBaseURL: outputBase,
                    timeout: 120
                )
                if result.didTimeout {
                    let message = "FreeCAD did not finish within two minutes. The project recipe was still saved."
                    try writeFailureResultIfMissing(to: stagingURL, message: message)
                    state = .generatorFailed(message)
                } else if result.exitCode != 0 {
                    let detail = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
                    let message = detail.isEmpty
                        ? "FreeCAD exited with code \(result.exitCode). The project recipe was still saved."
                        : detail
                    try writeFailureResultIfMissing(to: stagingURL, message: message)
                    state = .generatorFailed(message)
                } else {
                    state = .generated
                }
            } catch {
                let message = "FreeCAD could not start: \(error.localizedDescription). The project recipe was still saved."
                try writeFailureResultIfMissing(to: stagingURL, message: message)
                state = .generatorFailed(message)
            }
        } else {
            try writePendingResult(to: stagingURL)
            state = .waitingForFreeCAD
        }

        try fileManager.moveItem(at: stagingURL, to: finalURL)
        didMoveStagingDirectory = true

        let expectedNames = [
            CableTagProjectWriter.parametersFilename,
            CableTagProjectWriter.generatorFilename,
            CableTagProjectWriter.instructionsFilename,
            "result.json",
            parameters.outputStem + ".FCStd",
            parameters.outputStem + ".step",
            parameters.outputStem + ".stl",
        ]
        let outputs = expectedNames
            .map { finalURL.appendingPathComponent($0) }
            .filter { fileManager.fileExists(atPath: $0.path) }

        return CableTagExportOutcome(folderURL: finalURL, state: state, outputURLs: outputs)
    }

    static func freeCADExecutable(fileManager: FileManager = .default) -> URL? {
        let candidates = [
            "/Applications/FreeCAD.app/Contents/Resources/bin/freecadcmd",
            NSHomeDirectory() + "/Applications/FreeCAD.app/Contents/Resources/bin/freecadcmd",
            "/opt/homebrew/bin/freecadcmd",
            "/usr/local/bin/freecadcmd",
            "/usr/bin/freecadcmd",
        ]

        for path in candidates where fileManager.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }

        let pathEntries = ProcessInfo.processInfo.environment["PATH"]?
            .split(separator: ":")
            .map(String.init) ?? []
        for directory in pathEntries {
            for name in ["freecadcmd", "FreeCADCmd"] {
                let path = URL(fileURLWithPath: directory).appendingPathComponent(name).path
                if fileManager.isExecutableFile(atPath: path) {
                    return URL(fileURLWithPath: path)
                }
            }
        }
        return nil
    }

    private static func uniqueDirectoryURL(
        in parent: URL,
        preferredName: String,
        fileManager: FileManager
    ) -> URL {
        let first = parent.appendingPathComponent(preferredName, isDirectory: true)
        guard fileManager.fileExists(atPath: first.path) else { return first }

        var suffix = 2
        while true {
            let candidate = parent.appendingPathComponent("\(preferredName)-\(suffix)", isDirectory: true)
            if !fileManager.fileExists(atPath: candidate.path) { return candidate }
            suffix += 1
        }
    }

    private static func writePendingResult(to directory: URL) throws {
        let value: [String: Any] = [
            "status": "waiting_for_freecad",
            "message": "Install free FreeCAD 1.1 or newer, then run generate_tag.py as described in README.txt.",
        ]
        let data = try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: directory.appendingPathComponent("result.json"), options: .atomic)
    }

    private static func writeFailureResultIfMissing(to directory: URL, message: String) throws {
        let url = directory.appendingPathComponent("result.json")
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        let value: [String: Any] = [
            "status": "error",
            "message": message,
            "source": "CordReader app",
        ]
        let data = try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: url, options: .atomic)
    }

    private static func runFreeCAD(
        executableURL: URL,
        scriptURL: URL,
        outputBaseURL: URL,
        timeout: TimeInterval
    ) async throws -> ProcessResult {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = executableURL
                process.arguments = [scriptURL.path]
                process.currentDirectoryURL = scriptURL.deletingLastPathComponent()
                var environment = ProcessInfo.processInfo.environment
                environment["CORDREADER_OUTPUT_BASE"] = outputBaseURL.path
                process.environment = environment
                process.standardInput = FileHandle.nullDevice

                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe

                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: error)
                    return
                }

                let marker = TimeoutMarker()
                let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
                timer.schedule(deadline: .now() + timeout)
                timer.setEventHandler {
                    if process.isRunning {
                        marker.markFired()
                        process.terminate()
                    }
                }
                timer.resume()
                defer { timer.cancel() }

                // Drain while the child runs so verbose FreeCAD output cannot
                // fill the pipe and deadlock the generation process.
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                continuation.resume(returning: ProcessResult(
                    exitCode: process.terminationStatus,
                    output: String(data: data, encoding: .utf8) ?? "",
                    didTimeout: marker.didFire
                ))
            }
        }
    }
}
