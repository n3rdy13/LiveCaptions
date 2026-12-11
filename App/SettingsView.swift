import SwiftUI
import Speech

struct SettingsView: View {
    @AppStorage(SettingsKey.textSize) private var textSize = 60.0
    @AppStorage(SettingsKey.textColor) private var textColor = "white"
    @AppStorage(SettingsKey.locale) private var localeID = "en-US"
    @EnvironmentObject private var engine: CaptionEngine

    var body: some View {
        Form {
            Section("Captions") {
                VStack(alignment: .leading) {
                    Text("Text size")
                    Slider(value: $textSize, in: 40...90, step: 2) {
                        Text("Text size")
                    } minimumValueLabel: {
                        Image(systemName: "textformat.size.smaller")
                    } maximumValueLabel: {
                        Image(systemName: "textformat.size.larger")
                    }
                    Text("Bigger text shows fewer lines in the floating window.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Picker("Text color", selection: $textColor) {
                    Text("White").tag("white")
                    Text("Yellow").tag("yellow")
                    Text("Green").tag("green")
                }
            }

            Section {
                Picker("Language", selection: $localeID) {
                    ForEach(LanguageList.all) { item in
                        Text(item.title).tag(item.id)
                    }
                }
                .pickerStyle(.navigationLink)
                .disabled(engine.isRunning)
            } header: {
                Text("Language")
            } footer: {
                Text("Languages marked on-device are captioned on your iPhone for free, even offline. Others use Apple's servers.")
            }

            Section("Help") {
                NavigationLink("Activity log") { LogView() }
            }

            Section {
                Text("Live Captions \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""))")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Settings")
    }
}

struct LanguageItem: Identifiable {
    let id: String
    let title: String
}

enum LanguageList {
    static let all: [LanguageItem] = {
        SFSpeechRecognizer.supportedLocales()
            .map { locale -> LanguageItem in
                let id = locale.identifier
                let name = Locale.current.localizedString(forIdentifier: id) ?? id
                let onDevice = SFSpeechRecognizer(locale: locale)?.supportsOnDeviceRecognition ?? false
                return LanguageItem(id: id, title: onDevice ? "\(name) (on-device)" : name)
            }
            .sorted { $0.title < $1.title }
    }()
}

struct LogView: View {
    @State private var text = ""

    var body: some View {
        ScrollView {
            Text(text.isEmpty ? "Nothing logged yet." : text)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle("Activity log")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                ShareLink(item: text) { Image(systemName: "square.and.arrow.up") }
                Button("Clear") {
                    SharedLog.clear()
                    text = ""
                }
            }
        }
        .onAppear { text = SharedLog.read() }
        .refreshable { text = SharedLog.read() }
    }
}
