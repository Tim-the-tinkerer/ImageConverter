import SwiftUI

struct SettingsPanel: View {
    @EnvironmentObject var model: ConverterModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Settings")
                    .font(.title3.weight(.semibold))

                formatSection
                if model.settings.outputFormat == .webp {
                    webpSection
                }
                if model.settings.outputFormat.supportsQuality,
                   !(model.settings.outputFormat == .webp && model.settings.webpLossless) {
                    qualitySection
                }
                if model.settings.outputFormat.supportsJPEGChromaSubsampling {
                    jpegSubsamplingSection
                }
                resizeSection
                optionsSection
                if model.settings.archiveOriginals {
                    archiveSection
                    folderHint
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
        .disabled(model.isConverting)
    }

    private var formatSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Output format")
                .font(.subheadline.weight(.semibold))
            Picker("Format", selection: $model.settings.outputFormat) {
                ForEach(ImageFormat.encodableFormats) { format in
                    Text(format.displayName).tag(format)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            Text("New files are saved next to the originals.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private var qualitySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Quality")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(Int((model.settings.quality * 100).rounded()))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: $model.settings.quality, in: 0.1...1.0, step: 0.05)
            Text("Higher quality = larger files")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private var webpSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("WebP options")
                .font(.subheadline.weight(.semibold))
            Toggle("Lossless", isOn: $model.settings.webpLossless)
                .toggleStyle(.checkbox)
            Text(
                model.settings.webpLossless
                    ? "Exact pixels; usually larger than lossy WebP."
                    : "Lossy WebP — use Quality below for size vs detail."
            )
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var jpegSubsamplingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("JPEG chroma subsampling")
                .font(.subheadline.weight(.semibold))
            Picker("Subsampling", selection: $model.settings.jpegChromaSubsampling) {
                ForEach(JPEGChromaSubsampling.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            Text(model.settings.jpegChromaSubsampling.detail)
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Text("4:4:4 keeps the most color detail (text, graphics). 4:2:0 is smallest and common for photos.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var resizeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Resize")
                .font(.subheadline.weight(.semibold))
            Picker("Resize", selection: $model.settings.resizeMode) {
                ForEach(ResizeMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)

            switch model.settings.resizeMode {
            case .none:
                EmptyView()
            case .maxDimension:
                labeledStepper(
                    title: "Longest edge (px)",
                    value: $model.settings.maxDimension,
                    range: 64...16384,
                    step: 64
                )
            case .exactWidth:
                labeledStepper(
                    title: "Width (px)",
                    value: $model.settings.exactWidth,
                    range: 16...16384,
                    step: 16
                )
            case .scalePercent:
                labeledStepper(
                    title: "Scale",
                    value: $model.settings.scalePercent,
                    range: 1...400,
                    step: 5,
                    suffix: "%"
                )
            }
        }
    }

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Options")
                .font(.subheadline.weight(.semibold))
            Toggle("Keep original file names", isOn: $model.settings.keepOriginalName)
            Toggle("Strip metadata (EXIF / GPS)", isOn: $model.settings.stripMetadata)
            Toggle("Move originals into archive folder", isOn: $model.settings.archiveOriginals)
        }
        .toggleStyle(.checkbox)
    }

    private var archiveSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Archive location")
                .font(.subheadline.weight(.semibold))
            Text("Where to create the folder for the old files")
                .font(.caption)
                .foregroundStyle(.secondary)
            Picker("Location", selection: $model.settings.archiveLocation) {
                ForEach(ArchiveLocationMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .onChange(of: model.settings.archiveLocation) { newValue in
                if newValue == .custom, model.settings.customArchiveFolder == nil {
                    model.chooseCustomArchiveFolder()
                }
            }

            if model.settings.archiveLocation == .custom {
                HStack(alignment: .top, spacing: 8) {
                    Text(model.settings.customArchiveFolder?.path ?? "No folder selected")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    Button("Change…") {
                        model.chooseCustomArchiveFolder()
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    private var folderHint: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Originals archive", systemImage: "folder.badge.minus")
                .font(.subheadline.weight(.semibold))
            Text("After converting, the old files are moved into:")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(ConversionSettings.convertedFolderName())
                .font(.caption.weight(.medium).monospaced())
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
            Text("The new converted images stay where the originals were.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.top, 4)
    }

    private func labeledStepper(
        title: String,
        value: Binding<Int>,
        range: ClosedRange<Int>,
        step: Int,
        suffix: String = ""
    ) -> some View {
        HStack {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            TextField(
                "",
                value: value,
                format: .number
            )
            .textFieldStyle(.roundedBorder)
            .frame(width: 80)
            .multilineTextAlignment(.trailing)
            if !suffix.isEmpty {
                Text(suffix)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Stepper("", value: value, in: range, step: step)
                .labelsHidden()
        }
        .onChange(of: value.wrappedValue) { newValue in
            if newValue < range.lowerBound { value.wrappedValue = range.lowerBound }
            if newValue > range.upperBound { value.wrappedValue = range.upperBound }
        }
    }
}
