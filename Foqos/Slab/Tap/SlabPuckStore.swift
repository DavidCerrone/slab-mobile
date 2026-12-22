import SwiftUI

/// A paired Slab Tap puck and the blocking mode it controls.
struct SlabPuck: Codable, Equatable, Identifiable {
  let id: SlabTapID
  var name: String
  var profileId: UUID
}

final class SlabPuckStore: ObservableObject {
  static let shared = SlabPuckStore()

  private static let key = "slabPucks"

  @Published private(set) var pucks: [SlabPuck] {
    didSet {
      if let data = try? JSONEncoder().encode(pucks) { defaults.set(data, forKey: Self.key) }
    }
  }

  private let defaults: UserDefaults

  init(defaults: UserDefaults = UserDefaults(suiteName: NightStore.appGroup)!) {
    self.defaults = defaults
    pucks =
      defaults.data(forKey: Self.key)
      .flatMap { try? JSONDecoder().decode([SlabPuck].self, from: $0) } ?? []
  }

  func puck(with id: SlabTapID) -> SlabPuck? { pucks.first { $0.id == id } }

  func pucks(for profileId: UUID) -> [SlabPuck] { pucks.filter { $0.profileId == profileId } }

  func save(_ puck: SlabPuck) {
    if let index = pucks.firstIndex(where: { $0.id == puck.id }) {
      pucks[index] = puck
    } else {
      pucks.append(puck)
    }
  }

  func remove(_ puck: SlabPuck) {
    pucks.removeAll { $0.id == puck.id }
  }
}
