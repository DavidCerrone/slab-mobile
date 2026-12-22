import CoreNFC
import Foundation

extension SlabTapID {
  /// The puck iOS read in the background, outside the app.
  ///
  /// Uses the tag's own record, not `webpageURL`: iOS only fills it in for a physical scan, so
  /// opening the same link from Safari or Messages gives nil.
  init?(scannedIn activity: NSUserActivity) {
    let ids = activity.ndefMessagePayload.records
      .filter { $0.typeNameFormat != .empty }
      .compactMap { $0.wellKnownTypeURIPayload() }
      .compactMap { SlabTapID(url: $0) }
    guard let id = ids.first else { return nil }
    self = id
  }
}
