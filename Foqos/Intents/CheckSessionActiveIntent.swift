import AppIntents
import SwiftData

struct CheckSessionActiveIntent: AppIntent {
  @Dependency(key: "ModelContainer")
  private var modelContainer: ModelContainer

  @MainActor
  private var modelContext: ModelContext {
    return modelContainer.mainContext
  }

  static var title: LocalizedStringResource = "Check if Slab Session is Active"
  static var description = IntentDescription(
    "Check if any Slab blocking session is currently active and return true or false. Useful for automation and shortcuts."
  )

  static var openAppWhenRun: Bool = false

  @MainActor
  func perform() async throws -> some IntentResult & ReturnsValue<Bool> & ProvidesDialog {
    let strategyManager = StrategyManager.shared

    // Load the active session (this syncs scheduled sessions)
    strategyManager.loadActiveSession(context: modelContext)

    // Check if there's an active blocking session that is NOT on a break
    let isActive = strategyManager.isBlocking && !strategyManager.isBreakActive

    let dialogMessage =
      isActive
      ? "A Slab session is currently active."
      : "No Slab session is active."

    return .result(
      value: isActive,
      dialog: .init(stringLiteral: dialogMessage)
    )
  }
}
