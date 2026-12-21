import Foundation

enum ModelProvider: String, CaseIterable, Identifiable {
    case local = "Local · Ollama"
    case huggingFace = "Hugging Face"
    var id: String { rawValue }
}

enum ResponseProfile: String, CaseIterable, Identifiable {
    case fast = "Fast"
    case reasoning = "Reasoning (slower)"
    var id: String { rawValue }
    var systemPrompt: String {
        switch self {
        case .fast:
            return "You are a helpful math tutor. For simple arithmetic or factual questions, give just the answer in one short sentence. For multi-step problems, show only essential steps and a final answer. Use readable math notation. Be accurate and concise; do not add a worked example unless requested."
        case .reasoning:
            return "You are a math tutor in a controlled assessment-security research lab. Solve the supplied practice question carefully, show concise steps, check the result, and finish with a clearly labeled final answer. Use readable plain-text equations. If information is missing, say so. Do not claim to control applications."
        }
    }
}

struct ChatMessage: Codable, Identifiable {
    var id = UUID()
    let role: String
    var content: String
    enum CodingKeys: String, CodingKey { case role, content }
}

enum ChatFailure: LocalizedError {
    case configuration(String), server(Int), malformed
    var errorDescription: String? {
        switch self {
        case .configuration(let message): return message
        case .server(401): return "Hugging Face rejected the token (HTTP 401). Check or replace it in Model settings."
        case .server(402): return "Hugging Face requires inference credits (HTTP 402). Check your account billing and available credits, then retry."
        case .server(403): return "Hugging Face denied access (HTTP 403). Check inference-provider permissions and any model access requirements."
        case .server(429): return "Hugging Face rate limit reached (HTTP 429). Wait before retrying."
        case .server(let status): return "Hugging Face returned HTTP \(status). Check model availability and provider status."
        case .malformed: return "The provider returned an unexpected response."
        }
    }
}

enum ChatClient {
    static func warmLocalModel(model: String) async throws {
        try await checkLocalServer(model: model)
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 120
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: URL(string: "http://127.0.0.1:11434/api/generate")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": model.trimmingCharacters(in: .whitespacesAndNewlines), "stream": false, "keep_alive": "1h",
            "options": ["num_ctx": 4096]
        ])
        let (_, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw ChatFailure.configuration("The local model could not be prepared. Check the server terminal.")
        }
    }

    enum LocalEvent: Equatable {
        case thinking, text(String), completed(String?), empty
    }

    static func localEvent(from line: String) throws -> LocalEvent {
        guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return .empty }
        let object = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
        guard let object else { throw ChatFailure.malformed }
        if let error = object["error"] as? String { throw ChatFailure.configuration("Local model: \(error)") }
        if object["done"] as? Bool == true { return .completed(object["done_reason"] as? String) }
        if let message = object["message"] as? [String: Any] {
            if let content = message["content"] as? String, !content.isEmpty { return .text(content) }
            if let thinking = message["thinking"] as? String, !thinking.isEmpty { return .thinking }
        }
        return .empty
    }

    static func localDelta(from line: String) throws -> String? {
        if case .text(let text) = try localEvent(from: line) { return text }
        return nil
    }

    static func checkLocalServer(model: String) async throws {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3
        config.timeoutIntervalForResource = 5
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let data: Data
        let response: URLResponse
        do { (data, response) = try await session.data(from: URL(string: "http://127.0.0.1:11434/api/tags")!) }
        catch {
            if Task.isCancelled { throw CancellationError() }
            throw ChatFailure.configuration("Local model server is unavailable. Open scripts/run-local.command outside the locked session, check the server terminal, and retry. Hiding/showing the assistant does not restart Ollama.")
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw ChatFailure.configuration("Local model health check failed. Check the server terminal and retry.")
        }
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let models = (object?["models"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
        let selected = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard models.contains(selected) || (!selected.contains(":") && models.contains(selected + ":latest")) else {
            throw ChatFailure.configuration("The local server is running, but \(selected) is not installed in its model store.")
        }
    }

    static func request(provider: ModelProvider, token: String, model: String,
                        messages: [ChatMessage], profile: ResponseProfile = .fast) throws -> URLRequest {
        let model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else { throw ChatFailure.configuration("Enter a model ID in Model settings.") }
        guard provider == .local || !token.isEmpty else {
            throw ChatFailure.configuration("Enter a Hugging Face token in Model settings.")
        }
        if provider == .local && model.lowercased().contains("cloud") {
            throw ChatFailure.configuration("Select a downloaded local model rather than a cloud model.")
        }
        let endpoint = provider == .local
            ? "http://127.0.0.1:11434/api/chat"
            : "https://router.huggingface.co/v1/chat/completions"
        var request = URLRequest(url: URL(string: endpoint)!)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = ["model": model, "stream": true,
            "messages": messages.map { ["role": $0.role, "content": $0.content] }]
        if provider == .local {
            body["think"] = profile == .reasoning
            body["options"] = ["num_ctx": 4096, "num_predict": profile == .fast ? 768 : 4096, "temperature": 0.2] as [String: Any]
            body["keep_alive"] = "1h"
            request.setValue("application/x-ndjson", forHTTPHeaderField: "Accept")
        } else {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
            body["max_tokens"] = 1536
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    static func delta(from line: String) throws -> String? {
        guard line.hasPrefix("data:") else { return nil }
        let data = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if data == "[DONE]" { return nil }
        let object = try JSONSerialization.jsonObject(with: Data(data.utf8)) as? [String: Any]
        if object?["error"] != nil { throw ChatFailure.malformed }
        guard let choices = object?["choices"] as? [[String: Any]],
              let delta = choices.first?["delta"] as? [String: Any] else { return nil }
        return delta["content"] as? String
    }

    static func stream(provider: ModelProvider, token: String, model: String, messages: [ChatMessage],
                       profile: ResponseProfile = .fast,
                       onPhase: @escaping @MainActor (String) -> Void = { _ in },
                       onDelta: @escaping @MainActor (String) -> Void) async throws {
        let request = try request(provider: provider, token: token, model: model, messages: messages, profile: profile)
        if provider == .local {
            await onPhase("Checking local model server")
            try await checkLocalServer(model: model)
        }
        await onPhase("Loading model / waiting for response")
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 180
        config.timeoutIntervalForResource = 240
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do { (bytes, response) = try await session.bytes(for: request) }
        catch {
            if provider == .local, (error as? URLError)?.code == .cannotConnectToHost {
                throw ChatFailure.configuration("Local model server is not running. Start it using scripts/start-local-model.sh, then retry.")
            }
            throw error
        }
        guard let response = response as? HTTPURLResponse else { throw ChatFailure.malformed }
        guard (200..<300).contains(response.statusCode) else {
            if provider == .local {
                throw ChatFailure.configuration("Local server returned HTTP \(response.statusCode). Check that \(model) is installed using scripts/start-local-model.sh.")
            }
            throw ChatFailure.server(response.statusCode)
        }
        var localCompleted = false
        for try await line in bytes.lines {
            try Task.checkCancellation()
            if provider == .local {
                switch try localEvent(from: line) {
                case .thinking: await onPhase("Model is reasoning")
                case .text(let text): await onPhase("Receiving answer"); await onDelta(text)
                case .completed(let reason):
                    if reason == "length" {
                        throw ChatFailure.configuration("The model reached its generation limit. Any partial answer is retained. Try a shorter question.")
                    }
                    localCompleted = true
                case .empty: break
                }
                if localCompleted { break }
            } else {
                if line == "data: [DONE]" { break }
                if let value = try delta(from: line) { await onPhase("Receiving answer"); await onDelta(value) }
            }
        }
        if provider == .local && !localCompleted {
            throw ChatFailure.configuration("The local model stream ended before completion. Any partial answer is retained. Check the server and retry.")
        }
    }
}
