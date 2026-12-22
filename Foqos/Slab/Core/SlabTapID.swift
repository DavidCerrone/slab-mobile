import Foundation

/// The identity stored on a Slab Tap puck: one NDEF URI record, `slab://tap/<8 hex digits>`.
/// Pucks are matched on this value, never on the tag's hardware UID.
struct SlabTapID: Codable, Hashable, Sendable {
  let value: String

  init?(_ value: String) {
    guard value.count == 8, value.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
    self.value = value.uppercased()
  }

  init?(url: URL) {
    guard url.scheme?.lowercased() == "slab", url.host()?.lowercased() == "tap",
      url.query() == nil, url.fragment() == nil
    else { return nil }
    let parts = url.pathComponents.filter { $0 != "/" }
    guard parts.count == 1 else { return nil }
    self.init(parts[0])
  }

  init?(urlString: String) {
    guard let url = URL(string: urlString) else { return nil }
    self.init(url: url)
  }

  static func random() -> SlabTapID {
    SlabTapID(String(format: "%08X", UInt32.random(in: .min ... .max)))!
  }

  /// The exact string written to the tag, also used as the session tag.
  var urlString: String { "slab://tap/\(value)" }
}
