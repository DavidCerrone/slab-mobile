import SwiftData
import SwiftUI

/// Scans a puck and hands its ID to `StrategyManager`.
final class SlabTapScanner: ObservableObject {
  @Published var message: String?

  private let scanner = NFCScannerUtil()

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
