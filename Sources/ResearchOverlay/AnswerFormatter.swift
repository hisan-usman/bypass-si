import SwiftUI
import AppKit

/// Presentation only. The stored message and model conversation are untouched.
enum AnswerFormatter {
    static func format(_ source: String) -> AttributedString {
        var result = AttributedString()
        var lines: [String] = []
        var fence: String?
        func append(_ code: Bool) {
            guard !lines.isEmpty else { return }
            let text = lines.joined(separator: "\n")
            if code {
                var run = AttributedString(text + "\n")
                run.font = .system(.body, design: .monospaced)
                run.backgroundColor = .secondary.opacity(0.08)
                result.append(run)
            } else { result.append(prose(text)) }
            lines.removeAll()
        }
        for line in source.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let currentFence = fence {
                if trimmed.hasPrefix(currentFence) { append(true); fence = nil }
                else { lines.append(line) }
            } else if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                append(false)
                if !result.characters.isEmpty { result.append(AttributedString("\n")) }
                fence = String(trimmed.prefix(3))
            } else { lines.append(line) }
        }
        append(fence != nil)
        return result
    }

    private static func prose(_ source: String) -> AttributedString {
        // Protect math before Markdown can interpret its underscores/backslashes.
        let pattern = #"`+[^`\n]*`+|\$\$([\s\S]*?)\$\$|\\\[([\s\S]*?)\\\]|\\\(([^\n]*?)\\\)|(?<!\\)\$(?!\$)([^\n$]+?)(?<!\\)\$(?!\d)"#
        let expression = try! NSRegularExpression(pattern: pattern)
        let original = source as NSString
        let matches = expression.matches(in: source, range: NSRange(location: 0, length: original.length))
        let prefix = "MATH" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        var replacements: [(String, String)] = []
        var protected = source
        for (index, match) in matches.enumerated().reversed() {
            let whole = original.substring(with: match.range)
            if whole.hasPrefix("`") { continue }
            let capture = (1...4).first { match.range(at: $0).location != NSNotFound }!
            let math = original.substring(with: match.range(at: capture))
            let marker = prefix + "TOKEN" + String(index) + "END"
            replacements.append((marker, readableMath(math)))
            let display = capture == 1 || capture == 2
            if let range = Range(match.range, in: protected) {
                protected.replaceSubrange(range, with: display ? "\n" + marker + "\n" : marker)
            }
        }
        protected = protected.replacingOccurrences(of: #"(?m)^#{1,6}\s+(.+)$"#, with: "**$1**", options: .regularExpression)
        protected = protected.replacingOccurrences(of: #"(?m)^([ \t]*)[-*+]\s+"#, with: "$1• ", options: .regularExpression)
        protected = protected.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        var rendered = (try? AttributedString(markdown: protected,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(protected)
        for (marker, math) in replacements {
            guard let range = rendered.range(of: marker) else { continue }
            var run = AttributedString(math)
            run.font = .system(.body, design: .serif)
            run.inlinePresentationIntent = rendered[range].inlinePresentationIntent
            rendered.replaceSubrange(range, with: run)
        }
        return rendered
    }

    static func readableMath(_ source: String) -> String {
        var reader = MathReader(characters: Array(source))
        return reader.read().replacingOccurrences(of: #"\s*([=+≤≥≈≠])\s*"#, with: " $1 ", options: .regularExpression)
            .replacingOccurrences(of: #"[ \t]{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private struct MathReader {
        let characters: [Character]
        var position = 0
        static let commands: [String: String] = [
            "alpha":"α", "beta":"β", "gamma":"γ", "delta":"δ", "epsilon":"ε", "varepsilon":"ε",
            "zeta":"ζ", "eta":"η", "theta":"θ", "lambda":"λ", "mu":"μ", "nu":"ν", "xi":"ξ",
            "pi":"π", "rho":"ρ", "sigma":"σ", "tau":"τ", "phi":"φ", "varphi":"φ", "chi":"χ", "psi":"ψ", "omega":"ω",
            "Gamma":"Γ", "Delta":"Δ", "Theta":"Θ", "Lambda":"Λ", "Pi":"Π", "Sigma":"Σ", "Phi":"Φ", "Psi":"Ψ", "Omega":"Ω",
            "le":"≤", "leq":"≤", "ge":"≥", "geq":"≥", "ne":"≠", "neq":"≠", "approx":"≈", "sim":"∼",
            "times":"×", "cdot":"·", "div":"÷", "pm":"±", "mp":"∓", "infty":"∞",
            "sum":"∑", "prod":"∏", "int":"∫", "partial":"∂", "nabla":"∇",
            "in":"∈", "notin":"∉", "subset":"⊂", "subseteq":"⊆", "cup":"∪", "cap":"∩", "emptyset":"∅",
            "to":"→", "rightarrow":"→", "leftarrow":"←", "Rightarrow":"⇒", "Leftrightarrow":"⇔",
            "forall":"∀", "exists":"∃", "ldots":"…", "cdots":"⋯", "dots":"…",
            "quad":" ", "qquad":"  ", "sin":"sin", "cos":"cos", "tan":"tan", "log":"log", "ln":"ln", "lim":"lim", "exp":"exp"
        ]
        static let subscripts = Dictionary(uniqueKeysWithValues: zip(Array("0123456789+-=()aeoxhklmnpstijruv"), Array("₀₁₂₃₄₅₆₇₈₉₊₋₌₍₎ₐₑₒₓₕₖₗₘₙₚₛₜᵢⱼᵣᵤᵥ")))
        static let superscripts = Dictionary(uniqueKeysWithValues: zip(Array("0123456789+-=()ni"), Array("⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻⁼⁽⁾ⁿⁱ")))

        mutating func read(until end: Character? = nil) -> String {
            var output = ""
            while position < characters.count {
                let character = characters[position]
                position += 1
                if character == end { break }
                switch character {
                case "{": output += read(until: "}")
                case "_": output += script(argument(), upper: false)
                case "^": output += script(argument(), upper: true)
                case "\\": output += command()
                case "~": output += " "
                default: output.append(character)
                }
            }
            return output
        }

        mutating func argument() -> String {
            while position < characters.count && characters[position].isWhitespace { position += 1 }
            guard position < characters.count else { return "" }
            let character = characters[position]
            position += 1
            if character == "{" { return read(until: "}") }
            if character == "\\" { return command() }
            return String(character)
        }

        func script(_ value: String, upper: Bool) -> String {
            let mapping = upper ? Self.superscripts : Self.subscripts
            var output = ""
            for character in value {
                if let mapped = mapping[character] { output.append(mapped) }
                else if character.unicodeScalars.allSatisfy({ CharacterSet.nonBaseCharacters.contains($0) }) { output.append(character) }
                else {
                    // A base letter plus a combining accent is one Character.
                    let scalars = Array(character.unicodeScalars)
                    if let first = scalars.first, let mapped = mapping[Character(String(first))],
                       scalars.dropFirst().allSatisfy({ CharacterSet.nonBaseCharacters.contains($0) }) {
                        output.append(mapped)
                        for scalar in scalars.dropFirst() { output.unicodeScalars.append(scalar) }
                    } else { return (upper ? "^(" : "_(") + value + ")" }
                }
            }
            return output
        }

        func grouped(_ value: String) -> String {
            value.contains(where: { "+−-= /".contains($0) }) ? "(" + value + ")" : value
        }

        mutating func command() -> String {
            guard position < characters.count else { return "\\" }
            if !characters[position].isLetter {
                let symbol = characters[position]
                position += 1
                if symbol == "_", position < characters.count, characters[position] == "{" { return script(argument(), upper: false) }
                if [",", ";", ":", " "].contains(symbol) { return " " }
                if symbol == "!" { return "" }
                if symbol == "\\" { return "\n" }
                return String(symbol)
            }
            let start = position
            while position < characters.count && characters[position].isLetter { position += 1 }
            let name = String(characters[start..<position])
            switch name {
            case "frac", "dfrac", "tfrac":
                let numerator = argument(), denominator = argument()
                return grouped(numerator) + " / " + grouped(denominator)
            case "sqrt":
                var index = ""
                if position < characters.count, characters[position] == "[" { position += 1; index = read(until: "]") }
                return (index.isEmpty ? "" : script(index, upper: true)) + "√" + grouped(argument())
            case "bar", "overline", "hat", "tilde", "vec", "dot", "ddot":
                let accent = ["bar":"\u{0304}", "overline":"\u{0305}", "hat":"\u{0302}", "tilde":"\u{0303}", "vec":"\u{20D7}", "dot":"\u{0307}", "ddot":"\u{0308}"][name]!
                return argument().map { String($0) + accent }.joined()
            case "text", "textrm", "mathrm", "mathbf", "mathit", "operatorname": return argument()
            case "mathbb":
                let value = argument()
                return ["R":"ℝ", "N":"ℕ", "Z":"ℤ", "Q":"ℚ", "C":"ℂ", "P":"ℙ"][value] ?? value
            case "binom": let top = argument(), bottom = argument(); return "C(" + top + ", " + bottom + ")"
            case "left", "right": return ""
            default:
                if let symbol = Self.commands[name] { return symbol }
                // Preserve unsupported notation, including its arguments, so
                // presentation never silently invents a different expression.
                var original = "\\" + name
                while position < characters.count && characters[position] == "{" {
                    let groupStart = position
                    var depth = 0
                    repeat {
                        let character = characters[position]
                        position += 1
                        if character == "{" { depth += 1 }
                        if character == "}" { depth -= 1 }
                    } while position < characters.count && depth > 0
                    original += String(characters[groupStart..<position])
                }
                return original
            }
        }
    }
}

struct FormattedAnswer: View {
    let source: String
    var body: some View {
        Text(AnswerFormatter.format(source))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contextMenu {
                Button("Copy readable answer") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(String(AnswerFormatter.format(source).characters), forType: .string)
                }
                Button("Copy original answer") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(source, forType: .string)
                }
            }
    }
}
