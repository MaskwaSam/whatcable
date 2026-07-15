import SwiftUI
import WhatCableAppKit
import WhatCableCore

struct CableTestCaptureRequest: Identifiable {
    let id = UUID()
    let signature: CableHardwareSignature?
    let session: CableTestSession
}

/// Explicitly records one summary snapshot. It never starts background history
/// collection, and it always asks which physical saved cable owns the result.
struct CableTestCaptureSheet: View {
    private enum TargetMode: String, CaseIterable {
        case newCable
        case existing
    }

    let request: CableTestCaptureRequest
    let dismiss: () -> Void

    @ObservedObject private var store = SavedCableStore.shared
    @Environment(\.fontScale) private var fontScale
    @State private var targetMode: TargetMode
    @State private var selectedCableID: UUID?
    @State private var newCableName = ""
    @State private var newCableNote = ""
    @State private var setupName: String
    @State private var setupNote: String
    @State private var saveError: String?

    init(request: CableTestCaptureRequest, dismiss: @escaping () -> Void) {
        self.request = request
        self.dismiss = dismiss

        let startsWithExistingCandidate: Bool
        switch SavedCableStore.shared.matches(for: request.signature) {
        case .likely: startsWithExistingCandidate = true
        case .unavailable, .none, .ambiguous: startsWithExistingCandidate = false
        }
        // A matching e-marker is not a per-unit serial. Even with exactly one
        // saved candidate, require the user to choose that physical record in
        // the picker before Record is enabled; a newly bought identical cable
        // must remain easy to save as a separate record.
        _selectedCableID = State(initialValue: nil)
        _targetMode = State(initialValue: startsWithExistingCandidate ? .existing : .newCable)
        _setupName = State(initialValue: request.session.setupName)
        _setupNote = State(initialValue: request.session.setupNote ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            identityNotice
            Divider()
            targetEditor
            setupEditor
            Divider()
            evidencePreview
            localOnlyNotice
            if let error = store.loadError ?? saveError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .scaledFont(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            actions
        }
        .padding(20)
        .frame(width: 590 * fontScale)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "square.and.arrow.down")
                .scaledFont(.title2)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "Record cable test")
                    .scaledFont(.title3, weight: .bold)
                Text(verbatim: "Save this connection as one setup snapshot for later comparison.")
                    .scaledFont(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var identityNotice: some View {
        switch store.matches(for: request.signature) {
        case .likely(let id):
            if let cable = store.cable(id: id) {
                notice(
                    icon: "questionmark.diamond",
                    color: .blue,
                    title: "Likely \(cable.name) (\(cable.shortCode))",
                    detail: "Its e-marker signature matches. Confirm the physical cable below; the signature is not a per-unit serial number."
                )
            }
        case .ambiguous(let ids):
            notice(
                icon: "person.2.badge.questionmark",
                color: .orange,
                title: "Several saved cables share this e-marker",
                detail: "Choose the physical cable by its name and short code. \(ids.count) saved records have the same signature."
            )
        case .unavailable:
            notice(
                icon: "cable.connector.slash",
                color: .orange,
                title: "No unique cable identity is readable",
                detail: "Unmarked and unread e-markers cannot be matched automatically. Choose a saved cable manually or create a new one."
            )
        case .none:
            notice(
                icon: "plus.circle",
                color: .secondary,
                title: "This e-marker is not in your library yet",
                detail: "Create a cable record, or choose an existing physical cable if you know this is one you already saved."
            )
        }
    }

    private func notice(icon: String, color: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).scaledFont(.callout, weight: .semibold)
                Text(verbatim: detail)
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var targetEditor: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(verbatim: "Physical cable")
                .scaledFont(.headline, weight: .semibold)

            if !store.cables.isEmpty {
                Picker("", selection: $targetMode) {
                    Text(verbatim: "New cable").tag(TargetMode.newCable)
                    Text(verbatim: "Existing saved cable").tag(TargetMode.existing)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            if targetMode == .existing, !store.cables.isEmpty {
                Picker(String(localized: "Saved cables", bundle: _coreLocalizedBundle), selection: $selectedCableID) {
                    Text(String(localized: "Pick…", bundle: _coreLocalizedBundle)).tag(UUID?.none)
                    ForEach(store.cables) { cable in
                        Text(verbatim: "\(cable.name) · \(cable.shortCode)").tag(Optional(cable.id))
                    }
                }
                .pickerStyle(.menu)
            } else {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    GridRow {
                        Text(String(localized: "Name", bundle: _coreLocalizedBundle))
                        TextField(String(localized: "e.g. Desk TB5 cable", bundle: _coreLocalizedBundle), text: $newCableName)
                            .textFieldStyle(.roundedBorder)
                    }
                    GridRow {
                        Text(String(localized: "Note (optional)", bundle: _coreLocalizedBundle))
                        TextField(String(localized: "e.g. left drawer", bundle: _coreLocalizedBundle), text: $newCableNote)
                            .textFieldStyle(.roundedBorder)
                    }
                }
            }
        }
    }

    private var setupEditor: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(verbatim: "Test setup")
                .scaledFont(.headline, weight: .semibold)
            Text(verbatim: "Use the same name when repeating this exact setup, and a different name when you change the Mac, port, dock, charger, or device.")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text(verbatim: "Setup name")
                    TextField("Mac + port + device/charger", text: $setupName)
                        .textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Text(verbatim: "Setup note")
                    TextField("Optional: orientation, adapter, workload…", text: $setupNote)
                        .textFieldStyle(.roundedBorder)
                }
            }
        }
    }

    private var evidencePreview: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(verbatim: "Snapshot evidence")
                    .scaledFont(.headline, weight: .semibold)
                Spacer()
                Text(verbatim: qualityLabel(request.session.quality))
                    .scaledFont(.caption, weight: .semibold)
                    .foregroundStyle(qualityColor(request.session.quality))
            }
            Text(verbatim: "\(request.session.host.model) · \(request.session.host.portLabel)")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
            if let data = request.session.data {
                evidenceLine(icon: "speedometer", text: data.summary)
            }
            if let power = request.session.power {
                evidenceLine(icon: "bolt", text: power.summary)
            }
            if let resistance = request.session.resistance {
                evidenceLine(
                    icon: "waveform.path.ecg",
                    text: String(format: "Stable connection loop: %.0f mΩ · %@ · %d samples", resistance.milliohms, resistance.tier.rawValue, resistance.sampleCount)
                )
            }
            evidenceLine(
                icon: "chart.xyaxis.line",
                text: "\(request.session.stability.observationCount) live observations · \(request.session.stability.repeatedDropCount) drops · \(request.session.stability.overcurrentEventCount) overcurrent events"
            )
        }
        .padding(10)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
    }

    private func evidenceLine(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: icon).foregroundStyle(.secondary).frame(width: 16)
            Text(verbatim: text)
                .scaledFont(.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var localOnlyNotice: some View {
        Label {
            Text(verbatim: "Saved locally as JSON. No account, subscription, paid API, or cloud service is used.")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
        } icon: {
            Image(systemName: "lock.shield").foregroundStyle(.secondary)
        }
    }

    private var actions: some View {
        HStack {
            Spacer()
            Button(String(localized: "Cancel", bundle: _appLocalizedBundle), action: dismiss)
                .keyboardShortcut(.cancelAction)
            Button(action: save) {
                Text(verbatim: "Record test")
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(!canSave || store.loadError != nil)
        }
    }

    private var canSave: Bool {
        guard !setupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if targetMode == .existing, !store.cables.isEmpty {
            return selectedCableID != nil
        }
        return !newCableName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func save() {
        var session = request.session
        session.setupName = setupName
        session.setupNote = setupNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : setupNote
        do {
            if targetMode == .existing, let selectedCableID, !store.cables.isEmpty {
                try store.record(session: session, for: selectedCableID, signature: request.signature)
            } else {
                try store.createAndRecord(
                    name: newCableName,
                    note: newCableNote,
                    signature: request.signature,
                    session: session
                )
            }
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func qualityLabel(_ quality: CableTestSession.QualityOutcome) -> String {
        switch quality {
        case .verified: return "Verified in this setup"
        case .notFullyTested: return "Not fully tested"
        case .caution: return "Caution"
        case .needsAttention: return "Needs attention"
        }
    }

    private func qualityColor(_ quality: CableTestSession.QualityOutcome) -> Color {
        switch quality {
        case .verified: return .green
        case .notFullyTested: return .secondary
        case .caution: return .orange
        case .needsAttention: return .red
        }
    }
}
