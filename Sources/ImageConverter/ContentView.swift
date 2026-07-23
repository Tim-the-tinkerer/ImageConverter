import SwiftUI

struct ContentView: View {
    @EnvironmentObject var model: ConverterModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        HSplitView {
            VStack(spacing: 12) {
                header
                DropZoneView { urls in
                    model.addURLs(urls)
                }
                JobListView()
                if model.isConverting {
                    ProgressView(value: model.overallProgress)
                        .progressViewStyle(.linear)
                }
                footer
            }
            .padding(16)
            .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)

            SettingsPanel()
                .frame(minWidth: 260, idealWidth: 280, maxWidth: 340)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Image Converter")
                    .font(.title2.weight(.semibold))
                Text(model.statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Button {
                openWindow(id: ImageConverterHelp.windowID)
            } label: {
                Label("Help", systemImage: "questionmark.circle")
            }
            .help("Open Image Converter Help")

            Button {
                model.openFilePanel()
            } label: {
                Label("Add Files", systemImage: "plus")
            }
            .disabled(model.isConverting)
        }
    }

    private var footer: some View {
        HStack {
            Button("Clear Finished") {
                model.clearFinished()
            }
            .disabled(model.isConverting || model.jobs.isEmpty)

            Button("Clear All") {
                model.removeAll()
            }
            .disabled(model.isConverting || model.jobs.isEmpty)

            if model.lastArchiveFolder != nil {
                Button {
                    model.revealLastArchiveFolder()
                } label: {
                    Label("Show Archive", systemImage: "folder")
                }
                .help("Open the folder of original (pre-conversion) files")
            }

            Spacer()

            if model.isConverting {
                Button(role: .cancel) {
                    model.cancelConversion()
                } label: {
                    Label("Cancel", systemImage: "stop.fill")
                }
                .keyboardShortcut(".", modifiers: .command)
            }

            Button {
                model.startConversion()
            } label: {
                Label(
                    model.isConverting ? "Converting…" : "Convert",
                    systemImage: "arrow.triangle.2.circlepath"
                )
                .frame(minWidth: 110)
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.isConverting || model.jobs.isEmpty)
            .keyboardShortcut(.return, modifiers: .command)
            .help("Convert images and archive the originals into a dated folder")
        }
    }
}
