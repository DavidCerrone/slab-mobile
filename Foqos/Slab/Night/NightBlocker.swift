import ManagedSettings

/// Night shields live in their own store. iOS combines stores, so ending a Slab Tap session can't
/// lift a Night block, and the other way round.
enum NightBlocker {
  private static let store = ManagedSettingsStore(named: .init("slabNight"))

  static func activate(_ config: NightConfig) {
    let selection = config.selection
    store.shield.applications =
      selection.applicationTokens.isEmpty ? nil : selection.applicationTokens
    store.shield.applicationCategories =
      selection.categoryTokens.isEmpty ? nil : .specific(selection.categoryTokens)
    store.shield.webDomains = selection.webDomainTokens.isEmpty ? nil : selection.webDomainTokens
    store.shield.webDomainCategories =
      selection.categoryTokens.isEmpty ? nil : .specific(selection.categoryTokens)
    store.webContent.blockedByFilter =
      config.domains.isEmpty
      ? nil : .specific(Set(config.domains.map { WebDomain(domain: $0) }))
    store.application.denyAppRemoval = config.enableStrictMode ? true : nil
  }

  static func deactivate() {
    store.clearAllSettings()
  }
}
