import SwiftUI
import WebKit

struct RedoMistakeMathPreview: View {
    let markdown: String
    var fontSize: CGFloat = 16
    var minimumHeight: CGFloat = 44
    var initialHeight: CGFloat = 80
    @State private var height: CGFloat

    init(markdown: String, fontSize: CGFloat = 16, minimumHeight: CGFloat = 44, initialHeight: CGFloat = 80) {
        self.markdown = markdown
        self.fontSize = fontSize
        self.minimumHeight = minimumHeight
        self.initialHeight = initialHeight
        _height = State(initialValue: initialHeight)
    }

    var body: some View {
        MarkdownMathWebView(markdown: markdown, fontSize: fontSize, height: $height)
            .frame(height: max(minimumHeight, height))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MarkdownMathWebView: UIViewRepresentable {
    let markdown: String
    let fontSize: CGFloat
    @Binding var height: CGFloat

    func makeCoordinator() -> Coordinator { Coordinator(height: $height) }

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.isDirectionalLockEnabled = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.navigationDelegate = context.coordinator
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        let coordinator = context.coordinator
        guard coordinator.requestedMarkdown != markdown || coordinator.requestedFontSize != fontSize else {
            coordinator.measureContent(webView)
            return
        }
        coordinator.requestedMarkdown = markdown
        coordinator.requestedFontSize = fontSize
        let requestID = UUID()
        coordinator.renderRequestID = requestID
        let source = markdown
        let size = fontSize
        Task {
            let html = await Task.detached(priority: .userInitiated) {
                MarkdownMathHTML.render(source, fontSize: size)
            }.value
            guard coordinator.renderRequestID == requestID, coordinator.lastHTML != html else { return }
            coordinator.lastHTML = html
            webView.loadHTMLString(html, baseURL: nil)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        @Binding var height: CGFloat
        var lastHTML = ""
        var requestedMarkdown: String?
        var requestedFontSize: CGFloat?
        var renderRequestID = UUID()
        init(height: Binding<CGFloat>) { _height = height }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            measureContent(webView)
        }
        func measureContent(_ webView: WKWebView) {
            // scrollHeight includes the current viewport and cannot shrink a previously tall view.
            webView.evaluateJavaScript("window.redoFitMath && window.redoFitMath(); document.body.getBoundingClientRect().height") { [weak self] result, _ in
                guard let value = result as? Double, value.isFinite, value > 0 else { return }
                DispatchQueue.main.async {
                    guard let self, abs(self.height - (CGFloat(value) + 2)) > 1 else { return }
                    self.height = CGFloat(value) + 2
                }
            }
        }
    }
}

private enum MarkdownMathHTML {
    static func render(_ markdown: String, fontSize: CGFloat) -> String {
        // Accept the standard LaTeX delimiters used by model responses and saved exercises.
        let markdown = markdown
            .replacingOccurrences(of: #"\["#, with: "\n$$\n")
            .replacingOccurrences(of: #"\]"#, with: "\n$$\n")
            .replacingOccurrences(of: #"\("#, with: "$")
            .replacingOccurrences(of: #"\)"#, with: "$")
        var blocks: [String] = []
        var paragraph: [String] = []
        var mathBlock: [String]?

        func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            blocks.append("<p>\(paragraph.map(inline).joined(separator: "<br>"))</p>")
            paragraph.removeAll()
        }

        for line in markdown.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "$$" {
                if let source = mathBlock {
                    blocks.append("<div class='display-math'>\(MathMLParser(source.joined(separator: " ")).html(display: true))</div>")
                    mathBlock = nil
                } else {
                    flushParagraph()
                    mathBlock = []
                }
                continue
            }
            if mathBlock != nil { mathBlock?.append(trimmed); continue }
            if trimmed.isEmpty { flushParagraph(); continue }
            if trimmed.hasPrefix("### ") || trimmed.hasPrefix("## ") || trimmed.hasPrefix("# ") {
                flushParagraph()
                let level = trimmed.prefix(while: { $0 == "#" }).count
                let title = String(trimmed.dropFirst(level).drop(while: { $0 == " " }))
                blocks.append("<h\(level)>\(inline(title))</h\(level)>")
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                flushParagraph()
                blocks.append("<p class='list-item'>• \(inline(String(trimmed.dropFirst(2))))</p>")
            } else if let dot = trimmed.firstIndex(of: "."), Int(trimmed[..<dot]) != nil {
                flushParagraph()
                blocks.append("<p class='list-item'>\(escape(String(trimmed[...dot]))) \(inline(String(trimmed[trimmed.index(after: dot)...].drop(while: { $0 == " " }))))</p>")
            } else {
                paragraph.append(trimmed)
            }
        }
        if let source = mathBlock, !source.isEmpty {
            blocks.append("<div class='display-math'>\(MathMLParser(source.joined(separator: " ")).html(display: true))</div>")
        }
        flushParagraph()

        return """
        <!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0"><meta charset="utf-8"><style>
        * { box-sizing: border-box; } html, body { margin: 0; padding: 0; background: transparent; color: #29332c; }
        body { font-family: -apple-system, BlinkMacSystemFont, sans-serif; font-size: \(fontSize)px; line-height: 1.55; overflow-wrap: anywhere; }
        p { margin: 0 0 .65em; } p:last-child { margin-bottom: 0; } h1,h2,h3 { margin: .2em 0 .45em; line-height: 1.3; }
        h1 { font-size: 1.35em; } h2 { font-size: 1.2em; } h3 { font-size: 1.1em; }
        .list-item { padding-left: .5em; } code { font-family: ui-monospace, monospace; background: #f1f0ea; padding: .08em .25em; border-radius: 3px; }
        math { font-family: "STIX Two Math", "Times New Roman", serif; font-size: 1.12em; }
        .display-math { text-align: center; margin: .65em 0; max-width: 100%; }
        </style><script>
        window.redoFitMath = function() {
          const available = Math.max(1, document.documentElement.clientWidth - 24);
          document.querySelectorAll('math').forEach(function(node) {
            node.style.fontSize = '';
            const width = node.getBoundingClientRect().width;
            if (width > available) {
              const size = parseFloat(getComputedStyle(node).fontSize) || (fontSize);
              node.style.fontSize = (size * available / width * 0.98) + 'px';
            }
          });
        };
        window.addEventListener('resize', window.redoFitMath);
        </script></head><body onload="window.redoFitMath()">\(blocks.joined())</body></html>
        """
    }

    private static func inline(_ source: String) -> String {
        var output = ""
        var rest = source[...]
        while let opening = rest.firstIndex(of: "$") {
            output += escape(String(rest[..<opening]))
            let isDisplay = rest[opening...].hasPrefix("$$")
            let delimiter = isDisplay ? "$$" : "$"
            let contentStart = rest.index(opening, offsetBy: delimiter.count)
            guard let closing = rest[contentStart...].range(of: delimiter) else {
                rest = rest[opening...]
                break
            }
            let formula = String(rest[contentStart..<closing.lowerBound])
            output += MathMLParser(formula).html(display: isDisplay)
            rest = rest[closing.upperBound...]
        }
        output += escape(String(rest))
        output = replacing(#"\*\*(.+?)\*\*"#, in: output, with: "<strong>$1</strong>")
        output = replacing(#"\*(.+?)\*"#, in: output, with: "<em>$1</em>")
        output = replacing(#"`(.+?)`"#, in: output, with: "<code>$1</code>")
        return output
    }

    private static func replacing(_ pattern: String, in source: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return source }
        let range = NSRange(source.startIndex..., in: source)
        return regex.stringByReplacingMatches(in: source, range: range, withTemplate: template)
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }
}

private struct MathMLParser {
    private let characters: [Character]
    private var index = 0

    init(_ source: String) { characters = Array(source) }

    mutating func parseSequence(stopAtBrace: Bool = false, stopAtBracket: Bool = false) -> String {
        var output = ""
        while index < characters.count {
            let character = characters[index]
            if character == "]", stopAtBracket { index += 1; break }
            if character == "}" {
                if stopAtBrace { index += 1; break }
                index += 1; continue
            }
            if character.isWhitespace { index += 1; output += "<mspace width='0.2em'/>"; continue }
            let base: String
            if character == "{" {
                index += 1
                base = "<mrow>\(parseSequence(stopAtBrace: true))</mrow>"
            } else if character.isNumber {
                let start = index
                while index < characters.count && characters[index].isNumber { index += 1 }
                if index + 1 < characters.count, characters[index] == ".", characters[index + 1].isNumber {
                    index += 1
                    while index < characters.count && characters[index].isNumber { index += 1 }
                }
                base = "<mn>\(String(characters[start..<index]))</mn>"
            } else if character == "\\" {
                index += 1
                base = parseCommand()
            } else {
                index += 1
                base = atom(character)
            }
            var subscriptValue: String?
            var superscriptValue: String?
            while index < characters.count && (characters[index] == "_" || characters[index] == "^") {
                let isSuperscript = characters[index] == "^"
                index += 1
                if isSuperscript { superscriptValue = parseArgument() }
                else { subscriptValue = parseArgument() }
            }
            if let subscriptValue, let superscriptValue {
                output += "<msubsup>\(base)\(subscriptValue)\(superscriptValue)</msubsup>"
            } else if let subscriptValue {
                output += "<msub>\(base)\(subscriptValue)</msub>"
            } else if let superscriptValue {
                output += "<msup>\(base)\(superscriptValue)</msup>"
            } else {
                output += base
            }
        }
        return output
    }

    mutating func parseArgument() -> String {
        while index < characters.count && characters[index].isWhitespace { index += 1 }
        guard index < characters.count else { return "<mrow></mrow>" }
        if characters[index] == "{" {
            index += 1
            return "<mrow>\(parseSequence(stopAtBrace: true))</mrow>"
        }
        if characters[index] == "\\" { index += 1; return parseCommand() }
        let value = characters[index]; index += 1
        return atom(value)
    }

    mutating func parseCommand() -> String {
        guard index < characters.count else { return "" }
        if !characters[index].isLetter {
            let symbol = characters[index]; index += 1
            switch symbol {
            case ",", ";": return "<mspace width='0.25em'/>"
            case "!": return "<mspace width='-0.15em'/>"
            case "{": return "<mo>{</mo>"
            case "}": return "<mo>}</mo>"
            case "%": return "<mo>%</mo>"
            case "_": return "<mo>_</mo>"
            default: return atom(symbol)
            }
        }
        let start = index
        while index < characters.count && characters[index].isLetter { index += 1 }
        let command = String(characters[start..<index])
        switch command {
        case "frac", "dfrac", "tfrac":
            let numerator = parseArgument(), denominator = parseArgument()
            return "<mfrac>\(numerator)\(denominator)</mfrac>"
        case "sqrt":
            while index < characters.count && characters[index].isWhitespace { index += 1 }
            if index < characters.count, characters[index] == "[" {
                index += 1
                let degree = "<mrow>\(parseSequence(stopAtBracket: true))</mrow>"
                let radicand = parseArgument()
                // MathML orders the radicand before the root index.
                return "<mroot>\(radicand)\(degree)</mroot>"
            }
            return "<msqrt>\(parseArgument())</msqrt>"
        case "text", "textrm", "mathrm", "mathbf", "operatorname":
            let value = parseArgument()
            return "<mstyle mathvariant='normal'>\(value)</mstyle>"
        case "left", "right", "displaystyle", "textstyle": return ""
        case "quad": return "<mspace width='1em'/>"
        case "qquad": return "<mspace width='2em'/>"
        case "cdot": return "<mo>·</mo>"
        case "times": return "<mo>×</mo>"
        case "div": return "<mo>÷</mo>"
        case "pm": return "<mo>±</mo>"
        case "le", "leq", "leqslant": return "<mo>≤</mo>"
        case "ge", "geq", "geqslant": return "<mo>≥</mo>"
        case "neq", "ne": return "<mo>≠</mo>"
        case "approx": return "<mo>≈</mo>"
        case "triangle": return "<mo>△</mo>"
        case "perp": return "<mo>⊥</mo>"
        case "parallel": return "<mo>∥</mo>"
        case "angle": return "<mo>∠</mo>"
        case "cong": return "<mo>≅</mo>"
        case "sim": return "<mo>∼</mo>"
        case "to", "rightarrow": return "<mo>→</mo>"
        case "Rightarrow": return "<mo>⇒</mo>"
        case "therefore": return "<mo>∴</mo>"
        case "because": return "<mo>∵</mo>"
        case "cdots", "dots": return "<mo>…</mo>"
        case "in": return "<mo>∈</mo>"
        case "notin": return "<mo>∉</mo>"
        case "cup": return "<mo>∪</mo>"
        case "cap": return "<mo>∩</mo>"
        case "emptyset": return "<mo>∅</mo>"
        case "infty": return "<mo>∞</mo>"
        case "pi": return "<mi>π</mi>"
        case "theta": return "<mi>θ</mi>"
        case "alpha": return "<mi>α</mi>"
        case "beta": return "<mi>β</mi>"
        case "gamma": return "<mi>γ</mi>"
        case "Delta": return "<mi>Δ</mi>"
        case "Omega": return "<mi>Ω</mi>"
        case "lambda": return "<mi>λ</mi>"
        case "mu": return "<mi>μ</mi>"
        case "sin", "cos", "tan", "log", "ln", "lim", "max", "min": return "<mi mathvariant='normal'>\(command)</mi>"
        default: return "<mi>\\\(escape(command))</mi>"
        }
    }

    private func atom(_ character: Character) -> String {
        let value = String(character)
        if character.isNumber { return "<mn>\(value)</mn>" }
        if character.isLetter { return "<mi>\(value)</mi>" }
        if "+−-=<>()[].,|/:'".contains(character) { return "<mo>\(escape(value))</mo>" }
        return "<mtext>\(value.replacingOccurrences(of: "&", with: "&amp;"))</mtext>"
    }

    private func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    func html(display: Bool) -> String {
        var parser = self
        let content = parser.parseSequence()
        return "<math xmlns='http://www.w3.org/1998/Math/MathML' display='\(display ? "block" : "inline")'><mrow>\(content)</mrow></math>"
    }
}

// Display compatibility for saved answers that predate the LaTeX delimiter requirement.
// Only recognize explicit fractions; never infer formulas from ordinary words.
enum AnswerMathFormatting {
    static func prepare(_ text: String) -> String {
        let protected = try! NSRegularExpression(pattern: #"(?s)\$\$.*?\$\$|\$[^$]*\$|\\\[.*?\\\]|\\\(.*?\\\)|`[^`]*`"#)
        var result = ""
        var cursor = text.startIndex
        for match in protected.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            result += fractions(String(text[cursor..<range.lowerBound]))
            result += text[range]
            cursor = range.upperBound
        }
        result += fractions(String(text[cursor...]))
        return result
    }

    private static func fractions(_ text: String) -> String {
        let regex = try! NSRegularExpression(pattern: #"\\(?:dfrac|tfrac|frac)\b|(?<![A-Za-z0-9_/])(-?[0-9]+)\s*/\s*([0-9]+)(?![A-Za-z0-9_/])"#)
        var result = ""
        var cursor = text.startIndex
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text), range.lowerBound >= cursor else { continue }
            var end = range.upperBound
            let formula: String
            if match.range(at: 1).location != NSNotFound,
               let numerator = Range(match.range(at: 1), in: text), let denominator = Range(match.range(at: 2), in: text) {
                formula = "\\frac{\(text[numerator])}{\(text[denominator])}"
            } else {
                var complete = true
                for _ in 0..<2 {
                    while end < text.endIndex && text[end].isWhitespace { end = text.index(after: end) }
                    guard end < text.endIndex && text[end] == "{" else { complete = false; break }
                    var depth = 0
                    repeat {
                        if text[end] == "{" { depth += 1 }
                        if text[end] == "}" { depth -= 1 }
                        end = text.index(after: end)
                    } while end < text.endIndex && depth > 0
                    if depth != 0 { complete = false; break }
                }
                guard complete else { continue }
                formula = String(text[range.lowerBound..<end])
            }
            result += text[cursor..<range.lowerBound]
            result += "$" + formula + "$"
            cursor = end
        }
        return result + text[cursor...]
    }
}
