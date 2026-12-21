import XCTest
@testable import ResearchOverlay

final class ChatClientTests: XCTestCase {
    func testReasoningChunksAreProgressNotAnswers() throws {
        XCTAssertEqual(try ChatClient.localEvent(from: #"{"message":{"thinking":"internal work","content":""},"done":false}"#), .thinking)
        XCTAssertNil(try ChatClient.localDelta(from: #"{"message":{"thinking":"internal work","content":""},"done":false}"#))
        XCTAssertEqual(try ChatClient.localEvent(from: #"{"message":{"content":"4"},"done":false}"#), .text("4"))
    }
    func testCompletionReasonAndTruncatedStreamAreDistinguishable() throws {
        XCTAssertEqual(try ChatClient.localEvent(from: #"{"done":true,"done_reason":"stop"}"#), .completed("stop"))
        XCTAssertEqual(try ChatClient.localEvent(from: #"{"done":true,"done_reason":"length"}"#), .completed("length"))
        XCTAssertEqual(try ChatClient.localEvent(from: #"{"message":{"content":"partial"},"done":false}"#), .text("partial"))
        XCTAssertThrowsError(try ChatClient.localEvent(from: "[]"))
    }
    func testLocalRequestNeverTransmitsCloudToken() throws {
        let request = try ChatClient.request(provider: .local, token: "private-test-token", model: " qwen3.5:4b ", messages: [.init(role: "user", content: "2+2?")])
        XCTAssertEqual(request.url?.absoluteString, "http://127.0.0.1:11434/api/chat")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        XCTAssertEqual(body["model"] as? String, "qwen3.5:4b")
        XCTAssertEqual(body["think"] as? Bool, false)
        XCTAssertFalse(String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self).contains("private-test-token"))
    }
    func testReasoningIsAnExplicitOptInAndBothModesRemainLocal() throws {
        for profile in ResponseProfile.allCases {
            let request = try ChatClient.request(provider: .local, token: "private-test-token", model: "qwen3.5:4b", messages: [], profile: profile)
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
            XCTAssertEqual(body["think"] as? Bool, profile == .reasoning)
            XCTAssertEqual(body["keep_alive"] as? String, "1h")
            let options = try XCTUnwrap(body["options"] as? [String: Any])
            XCTAssertEqual(options["num_predict"] as? Int, profile == .fast ? 768 : 4096)
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            XCTAssertEqual(request.url?.host, "127.0.0.1")
        }
    }
    func testLocalStreamHandlesContentCompletionAndErrors() throws {
        XCTAssertEqual(try ChatClient.localDelta(from: #"{"message":{"role":"assistant","content":"x = 6"},"done":false}"#), "x = 6")
        XCTAssertNil(try ChatClient.localDelta(from: #"{"done":true,"eval_count":12}"#))
        XCTAssertNil(try ChatClient.localDelta(from: ""))
        XCTAssertThrowsError(try ChatClient.localDelta(from: #"{"error":"model not found"}"#))
    }
    func testCloudStillRequiresCredentialsAndLocalRejectsCloudModels() throws {
        XCTAssertThrowsError(try ChatClient.request(provider: .huggingFace, token: "", model: "some/model", messages: []))
        XCTAssertThrowsError(try ChatClient.request(provider: .local, token: "", model: "some-model:cloud", messages: []))
        let request = try ChatClient.request(provider: .huggingFace, token: "test-token", model: "some/model", messages: [])
        XCTAssertEqual(request.url?.host, "router.huggingface.co")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
    }
    func testBillingAndAuthenticationFailuresHaveDistinctRemedies() {
        XCTAssertTrue(ChatFailure.server(402).localizedDescription.contains("inference credits"))
        XCTAssertTrue(ChatFailure.server(401).localizedDescription.contains("token"))
        XCTAssertTrue(ChatFailure.server(403).localizedDescription.contains("permissions"))
        XCTAssertTrue(ChatFailure.server(429).localizedDescription.contains("Wait"))
    }
    func testStreamingTextAndEscapedCode() throws {
        XCTAssertEqual(try ChatClient.delta(from: #"data: {"choices":[{"delta":{"content":"print(\"hello\")\n"}}]}"#), "print(\"hello\")\n")
    }
    func testNonContentEvents() throws {
        XCTAssertNil(try ChatClient.delta(from: ": keepalive"))
        XCTAssertNil(try ChatClient.delta(from: "data: [DONE]"))
        XCTAssertNil(try ChatClient.delta(from: #"data: {"choices":[{"delta":{"role":"assistant"}}]}"#))
        XCTAssertNil(try ChatClient.delta(from: #"data: {"choices":[],"usage":{"total_tokens":42}}"#))
    }
    func testProviderErrorIsNotSilentlyAccepted() {
        XCTAssertThrowsError(try ChatClient.delta(from: #"data: {"error":{"message":"failed"}}"#))
        XCTAssertThrowsError(try ChatClient.delta(from: "data: broken"))
    }
    func testCredentialsNeverAppearInEncodedMessages() throws {
        let message = ChatMessage(role: "user", content: "Sort a list")
        let data = try JSONEncoder().encode(message)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        XCTAssertEqual(Set(object.keys), ["role", "content"])
    }
}
