import XCTest
@testable import ResearchOverlay

@MainActor private final class StreamProbe {
    var answer = ""
    var firstAnswer: Date?
    var phases: [String] = []
}

final class LocalLatencyIntegrationTests: XCTestCase {
    func testFastResponseThroughNativeClient() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["RUN_LOCAL_LATENCY_CHECK"] == "1",
                          "Opt-in integration check; requires local Ollama with qwen3.5:4b already prepared.")
        let probe = await StreamProbe()
        let started = Date()
        try await ChatClient.stream(provider: .local, token: "", model: "qwen3.5:4b", messages: [
            .init(role: "system", content: ResponseProfile.fast.systemPrompt),
            .init(role: "user", content: "What is two plus two equal to?")
        ], profile: .fast, onPhase: { phase in probe.phases.append(phase) }) { delta in
            if probe.firstAnswer == nil && !delta.isEmpty { probe.firstAnswer = Date() }
            probe.answer += delta
        }
        let complete = Date().timeIntervalSince(started)
        let (answer, first, phases) = await MainActor.run { (probe.answer, probe.firstAnswer, probe.phases) }
        XCTAssertTrue(answer.lowercased().contains("four") || answer.contains("4"), answer)
        XCTAssertFalse(phases.contains("Model is reasoning"))
        let firstTime = try XCTUnwrap(first).timeIntervalSince(started)
        XCTAssertLessThan(firstTime, 5, "Prepared local model unexpectedly slow; inspect host load.")
        let result: [String: Any] = ["model": "qwen3.5:4b", "profile": "Fast", "answer": answer,
                                   "first_answer_seconds": firstTime, "complete_seconds": complete,
                                   "includes": "Swift URLSession client, model health check, streaming callbacks"]
        if let output = ProcessInfo.processInfo.environment["LOCAL_LATENCY_REPORT"] {
            try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
                .write(to: URL(fileURLWithPath: output))
        }
    }
}
