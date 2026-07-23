import SwiftUI

struct JobListView: View {
    @EnvironmentObject var model: ConverterModel

    var body: some View {
        Group {
            if model.jobs.isEmpty {
                emptyState
            } else {
                list
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray")
                .font(.system(size: 28))
                .foregroundStyle(.tertiary)
            Text("No images in queue")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.4))
        )
    }

    private var list: some View {
        List {
            ForEach(model.jobs) { job in
                JobRowView(job: job)
                    .contextMenu {
                        Button("Remove") {
                            model.removeJobs(ids: [job.id])
                        }
                        .disabled(model.isConverting)

                        if let out = job.outputURL {
                            Button("Show in Finder") {
                                model.revealInFinder(out)
                            }
                        }

                        Button("Show Original in Finder") {
                            model.revealInFinder(job.sourceURL)
                        }
                    }
            }
            .onDelete { indexSet in
                guard !model.isConverting else { return }
                let ids = Set(indexSet.compactMap { model.jobs.indices.contains($0) ? model.jobs[$0].id : nil })
                model.removeJobs(ids: ids)
            }
        }
        .listStyle(.inset(alternatesRowBackgrounds: true))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct JobRowView: View {
    @ObservedObject var job: ConversionJob

    var body: some View {
        HStack(spacing: 12) {
            statusIcon
                .frame(width: 20)

            VStack(alignment: .leading, spacing: 2) {
                Text(job.fileName)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 8) {
                    Text(job.dimensionsLabel)
                    Text("·")
                    Text(job.fileSizeLabel)
                    Text("·")
                    Text(job.status.label)
                        .foregroundStyle(statusColor)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

                if job.status == .converting {
                    ProgressView(value: max(0.05, job.progress))
                        .controlSize(.small)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch job.status {
        case .pending:
            Image(systemName: "photo")
                .foregroundStyle(.secondary)
        case .converting:
            ProgressView()
                .controlSize(.small)
        case .succeeded:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.red)
        case .cancelled:
            Image(systemName: "minus.circle.fill")
                .foregroundStyle(.orange)
        }
    }

    private var statusColor: Color {
        switch job.status {
        case .succeeded: return .green
        case .failed: return .red
        case .cancelled: return .orange
        case .converting: return .accentColor
        case .pending: return .secondary
        }
    }
}
