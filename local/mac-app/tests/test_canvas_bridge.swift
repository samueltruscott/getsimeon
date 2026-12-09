// The Canvas export's plumbing, without Canvas and without an account.
//
// A blank page served as https://fake.instructure.com/ stands in for Canvas. The three
// scripts the app injects there are the real ones — canvas-bridge.js from this app,
// JSZip and mapper.js from extension/ — so this checks that the extension's code still
// loads and answers here, and that the two bespoke pieces of the bridge work: catching
// the zip on its way to a download, and fetching a file that is not on Canvas.
import AppKit
import WebKit

var failures = 0
func ok(_ label: String, _ cond: Bool, _ detail: String = "") {
    print(cond ? "  PASS  \(label)\(detail.isEmpty ? "" : "  → " + detail)"
               : "  FAIL  \(label)\(detail.isEmpty ? "" : "  → " + detail)")
    if !cond { failures += 1 }
}

let repoRoot = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "../.."
let appRes = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "Resources"

final class Harness: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    let world = WKContentWorld.world(name: "simeon")
    var web: WKWebView!
    var messages: [[String: Any]] = []
    var zipBytes = Data()
    var zipName = ""
    var loaded = false

    override init() {
        super.init()
        let cfg = WKWebViewConfiguration()
        cfg.userContentController.add(self, contentWorld: world, name: "simeon")
        web = WKWebView(frame: .init(x: 0, y: 0, width: 800, height: 600), configuration: cfg)
        web.navigationDelegate = self
        web.loadHTMLString("<html><body>fake canvas</body></html>",
                           baseURL: URL(string: "https://fake.instructure.com/")!)
    }

    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { loaded = true }

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let body = m.body as? [String: Any] else { return }
        messages.append(body)
        switch body["kind"] as? String {
        case "zipStart":
            zipBytes = Data(); zipName = (body["file"] as? String) ?? ""
        case "zipChunk":
            if let s = body["data"] as? String, let d = Data(base64Encoded: s) { zipBytes.append(d) }
        case "fetchExternal":
            // answer it the way the app does: fetch with no cookies, hand back base64
            let id = (body["id"] as? Int) ?? 0
            let url = (body["url"] as? String) ?? ""
            let data = (try? Data(contentsOf: URL(string: url)!)) ?? Data()
            let resp: [String: Any] = data.isEmpty ? ["ok": false]
                : ["ok": true, "base64": data.base64EncodedString(), "contentType": "text/plain"]
            web.callAsyncJavaScript("window.__simeonReply(id, resp);",
                                    arguments: ["id": id, "resp": resp],
                                    in: nil, in: world) { _ in }
        default: break
        }
    }

    func run(_ js: String) -> Any? {
        var out: Any?, done = false
        web.evaluateJavaScript(js, in: nil, in: world) { r in
            if case .success(let v) = r { out = v }
            if case .failure(let e) = r { print("       js error: \(e.localizedDescription)") }
            done = true
        }
        spin(while: { !done })
        return out
    }

    func spin(while cond: () -> Bool, limit: TimeInterval = 20) {
        let until = Date().addingTimeInterval(limit)
        while cond() && Date() < until {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let h = Harness()
h.spin(while: { !h.loaded })
guard h.loaded else { print("  FAIL  the fake Canvas page never loaded"); exit(1) }

print("Injecting the extension's own scripts:")
var injected = true
for path in ["\(appRes)/canvas-bridge.js",
             "\(repoRoot)/extension/lib/jszip.min.js",
             "\(repoRoot)/extension/mapper.js"] {
    guard let src = try? String(contentsOfFile: path, encoding: .utf8) else {
        ok("reads \(path)", false); injected = false; continue
    }
    // as the app does it: ending on a value, never undefined (macOS 14's async API traps on that)
    let back = h.run(src + "\n;0;")
    ok("injected \(URL(fileURLWithPath: path).lastPathComponent), ending on a value", (back as? Int) == 0, "\(src.count) chars")
}
guard injected else { exit(1) }

ok("the bridge announced itself", h.messages.contains { ($0["kind"] as? String) == "ready" })
ok("JSZip came with it", (h.run("typeof JSZip") as? String) == "function")
ok("mapper.js ran", (h.run("window.__simeonMapper === true") as? Bool) == true)
ok("…and did not trip over chrome.storage", (h.run("typeof chrome.storage.local.set") as? String) == "function")

print("\nAsking mapper.js something, the way the app does:")
_ = h.run("window.__ping = null; window.__simeonAsk({type:'SIMEON_PING'}).then(r => window.__ping = r); void 0;")
h.spin(while: { h.run("window.__ping === null") as? Bool == true })
ok("SIMEON_PING is answered", (h.run("window.__ping && window.__ping.ok === true") as? Bool) == true)
ok("…from Canvas's own origin", (h.run("window.__ping && window.__ping.host") as? String) == "fake.instructure.com")

print("\nThe finished zip, on its way to a download:")
// real zip bytes, control characters and all — a base64 round trip that only works
// for printable text would not prove much
let payload = Array("PK\u{3}\u{4} pretend this is a course export".utf8)
_ = h.run("""
  (() => {
    const bytes = new Uint8Array([\(payload.map(String.init).joined(separator: ","))]);
    const blob = new Blob([bytes], {type:'application/zip'});
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = 'Simeon - BE999 Test.zip';
    a.click();
  })();
""")
h.spin(while: { !h.messages.contains { ($0["kind"] as? String) == "zipEnd" } })
ok("the app is handed the bytes, not the browser",
   h.messages.contains { ($0["kind"] as? String) == "zipEnd" })
ok("…with the filename mapper.js chose", h.zipName == "Simeon - BE999 Test.zip", h.zipName)
ok("…and every byte of it", Array(h.zipBytes) == payload,
   "\(h.zipBytes.count) of \(payload.count) bytes")

print("\nWhat mapper.js says, all of it:")
_ = h.run("chrome.runtime.sendMessage({type:'SIMEON_EVENT', to: 1, id: 2, kind:'progress', text:'Downloading files (3/9)…', step:'files', done:3, total:9, failed:1}); chrome.runtime.sendMessage({type:'SIMEON_EVENT', kind:'done', name:'x', file:'x.zip', problems:{files_failed:2, summary:'Part of the course is missing'}}); void 0;")
h.spin(while: { !h.messages.contains { ($0["kind"] as? String) == "done" } })
let prog = h.messages.first { ($0["kind"] as? String) == "progress" } ?? [:]
ok("a step goes to the app with its numbers, so it's worded there", (prog["step"] as? String) == "files" && (prog["total"] as? Int) == 9 && (prog["failed"] as? Int) == 1, "\(prog)")
let doneMsg = h.messages.first { ($0["kind"] as? String) == "done" } ?? [:]
ok("…and a done its problems (D-2)", ((doneMsg["problems"] as? [String: Any])?["files_failed"] as? Int) == 2, "\(doneMsg)")

print("\nAn ordinary link still clicks:")
_ = h.run("window.__clicked = false; const b = document.createElement('a'); b.href='https://example.com/'; b.onclick = e => { e.preventDefault(); window.__clicked = true; }; b.click();")
ok("a link with no blob behind it is left alone", (h.run("window.__clicked") as? Bool) == true)

print("\nA file that is not on Canvas:")
let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("simeon-external.txt")
try? "a publisher's PDF, pretend".write(to: tmp, atomically: true, encoding: .utf8)
_ = h.run("""
  window.__ext = null;
  chrome.runtime.sendMessage({type:'FETCH_EXTERNAL', url:'\(tmp.absoluteString)'},
    r => window.__ext = r && r.ok ? atob(r.base64) : 'FAILED');
""")
h.spin(while: { h.run("window.__ext === null") as? Bool == true })
ok("is fetched by the app and handed back",
   (h.run("window.__ext") as? String) == "a publisher's PDF, pretend",
   (h.run("window.__ext") as? String) ?? "nothing")
try? FileManager.default.removeItem(at: tmp)

forgetOwnDefaults()
print("\n" + (failures == 0 ? "ALL CANVAS BRIDGE TESTS PASSED" : "\(failures) FAILURE(S)"))
exit(failures == 0 ? 0 : 1)

// UserDefaults.standard, which the app's code uses, is this binary's own settings domain: forgotten, so no
// ~/Library/Preferences/<name>.plist is left behind (run.plist and harness.plist were, before the binaries had these names)
func forgetOwnDefaults() {
    let me = ProcessInfo.processInfo.processName
    UserDefaults.standard.removePersistentDomain(forName: me)
    CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
    try? FileManager.default.removeItem(atPath: NSHomeDirectory() + "/Library/Preferences/\(me).plist")
}
