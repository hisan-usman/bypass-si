import AppKit

/// Metadata-only diagnostics: never logs questions, answers, audio, or credentials.
@MainActor enum DiagnosticLog {
    static var url: URL {
        let project = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: project.appendingPathComponent(".local-model").path) {
            return project.appendingPathComponent(".local-model/logs/assistant-events.jsonl")
        }
        return FileManager.default.temporaryDirectory.appendingPathComponent("research-overlay-events.jsonl")
    }

    static func record(_ event: String, fields: [String: Any] = [:]) {
        var record = fields
        record["event"] = event
        record["pid"] = ProcessInfo.processInfo.processIdentifier
        record["app_version"] = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development"
        record["timestamp"] = ISO8601DateFormatter().string(from: Date())
        do {
            let destination = url
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let attributes = try? FileManager.default.attributesOfItem(atPath: destination.path),
               let size = attributes[.size] as? NSNumber, size.intValue > 1_000_000 {
                let previous = destination.appendingPathExtension("previous")
                if FileManager.default.fileExists(atPath: previous.path) { try FileManager.default.removeItem(at: previous) }
                try FileManager.default.moveItem(at: destination, to: previous)
            }
            if !FileManager.default.fileExists(atPath: destination.path) {
                FileManager.default.createFile(atPath: destination.path, contents: nil)
            }
            var data = try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])
            data.append(0x0A)
            let handle = try FileHandle(forWritingTo: destination)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
        } catch { /* Logging failure must not interrupt the assistant. */ }
    }
}
