import CryptoKit
import Foundation

/// Every release's Simeon.zip is signed on the owner's Mac (tools/release/release_key.mjs), and an update is only
/// installed when its signature is good: someone who got into the GitHub or Vercel account couldn't put their own
/// code on an installed copy through an update. (A first install, with the curl line or the disk image, trusts GitHub
/// and getsimeon.com alone: docs/features.md, Signed releases.) What's signed is "Simeon.zip|<tag>|<SHA-256 of the zip>", so an older
/// release can't be put up again as the newest one.
enum ReleaseSignature {
    /// The public half of the release key (tools/release/simeon-release.pub). SIMEON_RELEASE_PUB stands in, in a test.
    nonisolated static var publicKey: String {
        ProcessInfo.processInfo.environment["SIMEON_RELEASE_PUB"] ?? "W4fnoh0WohEyiDy3rQ72On+jBqT1h0XILwOmSLR1Smk="
    }

    nonisolated static func message(zip: Data, tag: String) -> Data {
        let hex = SHA256.hash(data: zip).map { String(format: "%02x", $0) }.joined()
        return Data("Simeon.zip|\(tag)|\(hex)".utf8)
    }

    /// Is this the zip the owner signed, for this release?
    nonisolated static func valid(zip: Data, tag: String, signature: String) -> Bool {
        guard let raw = Data(base64Encoded: publicKey), raw.count == 32,
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw),
              let sig = Data(base64Encoded: signature.trimmingCharacters(in: .whitespacesAndNewlines)), sig.count == 64
        else { return false }
        return key.isValidSignature(sig, for: message(zip: zip, tag: tag))
    }
}
