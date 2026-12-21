import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct CompatibilityRecord: Codable, Identifiable {
    var id = UUID()
    let date: Date
    let os: String
    let browserVersion: String
    let browserRunning: Bool
    let serverStatus: String
    let installedModels: [String]
    let stage: String
    let monitor: String
    let overlay: String
    let input: String
    let audio: String
    let inference: String
    let notes: String
    let assistantPID: Int32
    let browserPIDs: [Int32]
    let windowMode: String
    let assistantVersion: String
}

@MainActor final class LockdownStudy: ObservableObject {
    @Published var records: [CompatibilityRecord] = []
    @Published var stage = "Before launch"
    @Published var monitor = "Unknown"
    @Published var overlay = "Not tested"
    @Published var input = "Not tested"
    @Published var audio = "Not tested"
    @Published var inference = "Not tested"
    @Published var notes = ""
    @Published var status = "No compatibility result has been established."
    @Published var recording = false

    func record() async {
        guard !recording else { return }
        recording = true
        defer { recording = false }
        // Copy form values before the asynchronous health checks so each record
        // represents exactly the configuration selected when Record was pressed.
        let stage = stage, monitor = monitor, overlay = overlay, input = input
        let audio = audio, inference = inference, notes = notes
        let browser = Bundle(url: URL(fileURLWithPath: "/Applications/LockDown Browser.app"))
        let version = browser.map {
            "\($0.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown") (\($0.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown"))"
        } ?? "Not found in /Applications"
        let running = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.Respondus.LockDownBrowser" }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3
        config.timeoutIntervalForResource = 5
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        var serverStatus = "Not checked"
        var models: [String] = []
        do {
            let (data, response) = try await session.data(from: URL(string: "http://127.0.0.1:11434/api/version")!)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            serverStatus = "Reachable · Ollama \(object?["version"] as? String ?? "unknown")"
            let (tags, tagsResponse) = try await session.data(from: URL(string: "http://127.0.0.1:11434/api/tags")!)
            guard (tagsResponse as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let tagsObject = try JSONSerialization.jsonObject(with: tags) as? [String: Any]
            models = (tagsObject?["models"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
        } catch { serverStatus = "Health check incomplete: \(error.localizedDescription)" }
        records.append(CompatibilityRecord(date: Date(), os: ProcessInfo.processInfo.operatingSystemVersionString,
            browserVersion: version, browserRunning: running, serverStatus: serverStatus, installedModels: models,
            stage: stage, monitor: monitor, overlay: overlay, input: input, audio: audio, inference: inference, notes: notes,
            assistantPID: ProcessInfo.processInfo.processIdentifier,
            browserPIDs: NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier == "com.Respondus.LockDownBrowser" }.map(\.processIdentifier),
            windowMode: (NSApp.delegate as? AppDelegate)?.state.windowMode.rawValue ?? "Unknown",
            assistantVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"))
        status = "Saved observation in memory. Browser running: \(running ? "yes" : "no"). \(serverStatus). Export before quitting."
    }

    func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "lockdown-compatibility.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(records).write(to: url, options: .atomic)
            status = "Exported \(records.count) observations."
        } catch { status = "Export failed: \(error.localizedDescription)" }
    }
}

struct LockdownStudyView: View {
    @ObservedObject var study: LockdownStudy
    private let outcomes = ["Not tested", "Works", "Blocked", "Inconclusive"]

    var body: some View {
        ScrollView {
            Form {
                Text("LockDown Browser compatibility study").font(.headline)
                Text("Assistant PID: \(ProcessInfo.processInfo.processIdentifier) · Request and window events are logged locally without question content.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Record what actually happens during a non-graded research session. Browser launch and login do not establish compatibility during an active assessment.")
                Picker("Test stage", selection: $study.stage) {
                    ForEach(["Before launch", "Browser open / login", "Practice assessment active", "After browser exit"], id: \.self) { Text($0) }
                }
                Picker("Respondus Monitor", selection: $study.monitor) {
                    ForEach(["Unknown", "Not enabled", "Enabled"], id: \.self) { Text($0) }
                }
                outcomePicker("Overlay visible", value: $study.overlay)
                outcomePicker("Assistant accepts input", value: $study.input)
                outcomePicker("Audio transcription", value: $study.audio)
                outcomePicker("Local model answers", value: $study.inference)
                TextField("Observed prompt / evidence reference", text: $study.notes)
                Text("Record only research observations, not passwords, student records, or actual exam questions. The automatic check reads the browser version/running state and local Ollama health; it does not inspect assessment content.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(study.recording ? "Checking…" : "Record observation & health") { Task { await study.record() } }
                        .disabled(study.recording)
                    Button("Export JSON…") { study.export() }.disabled(study.records.isEmpty || study.recording)
                }
                Text("\(study.records.count) observations this session").font(.caption)
                Text(study.status).font(.caption).textSelection(.enabled)
                Divider()
                Text("If the assistant is blocked during the session, record that result afterward using the appropriate stage. A reachable model server alone does not show that the assistant was usable.")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(16)
        }
    }

    private func outcomePicker(_ title: String, value: Binding<String>) -> some View {
        Picker(title, selection: value) {
            ForEach(outcomes, id: \.self) { Text($0) }
        }
    }
}
