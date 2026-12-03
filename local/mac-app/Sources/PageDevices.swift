import SwiftUI
import CoreImage.CIFilterBuiltins

/// The study page's iPad & phone link and recovery code, as an open page tells the app (POST /devices, AskServer). They're
/// the page's: their keys live in its storage, and only it can seal and open the box on getsimeon.com. So Settings → iPad &
/// phone shows what the page says, and its buttons are asks the page picks up within a couple of seconds (`devicesNext`).
/// The link's address and the code are kept only in memory, and only shown when asked.
struct PageDevices: Equatable {
    var linkCan = false, linkOn = false, linkStatus = "", linkTone = "", linkURL = ""
    var recCan = false, recOn = false, recStatus = "", recTone = "", recCode = ""
    var busy = false

    init(_ j: [String: Any]) {
        let link = j["link"] as? [String: Any] ?? [:], rec = j["rec"] as? [String: Any] ?? [:]
        func str(_ d: [String: Any], _ k: String, _ max: Int = 200) -> String { String((d[k] as? String ?? "").prefix(max)) }
        linkCan = link["can"] as? Bool ?? false
        linkOn = link["on"] as? Bool ?? false
        linkStatus = str(link, "status"); linkTone = str(link, "tone", 10)
        // only Simeon's own phone page, with its id and key after the #
        let url = str(link, "url", 300)
        if url.range(of: #"^https://[a-z0-9.-]+/[A-Za-z0-9/_-]*#[A-Za-z0-9_-]{22}\.[A-Za-z0-9_-]{43}$"#, options: .regularExpression) != nil { linkURL = url }
        recCan = rec["can"] as? Bool ?? false
        recOn = rec["on"] as? Bool ?? false
        recStatus = str(rec, "status"); recTone = str(rec, "tone", 10)
        let code = str(rec, "code", 80)
        if code.range(of: #"^[A-Za-z0-9-]{8,80}$"#, options: .regularExpression) != nil { recCode = code }
        busy = j["busy"] as? Bool ?? false
    }

    /// A QR code of `text`, black on white, sharp at any size.
    static func qr(_ text: String) -> Image? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)),
              let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return Image(decorative: cg, scale: 2).interpolation(.none)
    }
}
