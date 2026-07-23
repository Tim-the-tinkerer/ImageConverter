import SwiftUI

@main
struct ImageConverterApp: App {
    @StateObject private var model = ConverterModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 780, minHeight: 520)
        }
        .windowStyle(.automatic)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Add Files…") {
                    model.openFilePanel()
                }
                .keyboardShortcut("o", modifiers: .command)
            }
            CommandMenu("Convert") {
                Button("Start Conversion") {
                    model.startConversion()
                }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(model.isConverting || model.jobs.isEmpty)

                Button("Cancel") {
                    model.cancelConversion()
                }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(!model.isConverting)

                Divider()

                Button("Clear Queue") {
                    model.removeAll()
                }
                .disabled(model.isConverting || model.jobs.isEmpty)

                Button("Clear Finished") {
                    model.clearFinished()
                }

                Divider()

                Button("Show Archive Folder") {
                    model.revealLastArchiveFolder()
                }
                .disabled(model.lastArchiveFolder == nil)
            }
            HelpCommands()
        }

        Window("Image Converter Help", id: ImageConverterHelp.windowID) {
            HelpWindowView()
        }
        .defaultSize(width: 560, height: 680)

        Settings {
            Form {
                Section("About") {
                    LabeledContent("Version") {
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0")
                    }
                    Text("Batch-convert images with ImageIO. New files stay next to the originals; the old files move into a folder named “Converted on” plus the date and time.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Section("Help") {
                    Text("Open the full in-app guide for formats, archive folders, shortcuts, and troubleshooting.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    HelpSettingsButton()
                }
                Section("Formats") {
                    Text("Reads JPEG, PNG, HEIC, TIFF, WebP, GIF, BMP, and many RAW formats. Writes JPEG, PNG, HEIC, TIFF, WebP (via libwebp), GIF, and BMP.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .frame(width: 420, height: 340)
            .padding()
        }
    }
}

private struct HelpCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .help) {
            Button("Image Converter Help") {
                openWindow(id: ImageConverterHelp.windowID)
            }
            .keyboardShortcut("/", modifiers: [.command, .shift])
        }
    }
}

private struct HelpSettingsButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open Help…") {
            openWindow(id: ImageConverterHelp.windowID)
        }
    }
}
