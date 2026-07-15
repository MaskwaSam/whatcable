import SwiftUI
import WhatCableAppKit
import WhatCableCore

struct SavedCablesView: View {
    let dismiss: () -> Void

    @ObservedObject private var store = SavedCableStore.shared
    @State private var selection: UUID?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if let loadError = store.loadError {
                storageError(loadError)
            } else if store.cables.isEmpty {
                emptyState
            } else {
                library
            }
        }
        .frame(minWidth: 560, minHeight: 420, maxHeight: .infinity)
        .onAppear { selectFirstIfNeeded() }
        .onChange(of: store.library) { _, _ in selectFirstIfNeeded() }
    }

    private var header: some View {
        HStack {
            Image(systemName: "tray.full")
                .scaledFont(.title2)
            VStack(alignment: .leading, spacing: 1) {
                Text(String(localized: "Saved Cables", bundle: _coreLocalizedBundle))
                    .scaledFont(.headline, weight: .bold)
                Text(String(localized: "What each of your cables has delivered over time", bundle: _coreLocalizedBundle))
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(String(localized: "Done", bundle: _appLocalizedBundle), action: dismiss)
                .keyboardShortcut(.cancelAction)
        }
        .padding(12)
    }

    private var library: some View {
        NavigationSplitView {
            List(store.cables, selection: $selection) { cable in
                SavedCableRow(cable: cable)
                    .tag(cable.id)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 270)
        } detail: {
            if let selection, store.cable(id: selection) != nil {
                SavedCableDetailView(cableID: selection) {
                    self.selection = store.cables.first?.id
                }
            } else {
                Text(verbatim: "Select a cable")
                    .scaledFont(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationSplitViewStyle(.balanced)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "cable.connector")
                .scaledFont(.largeTitle)
                .foregroundStyle(.secondary)
            Text(String(localized: "No saved cables yet", bundle: _coreLocalizedBundle))
                .scaledFont(.headline, weight: .bold)
            Text(verbatim: "Connect a cable and choose Save cable test on its port. You can name the physical cable and record the first setup in one step.")
                .scaledFont(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 410)
            Label {
                Text(verbatim: "Everything stays in a local JSON file—no account or subscription.")
                    .scaledFont(.caption)
            } icon: {
                Image(systemName: "lock.shield")
            }
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(36)
    }

    private func storageError(_ message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "externaldrive.badge.exclamationmark")
                .scaledFont(.largeTitle)
                .foregroundStyle(.orange)
            Text(verbatim: "Saved cable library could not be opened")
                .scaledFont(.headline, weight: .bold)
            Text(verbatim: message)
                .scaledFont(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 440)
            Text(verbatim: "The existing file has not been overwritten:\n\(store.fileURL.path)")
                .scaledFont(.caption, design: .monospaced)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
            Button("Try Again") { store.reload() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(36)
    }

    private func selectFirstIfNeeded() {
        if let selection, store.cable(id: selection) != nil { return }
        selection = store.cables.first?.id
    }
}

private struct SavedCableRow: View {
    let cable: SavedCableRecord

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "cable.connector.horizontal")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: cable.name)
                    .scaledFont(.body, weight: .semibold)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Text(verbatim: cable.shortCode)
                        .scaledFont(.caption, design: .monospaced, weight: .medium)
                    Text(verbatim: "·")
                    Text(verbatim: "\(cable.sessions.count) \(cable.sessions.count == 1 ? "test" : "tests")")
                }
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
    }
}

private struct SavedCableDetailView: View {
    let cableID: UUID
    let onDeleted: () -> Void

    @ObservedObject private var store = SavedCableStore.shared
    @State private var editing = false
    @State private var confirmingDelete = false
    @State private var mutationError: String?
    @State private var tagRequest: CableTagRequest?

    private var cable: SavedCableRecord? { store.cable(id: cableID) }

    var body: some View {
        Group {
            if let cable {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        cableHeader(cable)
                        DiagnosisCard(diagnosis: SavedCableDiagnosis(sessions: cable.sessions))
                        identityCard(cable)
                        history(cable)
                    }
                    .padding(16)
                }
                .sheet(isPresented: $editing) {
                    ScaledHost {
                        RenameSavedCableSheet(cable: cable) { name, note in
                            try store.rename(cableID: cable.id, name: name, note: note)
                            editing = false
                        } dismiss: {
                            editing = false
                        }
                    }
                }
                .sheet(item: $tagRequest) { request in
                    ScaledHost {
                        CableTagSheet(speed: request.speed, label: request.label) {
                            tagRequest = nil
                        }
                    }
                }
                .alert(
                    String(localized: "Delete this cable and its history?", bundle: _coreLocalizedBundle),
                    isPresented: $confirmingDelete
                ) {
                    Button(String(localized: "Delete", bundle: _coreLocalizedBundle), role: .destructive) {
                        do {
                            try store.delete(cableID: cable.id)
                            onDeleted()
                        } catch {
                            mutationError = error.localizedDescription
                        }
                    }
                    Button(String(localized: "Cancel", bundle: _appLocalizedBundle), role: .cancel) {}
                } message: {
                    Text(String(localized: "This removes the cable and everything recorded for it. It can't be undone.", bundle: _coreLocalizedBundle))
                }
                .alert("Could not update saved cable", isPresented: Binding(
                    get: { mutationError != nil },
                    set: { if !$0 { mutationError = nil } }
                )) {
                    Button("OK", role: .cancel) { mutationError = nil }
                } message: {
                    Text(verbatim: mutationError ?? "")
                }
            }
        }
    }

    private func cableHeader(_ cable: SavedCableRecord) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: cable.name)
                    .scaledFont(.title2, weight: .bold)
                HStack(spacing: 6) {
                    Text(verbatim: cable.shortCode)
                        .scaledFont(.callout, design: .monospaced, weight: .semibold)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                    Text(verbatim: "\(cable.sessions.count) recorded \(cable.sessions.count == 1 ? "test" : "tests")")
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                }
                if let note = cable.note {
                    Text(verbatim: note)
                        .scaledFont(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let speed = bestTagSpeed(cable) {
                Button {
                    tagRequest = CableTagRequest(
                        speed: speed,
                        label: "\(speed.plateLabel) \(cable.shortCode)"
                    )
                } label: {
                    Label("Make tag", systemImage: "tag")
                }
                .buttonStyle(.borderless)
                .help("Create a printable tag with this cable's speed and physical short code")
            }
            Menu {
                Button(String(localized: "Rename", bundle: _coreLocalizedBundle)) { editing = true }
                Divider()
                Button(String(localized: "Delete", bundle: _coreLocalizedBundle), role: .destructive) {
                    confirmingDelete = true
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }

    private func bestTagSpeed(_ cable: SavedCableRecord) -> CableTagSpeed? {
        let evidence = cable.sessions.compactMap(\.data)
        let advertised = evidence.compactMap(\.cableAdvertisedGbps).max()
        // A slower recent setup cannot erase a higher rate this physical cable
        // already demonstrated. Negotiated rates remain tested floors, not caps.
        let confirmed = evidence.flatMap { [$0.cableConfirmedGbps, $0.activeGbps] }
            .compactMap { $0 }
            .max()
        return CableTagSpeed(advertisedGbps: advertised, confirmedGbps: confirmed)
    }

    private func identityCard(_ cable: SavedCableRecord) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Physical identity", systemImage: "tag")
                .scaledFont(.headline, weight: .semibold)
            Text(verbatim: "Mark this cable or its printed tag with \(cable.shortCode). That short code—not the e-marker—is the dependable way to distinguish identical or unmarked physical cables.")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: cable.knownSignatures.isEmpty
                 ? "No readable e-marker signature is associated with this record."
                 : "\(cable.knownSignatures.count) e-marker \(cable.knownSignatures.count == 1 ? "signature" : "signatures") saved as matching hints.")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(11)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 9))
    }

    @ViewBuilder
    private func history(_ cable: SavedCableRecord) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(String(localized: "History", bundle: _coreLocalizedBundle))
                .scaledFont(.headline, weight: .semibold)
            if cable.sessions.isEmpty {
                Text(String(localized: "No history yet", bundle: _coreLocalizedBundle))
                    .scaledFont(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(cable.sessions.sorted { $0.recordedAt > $1.recordedAt }) { session in
                    CableTestSessionCard(session: session)
                }
            }
        }
    }
}

private struct DiagnosisCard: View {
    let diagnosis: SavedCableDiagnosis

    private var presentation: (icon: String, color: Color, title: String, detail: String) {
        switch diagnosis.verdict {
        case .needsMoreEvidence:
            return (
                "questionmark.circle", .secondary, "Test another setup",
                diagnosis.testCount == 0
                    ? "No test snapshots have been recorded yet."
                    : "There is not enough comparable evidence yet. Record this cable with a different Mac, port, device, dock, or charger."
            )
        case .problemNeedsConfirmation:
            return (
                "exclamationmark.triangle.fill", .orange, "Problem recorded—compare another setup",
                "This setup recorded concrete below-claim, high-resistance, repeated-drop, or overcurrent evidence. Treat that result seriously, but test a different port or device before deciding whether the cable is the common cause."
            )
        case .performingAcrossSetups:
            return (
                "checkmark.seal.fill", .green, "Performing across setups",
                "The cable met a claimed capability in \(diagnosis.verifiedSetupCount) distinct setups, with no concrete fault recorded."
            )
        case .likelyCableOrConnection:
            return (
                "exclamationmark.triangle.fill", .orange, "Problem follows the cable or its connectors",
                "Concrete below-claim, resistance, drop, or overcurrent evidence appeared in \(diagnosis.problemSetupCount) different setups. Inspect both plugs and contacts, then compare with a known-good cable."
            )
        case .setupSpecific:
            return (
                "arrow.triangle.branch", .blue, "Likely setup-specific",
                "One setup recorded a concrete problem while another verified the cable. Check the host, port, dock, charger, device, and connector seating in the affected setup."
            )
        case .mixedEvidence:
            return (
                "circle.lefthalf.filled", .orange, "Mixed evidence",
                "The saved tests do not point consistently to one cause yet. Repeat the affected setups and add a known-good comparison cable."
            )
        }
    }

    var body: some View {
        let value = presentation
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: value.icon).foregroundStyle(value.color)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: value.title).scaledFont(.headline, weight: .semibold)
                Text(verbatim: value.detail)
                    .scaledFont(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: "\(diagnosis.testCount) tests · \(diagnosis.setupCount) setups")
                    .scaledFont(.caption, weight: .medium)
                    .foregroundStyle(value.color)
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .background(value.color.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
    }
}

private struct CableTestSessionCard: View {
    let session: CableTestSession

    private var quality: (String, Color) {
        switch session.quality {
        case .verified: return ("Verified", .green)
        case .notFullyTested: return ("Not fully tested", .secondary)
        case .caution: return ("Caution", .orange)
        case .needsAttention: return ("Needs attention", .red)
        }
    }

    var body: some View {
        let quality = quality
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: session.setupName)
                    .scaledFont(.body, weight: .semibold)
                Spacer()
                Text(verbatim: quality.0)
                    .scaledFont(.caption, weight: .semibold)
                    .foregroundStyle(quality.1)
            }
            Text(verbatim: session.recordedAt.formatted(date: .abbreviated, time: .shortened))
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
            if let note = session.setupNote {
                Text(verbatim: note).scaledFont(.caption).foregroundStyle(.secondary)
            }
            evidence(icon: "desktopcomputer", text: "\(session.host.model) · \(session.host.operatingSystem) · \(session.host.portLabel)")
            if let device = session.device {
                evidence(icon: "externaldrive", text: device.name)
            }
            if let charger = session.charger {
                let watts = charger.advertisedWatts.map { " · advertised up to \($0)W" } ?? ""
                evidence(icon: "powerplug", text: charger.name + watts)
            }
            if let data = session.data {
                evidence(icon: "speedometer", text: data.summary)
                if let active = data.activeGbps {
                    evidence(icon: "arrow.left.arrow.right", text: "Negotiated signalling: \(Self.gbps(active)); not sustained throughput")
                }
            }
            if let power = session.power {
                evidence(icon: "bolt", text: power.summary)
                if let ceiling = power.negotiatedCeilingWatts {
                    evidence(icon: "gauge.with.dots.needle.50percent", text: "PD contract ceiling: \(ceiling)W; not continuous delivered power")
                }
            }
            if let resistance = session.resistance {
                evidence(
                    icon: "waveform.path.ecg",
                    text: String(format: "Connection loop: %.0f mΩ · %@ · %d stable samples (R² %.2f)", resistance.milliohms, resistance.tier.rawValue, resistance.sampleCount, resistance.rSquared)
                )
            }
            evidence(
                icon: "chart.xyaxis.line",
                text: "\(session.stability.observationCount) observations · \(session.stability.repeatedDropCount) drops · \(session.stability.overcurrentEventCount) overcurrent events"
            )
            ForEach(Array(session.displays.enumerated()), id: \.offset) { _, display in
                evidence(icon: "display", text: display.summary)
            }
        }
        .padding(11)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 9))
    }

    private func evidence(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: icon).foregroundStyle(.secondary).frame(width: 17)
            Text(verbatim: text)
                .scaledFont(.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private static func gbps(_ value: Double) -> String {
        value.rounded() == value ? "\(Int(value)) Gb/s" : String(format: "%.1f Gb/s", value)
    }
}

private struct RenameSavedCableSheet: View {
    let cable: SavedCableRecord
    let save: (String, String?) throws -> Void
    let dismiss: () -> Void

    @Environment(\.fontScale) private var fontScale
    @State private var name: String
    @State private var note: String
    @State private var saveError: String?

    init(cable: SavedCableRecord, save: @escaping (String, String?) throws -> Void, dismiss: @escaping () -> Void) {
        self.cable = cable
        self.save = save
        self.dismiss = dismiss
        _name = State(initialValue: cable.name)
        _note = State(initialValue: cable.note ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(String(localized: "Rename cable", bundle: _coreLocalizedBundle))
                .scaledFont(.title3, weight: .bold)
            LabeledContent(String(localized: "Name", bundle: _coreLocalizedBundle)) {
                TextField("", text: $name).textFieldStyle(.roundedBorder)
            }
            LabeledContent(String(localized: "Note (optional)", bundle: _coreLocalizedBundle)) {
                TextField("", text: $note).textFieldStyle(.roundedBorder)
            }
            if let saveError {
                Label(saveError, systemImage: "exclamationmark.triangle.fill")
                    .scaledFont(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Text(verbatim: cable.shortCode)
                    .scaledFont(.caption, design: .monospaced)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(String(localized: "Cancel", bundle: _appLocalizedBundle), action: dismiss)
                    .keyboardShortcut(.cancelAction)
                Button(String(localized: "Save", bundle: _coreLocalizedBundle)) {
                    do {
                        try save(name, note)
                        saveError = nil
                    } catch {
                        saveError = error.localizedDescription
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 430 * fontScale)
    }
}
