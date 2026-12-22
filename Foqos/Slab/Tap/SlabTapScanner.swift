import SwiftData
import SwiftUI

/// Scans a puck and hands its ID to `StrategyManager`.
final class SlabTapScanner: ObservableObject {
  @Published var message: String?

  private let scanner = NFCScannerUtil()

  /// Reads the ID from a tag that already has one, such as the tag inside a Slab Night.
  func readID(onSuccess: @escaping (SlabTapID) -> Void) {
    scanner.onTagScanned = { [weak self] tag in
      guard let id = tag.url.flatMap(SlabTapID.init(urlString:)) else {
        self?.message = "That tag doesn't have a Slab ID yet. Use Write Puck instead."
        return
      }
      if let existing = SlabPuckStore.shared.puck(with: id) {
        self?.message = "That tag is already paired as \(existing.name)."
        return
      }
      onSuccess(id)
    }
    scanner.onError = { [weak self] error in self?.message = error }
    scanner.scan(prompt: "Hold the top of your iPhone near the tag.")
  }

  func scan(strategyManager: StrategyManager, context: ModelContext) {
    scanner.onTagScanned = { [weak self] tag in
      guard let id = tag.url.flatMap(SlabTapID.init(urlString:)) else {
        self?.message = "That tag isn't a Slab Tap puck."
        return
      }
      self?.message = strategyManager.togglePuck(id, context: context)
    }
    scanner.onError = { [weak self] error in self?.message = error }
    scanner.scan(prompt: "Hold the top of your iPhone near your puck.")
  }
}
