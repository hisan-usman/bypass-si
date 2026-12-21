import AppKit

enum AssistantWindowMode: String, CaseIterable, Identifiable {
    case utilityPanel = "Utility panel (experimental)"
    case standard = "Standard window (baseline)"
    var id: String { rawValue }
}

/// A normal AppKit utility panel: may accept keyboard input without activating
/// the owning app. It remains subject to macOS and other software's restrictions.
final class AssistantPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor enum AssistantWindowFactory {
    static func make(mode: AssistantWindowMode, floating: Bool, exclusion: Bool) -> NSWindow {
        let rectangle = NSRect(x: 0, y: 0, width: 660, height: 780)
        let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
        let window: NSWindow
        switch mode {
        case .standard:
            window = NSWindow(contentRect: rectangle, styleMask: style, backing: .buffered, defer: false)
        case .utilityPanel:
            let panel = AssistantPanel(contentRect: rectangle, styleMask: style.union(.nonactivatingPanel), backing: .buffered, defer: false)
            panel.isFloatingPanel = true
            panel.hidesOnDeactivate = false
            panel.becomesKeyOnlyIfNeeded = false
            window = panel
        }
        window.isReleasedWhenClosed = false
        window.title = "Bypass — local AI assistant"
        window.level = floating ? .floating : .normal
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.sharingType = exclusion ? .none : .readOnly
        return window
    }
}
