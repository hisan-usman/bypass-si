import AppKit
import SwiftUI

@MainActor final class LabState: ObservableObject {
    @Published var token = ""
    @Published var provider: ModelProvider = .local
    @Published var model = "qwen3.5:4b"
    @Published var demo = true
    @Published var prompt = ""
    @Published var messages: [ChatMessage] = []
    @Published var busy = false
    @Published var status = "Ready"
    private var generation: Task<Void, Never>?
    @Published var listening = false
    @Published var audioStarting = false
    @Published var transcript = ""
    @Published var autoSubmit = false
    private let audio = AudioTranscriber()
    private var debounce: Task<Void, Never>?
    private var lastSubmittedTranscript = ""
    private var audioSession = UUID()

    func send(_ input: String? = nil) {
        let question = (input ?? prompt).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !busy else { return }
        prompt = ""
        busy = true
        messages.append(.init(role: "user", content: question))
        let history = messages
        let reply = ChatMessage(role: "assistant", content: "")
        messages.append(reply)
        status = "Generating…"
        generation = Task {
            defer { busy = false }
            do {
                if demo {
                    messages[messages.count-1].content = "Demo reply. Configure a local or Hugging Face model for real inference."
                } else {
                    try await ChatClient.stream(provider: provider, token: token, model: model, messages: history) { value in
                        if let index = self.messages.firstIndex(where: { $0.id == reply.id }) { self.messages[index].content += value }
                    }
                }
                status = "Completed"
            } catch { status = error.localizedDescription }
        }
    }
    func cancel() { generation?.cancel() }
    func toggleAudio() async {
        guard !audioStarting else { return }
        if listening { await stopAudio(); return }
        audioStarting = true
        transcript = ""
        lastSubmittedTranscript = ""
        let session = UUID()
        audioSession = session
        audio.onText = { [weak self] text, final in
            Task { @MainActor in
                guard let self, self.audioSession == session else { return }
                self.transcript = text
                self.debounce?.cancel()
                if self.autoSubmit && final && !self.busy && text != self.lastSubmittedTranscript && !text.isEmpty {
                    self.lastSubmittedTranscript = text
                    self.send(text)
                } else if self.autoSubmit && !final {
                    self.debounce = Task {
                        do { try await Task.sleep(nanoseconds: 2_000_000_000) }
                        catch { return }
                        guard self.listening, self.autoSubmit, !self.busy,
                              text != self.lastSubmittedTranscript, !text.isEmpty else { return }
                        self.lastSubmittedTranscript = text
                        self.send(text)
                    }
                }
                if final {
                    self.status = "Transcription segment finished. Restart audio for the next segment."
                    await self.stopAudio()
                }
            }
        }
        audio.onError = { [weak self] message in
            Task { @MainActor in
                guard let self, self.audioSession == session else { return }
                self.status = "Audio: \(message)"
                await self.stopAudio()
            }
        }
        do {
            try await audio.start()
            listening = true
            status = "Listening to system audio · on-device English transcription"
        } catch { status = "Audio: \(error.localizedDescription)" }
        audioStarting = false
    }

    private func stopAudio() async {
        audioSession = UUID()
        listening = false
        debounce?.cancel()
        await audio.stop()
    }

    func cancelDebounce() { debounce?.cancel() }

}

struct LabView: View {
    @ObservedObject var state: LabState
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Research Overlay").font(.title2.bold())
            TabView {
                assistant.tabItem { Label("Assistant", systemImage: "bubble.left") }
                settings.tabItem { Label("Model", systemImage: "slider.horizontal.3") }
            }
            Text(state.status).font(.caption).textSelection(.enabled)
        }.padding(18).frame(minWidth: 560, minHeight: 640)
    }
    private var assistant: some View {
        VStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(state.messages) { message in
                        VStack(alignment: .leading) {
                            Text(message.role.uppercased()).font(.caption)
                            Text(message.content).textSelection(.enabled)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            TextEditor(text: $state.prompt).frame(height: 80)
            HStack {
                Button("Send question") { state.send() }.keyboardShortcut(.return, modifiers: .command).disabled(state.busy)
                Button("Stop response") { state.cancel() }.disabled(!state.busy)
            }
            Divider()
            audioControls
        }.padding(10)
    }
    private var audioControls: some View {
        VStack(alignment: .leading) {
            Button(state.listening ? "Stop audio" : "Start system audio") { Task { await state.toggleAudio() } }.disabled(state.audioStarting)
            Toggle("Auto-submit after pause", isOn: $state.autoSubmit).onChange(of: state.autoSubmit) { _, value in if !value { state.cancelDebounce() } }
            Text(state.transcript.isEmpty ? "Transcript will appear here." : state.transcript).textSelection(.enabled).frame(maxHeight: 80)
            Button("Use transcript as question") { state.prompt = state.transcript }
            Text("Captures all system audio; English recognition stays on this Mac. Submitted text uses the selected provider.").font(.caption)
        }
    }

    private var settings: some View {
        Form {
            Toggle("Demo mode", isOn: $state.demo)
            Picker("Provider", selection: $state.provider) {
                ForEach(ModelProvider.allCases) { Text($0.rawValue).tag($0) }
            }
            TextField("Model ID", text: $state.model)
            SecureField("Hugging Face token", text: $state.token)
            Text("Local inference uses Ollama at 127.0.0.1:11434. Credentials and conversation stay in memory until quit.")
        }.padding(12)
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let state = LabState()
    var window: NSWindow?
    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let item = NSMenuItem()
        menu.addItem(item)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Research Overlay", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.submenu = appMenu
        let edit = NSMenuItem()
        menu.addItem(edit)
        let editMenu = NSMenu(title: "Edit")
        for (title, action, key) in [("Cut","cut:","x"),("Copy","copy:","c"),("Paste","paste:","v"),("Select All","selectAll:","a")] {
            editMenu.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        edit.submenu = editMenu
        NSApp.mainMenu = menu
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 660, height: 780), styleMask: [.titled,.closable,.miniaturizable,.resizable], backing: .buffered, defer: false)
        window.title = "Research Overlay"
        window.contentView = NSHostingView(rootView: LabView(state: state))
        window.center()
        window.makeKeyAndOrderFront(nil)
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main struct ResearchOverlayApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}
