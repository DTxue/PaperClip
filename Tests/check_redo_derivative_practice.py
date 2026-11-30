"""Run the production generation pipeline against deterministic HTTP responses."""
from pathlib import Path
import subprocess
import tempfile
import json
from fractions import Fraction

root = Path(__file__).resolve().parents[1]
source = (root / "PaperClip/RedoCollection/RedoDerivativeService.swift").read_text()
source = source[source.index("struct DerivativeItem:"):len(source)]
renderer = (root / "PaperClip/RedoMistakeMathView.swift").read_text()
renderer = renderer[renderer.index("private enum MarkdownMathHTML"):]
stubs = '''import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
enum RedoCollectionAIProvider { case doubao, deepseek }
struct RedoCollectionAIConfiguration { var apiKey: String; var baseURL: String; var model: String }
enum RedoCollectionServiceError: LocalizedError {
 case message(String)
 var errorDescription: String? { if case .message(let s) = self { return s }; return nil }
}
'''
checks = r'''
final class MockProtocol: URLProtocol {
    static var calls = 0
    static var mode = "success"
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Self.calls += 1
        var bytes = request.httpBody ?? Data()
        if bytes.isEmpty, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let size = stream.read(&buffer, maxLength: buffer.count)
                if size <= 0 { break }
                bytes.append(contentsOf: buffer.prefix(size))
            }
        }
        let body = try! JSONSerialization.jsonObject(with: bytes) as! [String: Any]
        let messages = body["messages"] as! [[String: String]]
        let instruction = messages[0]["content"]!
        precondition(instruction.contains(#"{"answer":"$\\frac{1}{2}$"}"#), "JSON example must escape LaTeX backslashes")
        let input = try! JSONSerialization.jsonObject(with: Data(messages[1]["content"]!.utf8)) as! [String: Any]
        var result: [String: Any]
        if instruction.contains("分析原题") {
            result = ["supported": Self.mode != "unsupported", "reason": "缺材料", "skill": "介词后动名词", "task": "选择动词形式", "difficulty": "初一"]
        } else if instruction.contains("生成一道") {
            if ["wrong", "typeDrift", "typeReview", "irrelevant", "visual", "story"].contains(Self.mode), let attempt = input["attempt"] as? Int, attempt > 0 {
                precondition(!(input["previousRejection"] as? String ?? "").isEmpty, "Retry must receive rejection feedback")
            }
            let math = ["calculation", "recover"].contains(Self.mode)
            let valid = #"请计算下列各式，并写出必要的步骤：$\frac{1}{2\times4}+\frac{1}{3\times5}$。"#
            var stem = math ? valid : Self.mode == "story" ? "在班级数学文化节中，主持人给出下面这道计算题：1/(2×4)+1/(3×5)。本题为计算题，无选项。" : Self.mode == "visual" ? "如图所示，求长度" : "She is good at ___ (swim)."
            if Self.mode == "recover" {
                if input["attempt"] as? Int == 0 { stem = "在班级数学文化节中，计算：$1+2$。" }
                else { precondition((input["previousRejection"] as? String ?? "").contains("叙事情境")) }
            }
            result = ["stem": stem, "answer": math ? #"$\frac{23}{120}$"# : "swimming", "explanation": math ? #"通分得到 $\frac{15+8}{120}=\frac{23}{120}$。"# : "介词后接动名词。"]
        } else if instruction.contains("独立解答") {
            precondition(input["answer"] == nil && input["skill"] == nil, "Independent solver must not see proposed answer or skill")
            let math = ["calculation", "recover"].contains(Self.mode)
            result = ["supported": true, "answer": math ? #"$\frac{23}{120}$"# : "swimming", "reasoning": "at 是介词", "skill": "介词后动名词", "type": math ? "计算题" : Self.mode == "typeDrift" ? "应用题" : "填空题"]
        } else {
            precondition(input["independentAnswer"] != nil && input["targetSkill"] != nil)
            result = ["sameType": Self.mode != "typeReview", "relevant": Self.mode != "irrelevant", "correct": Self.mode != "wrong", "complete": true, "unambiguous": true, "noVisuals": true, "evidence": "独立答案一致且考点相符"]
        }
        if ["missingOnce", "alwaysMissing"].contains(Self.mode), instruction.contains("严格审题"), (Self.mode == "alwaysMissing" || messages.count == 2) { result.removeValue(forKey: "sameType") }
        if Self.mode == "partialMalformed", instruction.contains("生成一道"), (input["attempt"] as? Int ?? 0) > 0 { result.removeValue(forKey: "stem") }
        var text = String(decoding: try! JSONSerialization.data(withJSONObject: result), as: UTF8.self)
        if Self.mode == "escapeOnce", instruction.contains("生成一道"), messages.count == 2 {
            text = #"{"stem":"Compute $\frac{1}{2}$", "answer":"1", "explanation":"test"}"#
        }
        let finish = Self.mode == "truncatedOnce" && instruction.contains("生成一道") && messages.count == 2 ? "length" : "stop"
        let data = try! JSONSerialization.data(withJSONObject: ["choices": [["finish_reason": finish, "message": ["content": Self.mode == "wrapped" ? "以下是结果：\n```json\n" + text + "\n```\n说明结束。" : "```json\n" + text + "\n```"]]]])
        client!.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client!.urlProtocol(self, didLoad: data)
        client!.urlProtocolDidFinishLoading(self)
    }
}
@main struct Check {
    static func generate(_ count: Int = 1, excluding: [String] = [], type: String = "填空题") async throws -> [DerivativeItem] {
        try await DerivativeService.generate(source: type == "计算题" ? #"计算：$\frac{1}{1\times3}+\frac{1}{2\times4}$。"# : "He is interested in ___ (read).", subject: type == "计算题" ? "数学" : "英语", grade: "初一", type: type, count: count, excluding: excluding, provider: .deepseek, config: RedoCollectionAIConfiguration(apiKey: "test", baseURL: "https://test.invalid", model: "test"), progress: { _ in })
    }
    static func main() async throws {
        URLProtocol.registerClass(MockProtocol.self)
        precondition(DerivativePolicy.needsVisual("如图所示"))
        precondition(DerivativePolicy.needsVisual("Use the diagram below"))
        precondition(DerivativePolicy.needsVisual("![图](example.png)"))
        precondition(!DerivativePolicy.needsVisual("计算 2 + 3"))
        precondition(!DerivativePolicy.needsVisual("He enjoys reading."))
        precondition(!DerivativePolicy.isNew("Hello, WORLD!", excluding: ["hello world"]))
        precondition(!DerivativePolicy.matchesCalculationForm("在班级数学文化节中，计算：$1+2$。本题为计算题。"))
        precondition(DerivativePolicy.matchesCalculationForm(#"计算：$\frac{1}{2\times4}+\frac{1}{3\times5}$。"#))
        precondition(!DerivativePolicy.hasFormattedMath("计算：1/(2×4)"))
        precondition(!DerivativePolicy.hasFormattedMath(#"答案 \frac{1}{8}"#))
        precondition(DerivativePolicy.hasFormattedMath(#"答案 \(\frac{1}{8}\)"#))
        precondition(DerivativePolicy.matchesCalculationForm(#"请计算下列各式，并写出必要的步骤：$\frac{1}{2\times4}+\frac{1}{3\times5}$。"#), "Valid calculation instructions must not be rejected")
        let items = try await generate()
        precondition(items.count == 1 && MockProtocol.calls == 4)
        precondition(items[0].reviewEvidence != nil && items[0].independentAnswer == "swimming")
        let batch = DerivativeBatch(provider: "test", model: "test", source: "original", items: items)
        let encoded = try JSONEncoder().encode([batch])
        let restored = try JSONDecoder().decode([DerivativeBatch].self, from: encoded)
        precondition(restored[0].items[0].id == items[0].id && restored[0].source == "original")
        for mode in ["unsupported", "visual", "irrelevant", "wrong", "typeDrift", "typeReview"] {
            MockProtocol.mode = mode; MockProtocol.calls = 0
            do { _ = try await generate(); fatalError("Rejected case was accepted: " + mode) }
            catch {
                precondition(MockProtocol.calls <= 6)
                if mode == "wrong" { precondition(error.localizedDescription.contains("答案或解析未通过复核")) }
                if mode == "typeDrift" { precondition(error.localizedDescription.contains("题型不一致")) }
            }
        }
        MockProtocol.mode = "success"; MockProtocol.calls = 0
        do { _ = try await generate(excluding: [items[0].stem]); fatalError("Repeated question accepted") }
        catch { precondition(MockProtocol.calls == 4) }
        MockProtocol.calls = 0
        let partial = try await generate(2)
        precondition(partial.count == 1 && MockProtocol.calls == 7, "Return only accepted unique questions")
        MockProtocol.calls = 0
        do { _ = try await generate(11); fatalError("Invalid count accepted") }
        catch { precondition(MockProtocol.calls == 0) }
        MockProtocol.mode = "calculation"
        let calculations = try await generate(type: "计算题")
        precondition(calculations.count == 1 && calculations[0].stem.contains("frac"))
        precondition(!DerivativePolicy.matchesCalculationForm("At a school festival, calculate $1+2$."))
        MockProtocol.mode = "recover"; MockProtocol.calls = 0
        let recovered = try await generate(type: "计算题")
        precondition(recovered.count == 1 && MockProtocol.calls == 5, "Retry must correct the rejected narrative")
        MockProtocol.mode = "story"
        do { _ = try await generate(type: "计算题"); fatalError("Calculation was replaced with a story problem") }
        catch { }
        MockProtocol.mode = "wrapped"
        let wrapped = try await generate()
        precondition(wrapped.count == 1, "A complete JSON object surrounded by prose must decode")
        for mode in ["missingOnce", "escapeOnce", "truncatedOnce"] {
            MockProtocol.mode = mode; MockProtocol.calls = 0
            let repaired = try await generate()
            precondition(repaired.count == 1 && MockProtocol.calls == 5, "Schema/escaping/truncation must retry once: " + mode)
        }
        MockProtocol.mode = "alwaysMissing"; MockProtocol.calls = 0
        do { _ = try await generate(); fatalError("Missing review flag was defaulted to pass") }
        catch { precondition(error.localizedDescription.contains("sameType") && error.localizedDescription.contains("答案与相关性复核")) }
        MockProtocol.mode = "partialMalformed"
        let retained = try await generate(2)
        precondition(retained.count == 1, "Later malformed responses must not discard an already verified item")
        MockProtocol.mode = "wrong"; MockProtocol.calls = 0
        let originalSum = #"$\frac{1}{1\times3}+\frac{1}{2\times4}+\frac{1}{3\times5}+\cdots+\frac{1}{97\times99}+\frac{1}{98\times100}$"#
        let sums = try await DerivativeService.generate(source: originalSum, subject: "数学", grade: "初二", type: "计算题", count: 2, excluding: [], provider: .doubao, config: RedoCollectionAIConfiguration(apiKey: "", baseURL: "", model: ""), progress: { _ in })
        precondition(sums.count == 2 && MockProtocol.calls == 0, "Screenshot sum must generate verified calculations without AI")
        let sameSumFewerTerms = #"计算：$\frac{1}{1\times3}+\frac{1}{2\times4}+\frac{1}{3\times5}+\dots+\frac{1}{98\times100}$"#
        precondition(!DerivativePolicy.isNew(sameSumFewerTerms, excluding: [originalSum]), "Same series with a different ellipsis layout was accepted as new")
        let bracedFactors = #"计算：\[\dfrac{1}{{1}\cdot{3}}+\dfrac{1}{{2}\cdot{4}}+\dfrac{1}{{3}\cdot{5}}+\ldots+\dfrac{1}{{98}\cdot{100}}\]"#
        precondition(TelescopingPractice.recognize(bracedFactors) == TelescopingPractice.recognize(originalSum))
        precondition(!DerivativePolicy.isNew(bracedFactors, excluding: [originalSum]))
        let changedEnd = sameSumFewerTerms.replacingOccurrences(of: "98\\times100", with: "96\\times98")
        precondition(DerivativePolicy.isNew(changedEnd, excluding: [originalSum]))
        precondition(!DerivativePolicy.isNew("请用裂项法计算：" + sameSumFewerTerms, excluding: [originalSum]))
        MockProtocol.calls = 0
        let alternativeSums = try await DerivativeService.generate(source: sameSumFewerTerms, subject: "数学", grade: "初二", type: "计算题", count: 10, excluding: sums.map(\.stem), provider: .doubao, config: RedoCollectionAIConfiguration(apiKey: "", baseURL: "", model: ""), progress: { _ in })
        precondition(alternativeSums.count == 10 && MockProtocol.calls == 0, "Alternate ellipsis notation must use the local template")
        let alternatives = alternativeSums.map { TelescopingPractice.recognize($0.stem)! }
        precondition(Set(alternatives.map(\.start)).count == 10 && Set(alternatives.map(\.end)).count == 10)
        precondition(alternatives.allSatisfy { $0.start != 1 && $0.end != 98 })
        let recognized = TelescopingPractice.recognize(originalSum)!
        precondition(recognized == TelescopingPractice.Series(start: 1, end: 98, gap: 2))
        precondition(TelescopingPractice.recognize(originalSum + "+1") == nil, "Never match only a subexpression")
        precondition(TelescopingPractice.recognize(originalSum.replacingOccurrences(of: "97\\times99", with: "97\\times100")) == nil, "Inconsistent gaps must not use the template")
        let nextSums = try TelescopingPractice.generate(source: originalSum, count: 10, excluding: sums.map(\.stem))!
        precondition(nextSums.count == 10)
        let oldSeries = sums.map { TelescopingPractice.recognize($0.stem)! }
        for item in sums + nextSums {
            let series = TelescopingPractice.recognize(item.stem)!
            precondition(series.gap == 2 && series != recognized)
            precondition(DerivativePolicy.matchesCalculationForm(item.stem))
            precondition([item.stem, item.answer, item.explanation].allSatisfy(DerivativePolicy.hasFormattedMath))
            precondition(item.verificationMethod == "exact-telescoping-v1")
            for text in [item.stem, item.answer, item.explanation] {
                let html = MarkdownMathHTML.render(text, fontSize: 17)
                precondition(html.contains("<mfrac>") && !html.contains("\\frac"), "Generated stem, answer and explanation must render fractions")
            }
        }
        precondition(nextSums.allSatisfy { !oldSeries.contains(TelescopingPractice.recognize($0.stem)!) })
        var evidence: [[String: Int64]] = []
        for gap in 1...2 {
            for start in [1, 2, 20, 99, 194] {
                for end in [7, 50, 98, 150, 200] where end >= start + 5 {
                    let series = TelescopingPractice.Series(start: start, end: end, gap: gap)
                    let answer = TelescopingPractice.directSum(series)
                    precondition(answer == TelescopingPractice.telescopedSum(series))
                    evidence.append(["start": Int64(start), "end": Int64(end), "gap": Int64(gap), "numerator": answer.numerator, "denominator": answer.denominator])
                }
            }
        }
        if CommandLine.arguments.count > 1 { try JSONSerialization.data(withJSONObject: evidence).write(to: URL(fileURLWithPath: CommandLine.arguments[1])) }
        let cancelled = Task { () throws -> [DerivativeItem] in
            withUnsafeCurrentTask { $0?.cancel() }
            return try await generate()
        }
        do { _ = try await cancelled.value; fatalError("Cancellation ignored") }
        catch is CancellationError { }
        print("PASS: visual eligibility, independent solve, relevance/correctness rejection, duplicate filtering, bounded partial results, persistence, count limits, cancellation, strict calculation form/type, ordinary instructions, rejection feedback and recovery, wrapped JSON, schema/escape/truncation retry, missing flags rejected, partial retention, screenshot template with zero AI calls, exact arithmetic, regeneration without repeats, equivalent ellipsis/braced forms, batch parameter diversity")
    }
}
'''
with tempfile.TemporaryDirectory(prefix="redo-derivative-") as folder:
    main = Path(folder) / "check.swift"
    main.write_text(stubs + source + renderer + checks)
    binary = Path(folder) / "check"
    subprocess.run(["swiftc", "-parse-as-library", str(main), "-o", str(binary)], check=True)
    evidence = Path(folder) / "fractions.json"
    subprocess.run([str(binary), str(evidence)], check=True)
    for record in json.loads(evidence.read_text()):
        expected = sum((Fraction(1, n * (n + record["gap"])) for n in range(record["start"], record["end"] + 1)), Fraction())
        assert Fraction(record["numerator"], record["denominator"]) == expected, record
    print("PASS: independent Python Fraction verification of template answers across boundary values")
