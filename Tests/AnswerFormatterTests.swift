import XCTest
import SwiftUI
import AppKit
@testable import ResearchOverlay

final class AnswerFormatterTests: XCTestCase {
    static let example = #"""
    **Final Answer**

    The sampling distribution of sample means ($\bar{x}$) is **Normal** if:

    1. The population is normally distributed (for any $n$).

    2. The sample size $n$ is sufficiently large (typically $n \geq 30$), per the Central Limit Theorem.

    The parameters of this distribution are:

    $$ \mu_{\bar{x}} = \mu $$

    $$ \sigma_{\bar{x}} = \frac{\sigma}{\sqrt{n}} $$
    """#

    func testUserExamplePreservesMeaningAndFormatsMath() {
        let result = AnswerFormatter.format(Self.example)
        let text = String(result.characters)
        XCTAssertTrue(text.contains("sample means (x̄)"))
        XCTAssertTrue(text.contains("n ≥ 30"))
        XCTAssertTrue(text.contains("μₓ̄ = μ"))
        XCTAssertTrue(text.contains("σₓ̄ = σ / √n"))
        XCTAssertFalse(text.contains("$"))
        XCTAssertFalse(text.contains("**"))
        XCTAssertTrue(result.runs.contains { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true })
    }

    func testNestedFractionsRootsAndPowersKeepGrouping() {
        XCTAssertEqual(AnswerFormatter.readableMath(#"\frac{a+b}{c+d}"#), "(a + b) / (c + d)")
        XCTAssertEqual(AnswerFormatter.readableMath(#"\sqrt{a+b}"#), "√(a + b)")
        XCTAssertEqual(AnswerFormatter.readableMath(#"x^2 + n_{12}"#), "x² + n₁₂")
        XCTAssertEqual(AnswerFormatter.readableMath(#"\sqrt[3]{8}"#), "³√8")
    }

    func testCodeBlocksAndInlineCodeRemainLiteral() {
        let source = "Use `$x^2$` literally.\n\n```python\nprint('$x^2$')\n```\nThen $x^2$."
        let text = String(AnswerFormatter.format(source).characters)
        XCTAssertTrue(text.contains("Use $x^2$ literally."))
        XCTAssertTrue(text.contains("print('$x^2$')"))
        XCTAssertTrue(text.contains("Then x²."))
    }

    func testFormattingAcrossMathAndAlternateDelimiters() {
        let value = AnswerFormatter.format(#"**Mean $\mu$** and \(\sigma^2\), with \[n \geq 30\]."#)
        let text = String(value.characters)
        XCTAssertTrue(text.contains("Mean μ"))
        XCTAssertTrue(text.contains("σ²"))
        XCTAssertTrue(text.contains("n ≥ 30"))
        XCTAssertFalse(text.contains("**"))
        XCTAssertTrue(value.runs.contains { String(value[$0.range].characters).contains("μ") && $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true })
    }

    func testIncompleteStreamingMathAndCurrencyStayReadable() {
        XCTAssertEqual(String(AnswerFormatter.format("It costs $20 and $30.").characters), "It costs $20 and $30.")
        XCTAssertTrue(String(AnswerFormatter.format(#"Working: $\frac{1}{"#).characters).contains("Working:"))
        XCTAssertEqual(AnswerFormatter.readableMath(#"\unsupported{x}{y}"#), #"\unsupported{x}{y}"#)
        XCTAssertEqual(AnswerFormatter.readableMath(#"\mu\_{\bar{x}}"#), "μₓ̄")
    }

    func testHeadingsAndBulletLists() {
        let result = AnswerFormatter.format("## Result\n\n- First\n- Second")
        let text = String(result.characters)
        XCTAssertTrue(text.contains("Result"))
        XCTAssertTrue(text.contains("• First\n• Second"))
        XCTAssertFalse(text.contains("##"))
    }

    func testNativePreviewOfUserExample() async throws {
        try await MainActor.run {
            let view = FormattedAnswer(source: Self.example)
                .font(.system(size: 17)).padding(28).frame(width: 680)
                .background(Color.white).foregroundStyle(Color.black)
                .environment(\.colorScheme, .light)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.nsImage)
            let bitmap = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(image.tiffRepresentation)))
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            XCTAssertGreaterThan(data.count, 1000)
            if let path = ProcessInfo.processInfo.environment["ANSWER_PREVIEW_PATH"] {
                try data.write(to: URL(fileURLWithPath: path))
            }
        }
    }
}
