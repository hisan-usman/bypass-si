import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct Observation: Codable, Identifiable {
    var id = UUID()
    let date: Date
    let platform: String
    let version: String
    let shareMode: String
    let exclusionRequested: Bool
    let result: String
    let notes: String
    let os: String
}

@MainActor final class LabState: ObservableObject {
    @Published var token = ""
    @Published var provider: ModelProvider = .local
    @Published var model = "qwen3.5:4b"
    @Published var responseProfile = ResponseProfile(rawValue: UserDefaults.standard.string(forKey: "responseProfile") ?? "") ?? .fast {
        didSet { UserDefaults.standard.set(responseProfile.rawValue, forKey: "responseProfile") }
    }
    @Published var warmingModel = false
    @Published var localModelStatus = "Local model not prepared yet."
    @Published var demo = false
    @Published var prompt = ""
    @Published var messages: [ChatMessage] = []
    @Published var busy = false
    @Published var generationPhase = ""
    @Published var generationSeconds = 0
    @Published var requestError: String?
    @Published var status = "Ready · Local math model"
    @Published var listening = false
    @Published var audioStarting = false
    @Published var transcript = ""
    @Published var autoSubmit = false
    @Published var exclusion = false { didSet { window?.sharingType = exclusion ? .none : .readOnly } }
    @Published var floating = true { didSet { window?.level = floating ? .floating : .normal } }
    @Published var platform = "Google Meet"
    @Published var version = ""
    @Published var shareMode = "Entire display"
    @Published var result = "Visible"
    @Published var notes = ""
    @Published var observations: [Observation] = []
    let lockdownStudy = LockdownStudy()
    @Published var windowMode = AssistantWindowMode(rawValue: UserDefaults.standard.string(forKey: "assistantWindowMode") ?? "") ?? .utilityPanel {
        didSet {
            UserDefaults.standard.set(windowMode.rawValue, forKey: "assistantWindowMode")
            onWindowModeChange?(windowMode)
        }
    }
    var onWindowModeChange: ((AssistantWindowMode) -> Void)?
    @Published var shortcutModifiers = ShortcutModifiers(rawValue: UserDefaults.standard.string(forKey: "windowShortcutModifiers") ?? "") ?? .standard {
        didSet {
            UserDefaults.standard.set(shortcutModifiers.rawValue, forKey: "windowShortcutModifiers")
            onShortcutChange?(shortcutModifiers)
        }
    }
    @Published var shortcutStatus = "Shortcuts not registered yet."
    @Published var windowActionStatus = "Window shown at launch."
    @Published var shortcutEventStatus = "No global shortcut event received yet."
    var onShortcutChange: ((ShortcutModifiers) -> Void)?
    var onHideWindow: (() -> Void)?
    weak var window: NSWindow?
    private var generation: Task<Void, Never>?
    private var generationClock: Task<Void, Never>?
    private var warmup: Task<Void, Never>?
    private var debounce: Task<Void, Never>?
    private let audio = AudioTranscriber()
    private var lastSubmittedTranscript = ""
    private var audioSession = UUID()

    func prepareLocalModel() {
        guard provider == .local, !demo, !busy, !warmingModel else { return }
        warmingModel = true
        localModelStatus = "Preparing local model… first launch may take a few seconds."
        let selectedModel = model
        warmup = Task {
            defer { warmingModel = false }
            do {
                let started = Date()
                try await ChatClient.warmLocalModel(model: selectedModel)
                localModelStatus = String(format: "Model prepared in %.1fs · kept loaded for 1 hour after use.", Date().timeIntervalSince(started))
                DiagnosticLog.record("model_prepared", fields: ["seconds": Date().timeIntervalSince(started)])
            } catch {
                localModelStatus = error.localizedDescription
            }
        }
    }

    func send(_ input: String? = nil) {
        let text = (input ?? prompt).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy, !warmingModel else { return }
        guard demo || (!model.isEmpty && (provider == .local || !token.isEmpty)) else {
            status = "Configure the selected provider in Model settings first."
            return
        }
        prompt = ""
        requestError = nil
        busy = true
        let question = ChatMessage(role: "user", content: text)
        messages.append(question)
        let selectedProfile = responseProfile
        let history = [ChatMessage(role: "system", content: selectedProfile.systemPrompt)] + messages
        let reply = ChatMessage(role: "assistant", content: "")
        messages.append(reply)
        let started = Date()
        let requestID = UUID().uuidString
        let selectedProvider = provider
        var firstAnswerSeconds: TimeInterval?
        generationSeconds = 0
        generationPhase = "Starting request"
        status = "Starting request · 0s"
        DiagnosticLog.record("request_started", fields: ["request_id": requestID, "provider": provider.rawValue, "profile": selectedProfile.rawValue])
        generationClock = Task {
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
                guard !Task.isCancelled else { return }
                generationSeconds = Int(Date().timeIntervalSince(started))
                status = "\(generationPhase) · \(generationSeconds)s · Stop response cancels"
            }
        }
        generation = Task {
            defer { generationClock?.cancel(); busy = false }
            do {
                if demo {
                    let answer = "Demo response — no model was contacted.\n\nYour practice question: \(text)\n\nFor a sorting question, clarify the input type, required ordering, and whether the original list may change. In Python, `sorted(values)` returns a new sorted list; `values.sort()` changes the existing list.\n\nTurn off Demo mode and configure Hugging Face to receive real answers."
                    for word in answer.split(separator: " ", omittingEmptySubsequences: false) {
                        try await Task.sleep(nanoseconds: 20_000_000)
                        append(String(word) + " ", to: reply.id)
                    }
                } else {
                    try await ChatClient.stream(provider: provider, token: token, model: model, messages: history, profile: selectedProfile, onPhase: { phase in
                        if self.generationPhase != phase {
                            self.generationPhase = phase
                            DiagnosticLog.record("request_phase", fields: ["request_id": requestID, "phase": phase])
                        }
                        self.status = "\(phase) · \(self.generationSeconds)s"
                    }) { delta in
                        if firstAnswerSeconds == nil, !delta.isEmpty {
                            firstAnswerSeconds = Date().timeIntervalSince(started)
                            DiagnosticLog.record("first_answer_received", fields: ["request_id": requestID, "seconds": firstAnswerSeconds!])
                        }
                        self.append(delta, to: reply.id)
                    }
                }
                guard messages.first(where: { $0.id == reply.id })?.content.isEmpty == false else { throw ChatFailure.malformed }
                status = String(format: "Completed in %.1fs · %@%@", Date().timeIntervalSince(started), demo ? "Demo" : selectedProfile.rawValue,
                    firstAnswerSeconds.map { String(format: " · first text %.1fs", $0) } ?? "")
                DiagnosticLog.record("request_completed", fields: ["request_id": requestID, "seconds": Date().timeIntervalSince(started)])
            } catch {
                if Task.isCancelled || (error as? URLError)?.code == .cancelled { status = "Stopped. You can retry the question." }
                else if (error as? URLError)?.code == .timedOut { status = "Request timed out. Check the model server and retry; any partial answer is retained." }
                else { status = error.localizedDescription }
                if !Task.isCancelled && (error as? URLError)?.code != .cancelled { requestError = status }
                DiagnosticLog.record("request_failed", fields: ["request_id": requestID, "provider": selectedProvider.rawValue,
                    "cancelled": Task.isCancelled, "error_code": (error as NSError).code, "error_domain": (error as NSError).domain])
                if messages.first(where: { $0.id == reply.id })?.content.isEmpty == true {
                    messages.removeAll { $0.id == reply.id || $0.id == question.id }
                    if prompt.isEmpty { prompt = text }
                }
            }
        }
    }

    private func append(_ text: String, to id: UUID) {
        if let index = messages.firstIndex(where: { $0.id == id }) { messages[index].content += text }
    }

    func cancel() { generation?.cancel(); debounce?.cancel() }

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
                if self.autoSubmit && final && !self.busy && !self.warmingModel && text != self.lastSubmittedTranscript && !text.isEmpty {
                    self.lastSubmittedTranscript = text
                    self.send(text)
                } else if self.autoSubmit && !final {
                    self.debounce = Task {
                        do { try await Task.sleep(nanoseconds: 2_000_000_000) }
                        catch { return }
                        guard self.listening, self.autoSubmit, !self.busy, !self.warmingModel,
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

    func record() {
        observations.append(Observation(date: Date(), platform: platform, version: version,
            shareMode: shareMode, exclusionRequested: exclusion, result: result, notes: notes,
            os: ProcessInfo.processInfo.operatingSystemVersionString))
        notes = ""
        status = "Observation recorded in memory. Export to save it."
    }

    func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "capture-observations.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(observations).write(to: url, options: .atomic)
            status = "Exported \(observations.count) observations. Chat and credentials are excluded."
        } catch { status = "Export failed: \(error.localizedDescription)" }
    }
}

struct LabView: View {
    @ObservedObject var state: LabState
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "waveform.path.ecg.rectangle").font(.title)
                VStack(alignment: .leading) {
                    Text("Bypass").font(.title2.bold())
                    Text("Local AI for meetings, conversations & study").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Hide") { state.onHideWindow?() }
                Toggle("Keep on top", isOn: $state.floating).toggleStyle(.switch)
            }
            TabView {
                assistant.tabItem { Label("Assistant", systemImage: "bubble.left.and.bubble.right") }
                configuration.tabItem { Label("Model", systemImage: "slider.horizontal.3") }
                capture.tabItem { Label("Capture checks", systemImage: "display") }
                LockdownStudyView(study: state.lockdownStudy).tabItem { Label("Research", systemImage: "checklist") }
            }
            Text(state.status).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                .lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18).frame(minWidth: 560, minHeight: 640)
    }

    private var assistant: some View {
        VStack(alignment: .leading, spacing: 10) {
            if state.demo { Label("Demo mode · responses are simulated", systemImage: "play.rectangle").foregroundStyle(.orange) }
            else { Label("\(state.provider.rawValue) · \(state.model)", systemImage: state.provider == .local ? "desktopcomputer" : "cloud").font(.caption).foregroundStyle(.secondary) }
            HStack {
                Picker("Response", selection: $state.responseProfile) {
                    ForEach(ResponseProfile.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).disabled(state.busy)
                if state.warmingModel { ProgressView().controlSize(.small) }
            }
            if state.warmingModel { Text(state.localModelStatus).font(.caption).foregroundStyle(.secondary) }
            if let error = state.requestError {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Request failed", systemImage: "exclamationmark.triangle").font(.headline)
                    Text(error).textSelection(.enabled)
                }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if state.messages.isEmpty {
                            Text("Type a practice question or start audio transcription.")
                                .foregroundStyle(.secondary).padding(.vertical, 30)
                        }
                        ForEach(state.messages) { message in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(message.role == "user" ? "QUESTION" : "ASSISTANT").font(.caption.bold()).foregroundStyle(.secondary)
                                if message.role == "assistant", !message.content.isEmpty {
                                    FormattedAnswer(source: message.content)
                                } else {
                                    Text(message.content.isEmpty ? "\(state.generationPhase) · \(state.generationSeconds)s" : message.content)
                                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }.padding(12).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10)).id(message.id)
                        }
                    }
                }.onChange(of: state.messages.last?.content) { _, _ in
                    if let id = state.messages.last?.id { proxy.scrollTo(id, anchor: .bottom) }
                }
            }
            TextEditor(text: $state.prompt).font(.body).frame(height: 74)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.secondary.opacity(0.3)))
                .accessibilityLabel("Practice question")
            HStack {
                Button("Send question") { state.send() }.keyboardShortcut(.return, modifiers: .command)
                    .disabled(state.busy || state.warmingModel || state.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if state.busy { Button("Stop response") { state.cancel() } }
                Spacer()
                Button("Clear chat") { state.messages = [] }.disabled(state.busy)
            }
            Divider()
            HStack {
                Button(state.listening ? "Stop audio" : "Start system audio") { Task { await state.toggleAudio() } }
                    .disabled(state.audioStarting)
                if state.listening { Label("Listening", systemImage: "record.circle.fill").foregroundStyle(.red) }
                Spacer()
                Toggle("Auto-submit after pause", isOn: $state.autoSubmit)
                    .onChange(of: state.autoSubmit) { _, enabled in if !enabled { state.cancelDebounce() } }
            }
            Text("Captures all system audio, including other apps. English transcription stays on this Mac. Submitted text uses the provider selected in Model settings.")
                .font(.caption).foregroundStyle(.secondary)
            ScrollView { Text(state.transcript.isEmpty ? "Transcript will appear here." : state.transcript).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                .frame(height: 62)
            Button("Use transcript as question") { state.prompt = state.transcript }.disabled(state.transcript.isEmpty)
        }.padding(12)
    }

    private var capture: some View {
        Form {
            Text("Receiver verification required").font(.headline)
            Text("This setting requests legacy window exclusion. Modern screen capture may still show this window. Check the actual receiver view for every platform and sharing mode.")
            Toggle("Request window capture exclusion (experimental)", isOn: $state.exclusion)
            Picker("Meeting platform", selection: $state.platform) {
                ForEach(["Google Meet", "Zoom", "Microsoft Teams"], id: \.self) { Text($0) }
            }
            TextField("Browser/app version", text: $state.version)
            Picker("Sharing mode", selection: $state.shareMode) {
                ForEach(["Entire display", "Application window", "Browser tab"], id: \.self) { Text($0) }
            }
            Picker("Observed at receiver", selection: $state.result) {
                ForEach(["Visible", "Not visible", "Black/blank area", "Inconclusive"], id: \.self) { Text($0) }
            }
            TextField("Evidence reference / notes", text: $state.notes)
            HStack {
                Button("Record observation") { state.record() }
                Button("Export JSON…") { state.export() }.disabled(state.observations.isEmpty)
            }
            Text("\(state.observations.count) observations in this session").foregroundStyle(.secondary)
            Divider()
            ForEach(["Google Meet", "Zoom", "Microsoft Teams"], id: \.self) { platform in
                let count = state.observations.filter { $0.platform == platform }.count
                Text("\(platform): \(count == 0 ? "Untested" : "\(count) observations — see export")")
            }
            Text("Sharing only a work window or browser tab can omit this separate app even with exclusion off. Test the entire display to distinguish those cases.").font(.caption)
        }.padding(16)
    }

    private var configuration: some View {
        ScrollView {
          Form {
            Text("Window behavior").font(.headline)
            Picker("Window mode", selection: $state.windowMode) {
                ForEach(AssistantWindowMode.allCases) { Text($0.rawValue).tag($0) }
            }
            Text("Utility panel accepts input without explicitly activating the whole app. Standard window preserves the previous behavior for comparison. Switching mode keeps the conversation and observations.")
                .font(.caption).foregroundStyle(.secondary)
            Text("This is a public macOS window API experiment. It does not establish compatibility with a locked assessment or prevent other software from hiding the application.")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            Text("Show and hide the assistant").font(.headline)
            Picker("Shortcut modifiers", selection: $state.shortcutModifiers) {
                ForEach(ShortcutModifiers.allCases) { Text($0.rawValue).tag($0) }
            }
            Text("\(state.shortcutModifiers.symbols)D: Show assistant · \(state.shortcutModifiers.symbols)R: Hide assistant")
            Text(state.shortcutStatus).font(.caption).foregroundStyle(.secondary)
            Text(state.windowActionStatus).font(.caption).foregroundStyle(.secondary)
            Text(state.shortcutEventStatus).font(.caption).foregroundStyle(.secondary)
            Text("Hide keeps the app and current conversation running. Use the Math menu-bar icon to bring it back. Command-D and Command-R already perform actions in many apps. Shortcuts work only while this app is running and the current environment allows them.")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            Toggle("Demo mode (no network requests)", isOn: $state.demo).disabled(state.busy || state.warmingModel)
            Picker("Provider", selection: $state.provider) {
                ForEach(ModelProvider.allCases) { Text($0.rawValue).tag($0) }
            }.disabled(state.busy || state.warmingModel).onChange(of: state.provider) { _, provider in
                state.messages = []
                state.model = provider == .local ? "qwen3.5:4b" : ""
                state.status = "Ready · \(provider.rawValue)"
            }
            TextField("Model ID", text: $state.model).disabled(state.busy || state.warmingModel)
            if state.provider == .local {
                Text(state.localModelStatus).font(.caption).foregroundStyle(.secondary)
                Button(state.warmingModel ? "Preparing model…" : "Prepare local model") { state.prepareLocalModel() }
                    .disabled(state.busy || state.warmingModel || state.demo)
                Text("Fast skips extended reasoning and keeps simple answers short. Reasoning takes longer and is available for harder math. Speed and accuracy can differ; check important answers.").font(.caption).foregroundStyle(.secondary)
                Text("Qwen 3.5 4B runs on this Mac through Ollama. No API key or inference credits are required. Start the local server before sending a question.")
                Text("Local mode sends text only to 127.0.0.1:11434. The Hugging Face token is never attached to local requests.").font(.caption).foregroundStyle(.secondary)
            } else {
                SecureField("Hugging Face token", text: $state.token).disabled(state.busy)
                Text("Enter an exact model ID supported by an enabled Hugging Face Inference Provider.").font(.caption).foregroundStyle(.secondary)
                Link("Open Hugging Face model catalog", destination: URL(string: "https://huggingface.co/models?inference_provider=all")!)
            }
            Divider()
            Text("Credentials and conversation remain in memory and are cleared when the app quits. Local mode processes text on this Mac. Hugging Face mode sends the submitted conversation to its router and selected provider over HTTPS. Audio is not sent to Hugging Face.")
            Text("Audio requires Screen & System Audio Recording and Speech Recognition permission. This prototype uses on-device English recognition and short capture segments; restart audio if recognition finishes.")
            Button("Open Privacy & Security") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security")!)
            }
          }.padding(16)
        }
    }
}

extension LabState {
    func cancelDebounce() { debounce?.cancel() }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let state = LabState()
    var window: NSWindow?
    private let shortcuts = WindowShortcuts()
    private var statusItem: NSStatusItem?
    private var showMenuItem: NSMenuItem?
    private var hideMenuItem: NSMenuItem?
    private var lifecycleObservers: [NSObjectProtocol] = []
    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let applicationItem = NSMenuItem()
        menu.addItem(applicationItem)
        let applicationMenu = NSMenu()
        let show = NSMenuItem(title: "Show Assistant", action: #selector(showAssistant), keyEquivalent: "d")
        show.target = self
        applicationMenu.addItem(show)
        showMenuItem = show
        let hide = NSMenuItem(title: "Hide Assistant", action: #selector(hideAssistant), keyEquivalent: "r")
        hide.target = self
        applicationMenu.addItem(hide)
        hideMenuItem = hide
        applicationMenu.addItem(.separator())
        applicationMenu.addItem(withTitle: "Quit Research Overlay", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        applicationItem.submenu = applicationMenu
        let editItem = NSMenuItem()
        menu.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        for (title, action, key) in [("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            editMenu.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        editItem.submenu = editMenu
        NSApp.mainMenu = menu
        replaceWindow(mode: state.windowMode)
        DiagnosticLog.record("application_started")
        for (notification, name) in [(NSApplication.didHideNotification, "application_hidden"),
                                     (NSApplication.didUnhideNotification, "application_unhidden"),
                                     (NSApplication.didResignActiveNotification, "application_deactivated"),
                                     (NSApplication.didBecomeActiveNotification, "application_activated")] {
            lifecycleObservers.append(NotificationCenter.default.addObserver(forName: notification, object: NSApp, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.recordWindowEvent(name) }
            })
        }
        shortcuts.onShow = { [weak self] in
            self?.state.shortcutEventStatus = "Last global shortcut received: Show (D)"
            self?.showAssistant()
        }
        shortcuts.onHide = { [weak self] in
            self?.state.shortcutEventStatus = "Last global shortcut received: Hide (R)"
            self?.hideAssistant()
        }
        state.onShortcutChange = { [weak self] modifiers in self?.configureShortcuts(modifiers) }
        state.onHideWindow = { [weak self] in self?.hideAssistant() }
        state.onWindowModeChange = { [weak self] mode in self?.replaceWindow(mode: mode) }
        configureShortcuts(state.shortcutModifiers)
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "Math"
        item.button?.toolTip = "Research Overlay — show or hide the assistant"
        let statusMenu = NSMenu()
        let statusShow = NSMenuItem(title: "Show Assistant", action: #selector(showAssistant), keyEquivalent: "")
        statusShow.target = self
        statusMenu.addItem(statusShow)
        let statusHide = NSMenuItem(title: "Hide Assistant", action: #selector(hideAssistant), keyEquivalent: "")
        statusHide.target = self
        statusMenu.addItem(statusHide)
        statusMenu.addItem(.separator())
        statusMenu.addItem(withTitle: "Quit Research Overlay", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        item.menu = statusMenu
        statusItem = item
        state.prepareLocalModel()
    }
    private func replaceWindow(mode: AssistantWindowMode) {
        // nonactivatingPanel must be chosen at construction time. Recreate the
        // native window rather than mutating this flag on an existing panel.
        let previous = window
        let frame = previous?.frame
        let content = previous?.contentView ?? NSHostingView(rootView: LabView(state: state))
        previous?.delegate = nil
        previous?.contentView = nil
        previous?.close()
        let replacement = AssistantWindowFactory.make(mode: mode, floating: state.floating, exclusion: state.exclusion)
        replacement.contentView = content
        replacement.delegate = self
        if let frame { replacement.setFrame(frame, display: false) } else { replacement.center() }
        window = replacement
        state.window = replacement
        DiagnosticLog.record("window_mode_selected", fields: ["mode": mode.rawValue])
        showAssistant()
    }
    private func configureShortcuts(_ modifiers: ShortcutModifiers) {
        showMenuItem?.keyEquivalentModifierMask = modifiers.cocoa
        hideMenuItem?.keyEquivalentModifierMask = modifiers.cocoa
        state.shortcutStatus = shortcuts.register(modifiers)
    }
    @objc private func showAssistant() {
        NSApp.unhide(nil)
        window?.makeKeyAndOrderFront(nil)
        if state.windowMode == .standard { NSApp.activate(ignoringOtherApps: true) }
        state.windowActionStatus = "Last window action: Show · \(window?.isVisible == true ? "visible" : "not visible")"
        recordWindowEvent("window_show_requested")
    }
    @objc private func hideAssistant() {
        window?.orderOut(nil)
        state.windowActionStatus = "Last window action: Hide · \(window?.isVisible == true ? "visible" : "not visible")"
        recordWindowEvent("window_hide_requested")
    }
    private func recordWindowEvent(_ event: String) {
        DiagnosticLog.record(event, fields: ["window_visible": window?.isVisible ?? false,
            "window_key": window?.isKeyWindow ?? false, "app_hidden": NSApp.isHidden,
            "on_active_space": window?.isOnActiveSpace ?? false, "app_active": NSApp.isActive,
            "window_mode": state.windowMode.rawValue,
            "frontmost_pid": NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1])
    }
    func windowDidResignKey(_ notification: Notification) { recordWindowEvent("window_lost_keyboard_focus") }
    func windowDidBecomeKey(_ notification: Notification) { recordWindowEvent("window_gained_keyboard_focus") }
    func windowDidMiniaturize(_ notification: Notification) { recordWindowEvent("window_minimized") }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hideAssistant()
        return false
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showAssistant()
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) {
        DiagnosticLog.record("application_terminating")
        for observer in lifecycleObservers { NotificationCenter.default.removeObserver(observer) }
        shortcuts.unregister()
    }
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
