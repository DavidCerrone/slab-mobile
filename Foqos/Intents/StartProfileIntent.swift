import AppIntents
import SwiftData

struct StartProfileIntent: LiveActivityIntent {
  @Dependency(key: "ModelContainer")
  private var modelContainer: ModelContainer

  @MainActor
  private var modelContext: ModelContext {
    return modelContainer.mainContext
  }

  @Parameter(title: "Profile") var profile: BlockedProfileEntity

  @Parameter(title: "Duration minutes (Optional)") var durationInMinutes: Int?

  static var title: LocalizedStringResource = "Start Slab Profile"

  static var parameterSummary: some ParameterSummary {
    Summary("Start \(\.$profile)") {
      \.$durationInMinutes
    }
  }

  static var description = IntentDescription(
    "Start a Slab blocking profile. Optionally specify a timer duration in minutes (15-1440)."
  )

  @MainActor
  func perform() async throws -> some IntentResult {
    StrategyManager.shared.startSessionFromBackground(
      profile.id,
      context: modelContext,
      durationInMinutes: durationInMinutes
    )

    return .result()
  }
}
