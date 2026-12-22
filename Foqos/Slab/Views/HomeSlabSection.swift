import SwiftData
import SwiftUI

/// The two Slab cards at the top of Home.
struct HomeSlabSection: View {
  @Environment(\.modelContext) private var context
  @EnvironmentObject private var strategyManager: StrategyManager
  @ObservedObject private var puckStore = SlabPuckStore.shared
  @ObservedObject private var night = NightZoneMonitor.shared
  @StateObject private var scanner = SlabTapScanner()

  @State private var isShowingPucks = false
  @State private var isShowingNight = false

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      SectionTitle("Slab")

      SlabCard(
        title: "Slab Tap",
        detail: tapDetail,
        systemImage: "wave.3.right.circle.fill",
        isActive: isTapActive,
        actionTitle: puckStore.pucks.isEmpty ? "Set Up" : "Tap Puck",
        action: puckStore.pucks.isEmpty ? { isShowingPucks = true } : scan,
        onOpen: { isShowingPucks = true }
      )

      SlabCard(
        title: "Slab Night",
        detail: nightDetail,
        systemImage: "moon.zzz.fill",
        isActive: night.state == .blocking,
        actionTitle: night.config.isReady ? nil : "Set Up",
        action: { isShowingNight = true },
        onOpen: { isShowingNight = true }
      )
    }
    .sheet(isPresented: $isShowingPucks) { SlabPucksView() }
    .sheet(isPresented: $isShowingNight) { NightView() }
    .alert(
      "Slab Tap",
      isPresented: Binding(
        get: { scanner.message != nil }, set: { if !$0 { scanner.message = nil } })
    ) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(scanner.message ?? "")
    }
  }

  private var isTapActive: Bool {
    strategyManager.activeSession.flatMap { SlabTapID(urlString: $0.tag) } != nil
  }

  private var tapDetail: String {
    if isTapActive, let name = strategyManager.activeSession?.blockedProfile.name {
      return "\(name) is on. Tap the same puck to stop."
    }
    switch puckStore.pucks.count {
    case 0: return "Tap a puck to start and stop blocking."
    case 1: return "1 puck paired"
    default: return "\(puckStore.pucks.count) pucks paired"
    }
  }

  private var nightDetail: String {
    guard night.config.isReady else { return "Block apps while you're in the bedroom." }
    guard night.config.isEnabled else { return "Off" }
    return night.data.status.summary(schedule: night.config.schedule)
  }

  private func scan() {
    scanner.scan(strategyManager: strategyManager, context: context)
  }
}

private struct SlabCard: View {
  @EnvironmentObject private var themeManager: ThemeManager

  let title: String
  let detail: String
  let systemImage: String
  let isActive: Bool
  let actionTitle: String?
  let action: () -> Void
  let onOpen: () -> Void

  var body: some View {
    HStack(spacing: 14) {
      Button(action: onOpen) {
        HStack(spacing: 14) {
          Image(systemName: systemImage)
            .font(.title2)
            .foregroundStyle(isActive ? themeManager.themeColor : .secondary)
            .frame(width: 32)

          VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline)
            Text(detail)
              .font(.subheadline)
              .foregroundStyle(.secondary)
              .multilineTextAlignment(.leading)
          }
          Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)

      if let actionTitle {
        Button(actionTitle, action: action)
          .buttonStyle(.borderedProminent)
          .buttonBorderShape(.capsule)
          .tint(themeManager.themeColor)
      }
    }
    .padding(16)
    .background(
      Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
  }
}

extension NightStatus {
  func summary(schedule: NightSchedule) -> String {
    if let suppressedUntil, suppressedUntil > Date() { return "Ended early. Back on tomorrow." }
    switch state {
    case .idle: return "Starts at \(schedule.startText)"
    case .armed: return "On. Blocks when you're in the bedroom."
    case .checking: return "Checking whether you're in the bedroom…"
    case .blocking: return "Blocking until you leave or \(schedule.endText)"
    }
  }
}

extension NightSchedule {
  var startText: String { Self.text(startMinuteOfDay) }
  var endText: String { Self.text(endMinuteOfDay) }

  static func date(forMinuteOfDay minute: Int) -> Date {
    Calendar.current.date(
      bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date()
  }

  static func minuteOfDay(for date: Date) -> Int {
    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
    return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
  }

  private static func text(_ minute: Int) -> String {
    date(forMinuteOfDay: minute).formatted(date: .omitted, time: .shortened)
  }
}
