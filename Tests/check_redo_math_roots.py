"""Exercise the production Markdown/MathML renderer with indexed roots."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
source = (root / "PaperClip/RedoMistakeMathView.swift").read_text()
renderer = source[source.index("private enum MarkdownMathHTML"):]
tests = r'''
func check(_ latex: String, _ expected: String) {
    let actual = MathMLParser(latex).html(display: false)
    guard actual.contains(expected) else {
        print("FAIL: \(latex)\nExpected: \(expected)\nActual: \(actual)")
        exit(1)
    }
}
check(#"\sqrt[3]{7}"#, "<mroot><mrow><mn>7</mn></mrow><mrow><mn>3</mn></mrow></mroot>")
check(#"\sqrt{5}"#, "<msqrt><mrow><mn>5</mn></mrow></msqrt>")
check(#"\sqrt [n+1]{x}"#, "<mroot><mrow><mi>x</mi></mrow><mrow><mi>n</mi><mo>+</mo><mn>1</mn></mrow></mroot>")
check(#"\sqrt[3]{\sqrt{7}}"#, "<mroot><mrow><msqrt><mrow><mn>7</mn></mrow></msqrt></mrow><mrow><mn>3</mn></mrow></mroot>")
check(#"\sqrt[\sqrt[3]{8}]{7}"#, "<mroot><mrow><mn>7</mn></mrow><mrow><mroot><mrow><mn>8</mn></mrow><mrow><mn>3</mn></mrow></mroot></mrow></mroot>")
check(#"\frac{1}{2}"#, "<mfrac><mrow><mn>1</mn></mrow><mrow><mn>2</mn></mrow></mfrac>")
check(#"x_1^2"#, "<msubsup><mi>x</mi><mn>1</mn><mn>2</mn></msubsup>")
check(#"\sqrt[3]{7}^2"#, "<msup><mroot><mrow><mn>7</mn></mrow><mrow><mn>3</mn></mrow></mroot><mn>2</mn></msup>")
check(#"[3]+\sqrt{5}"#, "<mo>[</mo><mn>3</mn><mo>]</mo><mo>+</mo><msqrt>")
let question = #"""
比较$2,\sqrt{5},\sqrt[3]{7}$的大小，正确的是（  ）
A. $2<\sqrt{5}<\sqrt[3]{7}$
B. $2<\sqrt[3]{7}<\sqrt{5}$
C. $\sqrt{5}<\sqrt[3]{7}<2$
D. $\sqrt[3]{7}<2<\sqrt{5}$
"""#
let html = MarkdownMathHTML.render(question, fontSize: 16)
precondition(html.components(separatedBy: "<mroot>").count - 1 == 5)
precondition(html.components(separatedBy: "<msqrt>").count - 1 == 5)
precondition(!html.contains("<mo>[</mo>"))
let bracketMath = MarkdownMathHTML.render(#"计算：\[\frac{1}{2\times4}+\frac{1}{3\times5}\]"#, fontSize: 16)
precondition(bracketMath.contains("<mfrac>"), "Bracket-delimited LaTeX was shown as raw text")
let parenthesisMath = MarkdownMathHTML.render(#"答案为 \(\frac{1}{8}\)。"#, fontSize: 16)
precondition(parenthesisMath.contains("<mfrac>"))
let scientific = MarkdownMathHTML.render(#"$1\leqslant|a|<10$，$a=4.027$，$n=4$"#, fontSize: 16)
precondition(scientific.contains("<mo>≤</mo>") && !scientific.contains("leqslant"), "Scientific notation explanation leaked a LaTeX command")
precondition(scientific.contains("<mn>4.027</mn>"), "A decimal must be one numeric token")
let legacyAnswer = MarkdownMathHTML.render(AnswerMathFormatting.prepare(#"答案：\frac{49}{100}，解析：\frac{1}{2}(1/3+1/4)。"#), fontSize: 16)
precondition(legacyAnswer.contains("<mfrac>"), "Answer fractions without math delimiters must render")
precondition(legacyAnswer.components(separatedBy: "<mfrac>").count - 1 == 4)
let standardAnswer = #"答案 $\frac{1}{2}$，由 \(\frac{2}{4}\) 得到。"#
precondition(AnswerMathFormatting.prepare(standardAnswer) == standardAnswer)
precondition(AnswerMathFormatting.prepare("2026/11/08 and/or `1/2`") == "2026/11/08 and/or `1/2`")
precondition(AnswerMathFormatting.prepare("结果为1/2。") == #"结果为$\frac{1}{2}$。"#)
let nestedAnswer = MarkdownMathHTML.render(AnswerMathFormatting.prepare(#"\frac{1}{\frac{2}{3}}"#), fontSize: 16)
precondition(nestedAnswer.components(separatedBy: "<mfrac>").count - 1 == 2)
print("PASS: question stem and four options; square/indexed/nested roots; fractions; subscripts and superscripts")
'''
with tempfile.TemporaryDirectory(prefix="redo-math-") as folder:
    main = Path(folder) / "main.swift"
    main.write_text("import Foundation\n" + renderer + tests)
    subprocess.run(["swift", str(main)], check=True)
