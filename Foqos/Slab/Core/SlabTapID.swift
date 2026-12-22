import Foundation

/// The identity stored on a Slab Tap puck: one NDEF URI record holding 8 hex digits.
/// Pucks are matched on this value, never on the tag's hardware UID.
///
/// Pucks are written as `https://davidcerrone.com/tap/<id>`, because iOS only offers to open an app
/// from the Lock Screen or Home Screen for a web link the app is associated with. The original
/// `slab://tap/<id>` form is still read, but only works from inside the app.
struct SlabTapID: Codable, Hashable, Sendable {
  static let webHost = "davidcerrone.com"

  let value: String

  init?(_ value: String) {
    guard value.count == 8, value.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
    self.value = value.uppercased()
  }

  init?(url: URL) {
    guard url.query() == nil, url.fragment() == nil, url.user() == nil, url.port == nil
    else { return nil }
    let parts = url.pathComponents.filter { $0 != "/" }

    switch (url.scheme?.lowercased(), url.host()?.lowercased()) {
    case ("https", Self.webHost):
      guard parts.count == 2, parts[0] == "tap" else { return nil }
      self.init(parts[1])
    case ("slab", "tap"):
      guard parts.count == 1 else { return nil }
      self.init(parts[0])
    default:
      return nil
    }
  }

  init?(urlString: String) {
    guard let url = URL(string: urlString) else { return nil }
    self.init(url: url)
  }

  static func random() -> SlabTapID {
    SlabTapID(String(format: "%08X", UInt32.random(in: .min ... .max)))!
  }

  /// The exact string written to the tag.
  var tagURLString: String { "https://\(Self.webHost)/tap/\(value)" }

  /// The puck's identity inside the app, whichever form its tag uses. Also the session tag.
  var urlString: String { "slab://tap/\(value)" }
}
