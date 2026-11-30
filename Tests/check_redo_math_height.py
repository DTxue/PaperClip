"""Verify production WebKit height measurement shrinks and grows with formula content."""
from pathlib import Path
import re
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
source = (root / "PaperClip/RedoMistakeMathView.swift").read_text()
measurement = re.search(r'webView.evaluateJavaScript\("([^"]*getBoundingClientRect[^\"]*)"\)', source).group(1)
renderer = source[source.index("private enum MarkdownMathHTML"):]
harness = r'''
final class HeightCheck: NSObject, WKNavigationDelegate {
    let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 340, height: 900))
    func start() {
        view.navigationDelegate = self
        view.loadHTMLString(MarkdownMathHTML.render("40270", fontSize: 17), baseURL: nil)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        measure { first in
            precondition(first > 0 && first < 80, "Short answer retained viewport height")
            self.view.evaluateJavaScript("document.body.innerHTML = '<p>40270</p>'.repeat(100)") { _, error in
                precondition(error == nil)
                self.measure { expanded in
                    precondition(expanded > 900, "Long explanation did not expand")
                    self.view.frame.size.height = expanded
                    self.view.evaluateJavaScript("document.body.innerHTML = '<p>40270</p>'") { _, error in
                        precondition(error == nil)
                        self.measure { shrunk in
                            precondition(shrunk > 0 && shrunk < 80, "Height failed to shrink after long content")
                            print("PASS: production WebKit measurement shrinks short answers, grows long explanations, and shrinks again")
                            exit(0)
                        }
                    }
                }
            }
        }
    }
    func measure(_ complete: @escaping (CGFloat) -> Void) {
        view.evaluateJavaScript(MEASUREMENT) { value, error in
            precondition(error == nil)
            complete(CGFloat(value as! Double))
        }
    }
}
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let check = HeightCheck()
check.start()
DispatchQueue.main.asyncAfter(deadline: .now() + 20) { fatalError("WebKit height check timed out") }
app.run()
'''.replace("MEASUREMENT", '#"' + measurement + '"#')
with tempfile.TemporaryDirectory(prefix="redo-height-") as folder:
    main = Path(folder) / "main.swift"
    main.write_text("import Cocoa\nimport WebKit\n" + renderer + harness)
    subprocess.run(["swift", str(main)], check=True, timeout=30)
