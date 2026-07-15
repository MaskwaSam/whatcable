import AppKit
import SwiftUI
import WhatCableAppKit
import WhatCableCore

struct CableTagRequest: Identifiable {
    let id = UUID()
    let speed: CableTagSpeed
    let label: String?

    init(speed: CableTagSpeed, label: String? = nil) {
        self.speed = speed
        self.label = label
    }
}

struct CableTagSheet: View {
    let speed: CableTagSpeed
    let dismiss: () -> Void

    @Environment(\.fontScale) private var fontScale
    @State private var parameters: CableTagParameters
    @State private var exportStatus: ExportStatus = .idle

    private enum ExportStatus {
        case idle
        case exporting
        case complete(CableTagExportOutcome)
        case failed(String)
    }

    init(speed: CableTagSpeed, label: String? = nil, dismiss: @escaping () -> Void) {
        self.speed = speed
        self.dismiss = dismiss
        _parameters = State(initialValue: CableTagParameters(speed: speed, label: label))
    }

    private var validationMessage: String? {
        do {
            try parameters.validate()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            CableTagPreview(parameters: parameters)
                .frame(height: 112 * fontScale)

            HStack(alignment: .top, spacing: 8) {
                Image(systemName: speed.evidence == .advertisedMaximum
                    ? "checkmark.seal"
                    : "speedometer")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: speed.evidence == .advertisedMaximum
                        ? "E-marker rating"
                        : "Observed minimum")
                        .scaledFont(.callout, weight: .semibold)
                    Text(verbatim: speed.evidenceDescription)
                        .scaledFont(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Divider()
            editor
            statusView
            Divider()
            actions
        }
        .padding(20)
        .frame(width: 590 * fontScale)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "tag.fill")
                .scaledFont(.title2)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: "Make a printable cable tag")
                    .scaledFont(.title3, weight: .bold)
                Text(verbatim: "A local FreeCAD plate with raised speed text and a through-hole for string.")
                    .scaledFont(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var editor: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 9) {
            GridRow {
                Text(verbatim: "Plate text")
                    .scaledFont(.body)
                TextField("", text: $parameters.label)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Plate text")
                    .gridCellColumns(3)
            }

            GridRow {
                dimensionLabel("Length")
                dimensionField($parameters.lengthMM, accessibilityLabel: "Length in millimetres")
                dimensionLabel("Width")
                dimensionField($parameters.widthMM, accessibilityLabel: "Width in millimetres")
            }
            GridRow {
                dimensionLabel("Thickness")
                dimensionField($parameters.thicknessMM, accessibilityLabel: "Thickness in millimetres")
                dimensionLabel("String hole")
                dimensionField($parameters.holeDiameterMM, accessibilityLabel: "String hole diameter in millimetres")
            }
            GridRow {
                dimensionLabel("Text height")
                dimensionField($parameters.textHeightMM, accessibilityLabel: "Text height in millimetres")
                dimensionLabel("Raised by")
                dimensionField($parameters.embossDepthMM, accessibilityLabel: "Raised text depth in millimetres")
            }
        }
    }

    private func dimensionLabel(_ text: String) -> some View {
        Text(verbatim: text)
            .scaledFont(.body)
            .foregroundStyle(.secondary)
    }

    private func dimensionField(
        _ value: Binding<Double>,
        accessibilityLabel: String
    ) -> some View {
        HStack(spacing: 4) {
            TextField("", value: value, format: .number.precision(.fractionLength(0...1)))
                .textFieldStyle(.roundedBorder)
                .frame(width: 62 * fontScale)
                .accessibilityLabel(accessibilityLabel)
            Text(verbatim: "mm")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var statusView: some View {
        if let validationMessage {
            statusRow(icon: "exclamationmark.triangle.fill", color: .orange, text: validationMessage)
        } else {
            switch exportStatus {
            case .idle:
                statusRow(
                    icon: "lock.shield",
                    color: .secondary,
                    text: "Everything is generated locally. No account, payment, API key, or internet connection is used."
                )
            case .exporting:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(verbatim: "Creating the tag project…")
                        .scaledFont(.callout)
                }
            case .failed(let message):
                statusRow(icon: "xmark.octagon.fill", color: .red, text: message)
            case .complete(let outcome):
                completionView(outcome)
            }
        }
    }

    private func statusRow(icon: String, color: Color, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).foregroundStyle(color)
            Text(verbatim: text)
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func completionView(_ outcome: CableTagExportOutcome) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            switch outcome.state {
            case .generated:
                statusRow(
                    icon: "checkmark.circle.fill",
                    color: .green,
                    text: "FreeCAD project, STEP model, and STL print file were created successfully."
                )
            case .waitingForFreeCAD:
                statusRow(
                    icon: "hammer.circle",
                    color: .orange,
                    text: "The editable recipe is saved. FreeCAD is not installed on this Mac, so install free FreeCAD 1.1+ and run generate_tag.py to create the FCStd, STEP, and STL files."
                )
            case .generatorFailed(let message):
                statusRow(icon: "exclamationmark.triangle.fill", color: .orange, text: message)
            }

            HStack(spacing: 12) {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([outcome.folderURL])
                } label: {
                    Text(verbatim: "Show folder in Finder")
                }
                .buttonStyle(.link)

                if case .waitingForFreeCAD = outcome.state,
                   let url = URL(string: "https://www.freecad.org/downloads.php") {
                    Button {
                        NSWorkspace.shared.open(url)
                    } label: {
                        Text(verbatim: "Get free FreeCAD")
                    }
                    .buttonStyle(.link)
                }

                if let document = outcome.outputURLs.first(where: { $0.pathExtension == "FCStd" }) {
                    Button {
                        NSWorkspace.shared.open(document)
                    } label: {
                        Text(verbatim: "Open in FreeCAD")
                    }
                    .buttonStyle(.link)
                }
            }
            .scaledFont(.caption)
        }
    }

    private var actions: some View {
        HStack {
            Spacer()
            Button(action: dismiss) {
                Text(verbatim: "Close")
            }
            .keyboardShortcut(.cancelAction)

            Button(action: export) {
                Text(verbatim: "Save tag project…")
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(validationMessage != nil || isExporting)
        }
    }

    private var isExporting: Bool {
        if case .exporting = exportStatus { return true }
        return false
    }

    @MainActor
    private func export() {
        guard validationMessage == nil,
              let parent = CableTagDirectoryPicker.chooseParentDirectory() else { return }

        let requestedParameters = parameters
        exportStatus = .exporting
        Task {
            do {
                let outcome = try await CableTagExportService.export(
                    parameters: requestedParameters,
                    to: parent
                )
                exportStatus = .complete(outcome)
            } catch {
                exportStatus = .failed(error.localizedDescription)
            }
        }
    }
}

private struct CableTagPreview: View {
    let parameters: CableTagParameters

    var body: some View {
        GeometryReader { geometry in
            let availableWidth = max(1, geometry.size.width)
            let availableHeight = max(1, geometry.size.height)
            let ratio = max(1, parameters.lengthMM / max(parameters.widthMM, 1))
            let tagWidth = min(availableWidth, availableHeight * ratio)
            let tagHeight = tagWidth / ratio
            let holeSize = tagHeight * parameters.holeDiameterMM / max(parameters.widthMM, 1)

            ZStack {
                Capsule()
                    .fill(.quaternary)
                    .overlay(Capsule().stroke(.secondary.opacity(0.5), lineWidth: 1))

                Circle()
                    .fill(Color(nsColor: .windowBackgroundColor))
                    .overlay(Circle().stroke(.secondary.opacity(0.55), lineWidth: 1))
                    .frame(width: holeSize, height: holeSize)
                    .position(x: tagHeight / 2, y: tagHeight / 2)

                Text(verbatim: parameters.label)
                    .font(.system(size: max(11, tagHeight * 0.29), weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
                    .frame(width: max(1, tagWidth - tagHeight - 14), alignment: .center)
                    .position(x: tagHeight + (tagWidth - tagHeight) / 2 - 3, y: tagHeight / 2)
            }
            .frame(width: tagWidth, height: tagHeight)
            .position(x: availableWidth / 2, y: availableHeight / 2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview of cable tag labelled \(parameters.label)")
    }
}
