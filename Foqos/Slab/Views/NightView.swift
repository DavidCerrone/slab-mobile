import FamilyControls
import SwiftUI

struct NightView: View {
  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject private var themeManager: ThemeManager
  @EnvironmentObject private var requestAuthorizer: RequestAuthorizer
  @ObservedObject private var night = NightZoneMonitor.shared

  @State private var selection = FamilyActivitySelection()
  @State private var domains: [String] = []
  @State private var isShowingApps = false
  @State private var isShowingDomains = false
  @State private var isShowingPairing = false
  @State private var isShowingCalibration = false
  @State private var isShowingEmergency = false
  @State private var isConfirmingRemoval = false

  private var config: NightConfig { night.config }

  var body: some View {
    NavigationStack {
      List {
        statusSection
        if !night.warnings.isEmpty { warningsSection }
        Group {
          setupSection
          hoursSection
          optionsSection
        }
        .disabled(night.isLocked)
        detailsSection
      }
      .navigationTitle("Slab Night")
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button {
            dismiss()
          } label: {
            Image(systemName: "xmark")
          }
          .accessibilityLabel("Close")
        }
      }
      .onAppear {
        selection = config.selection
        domains = config.domains
        night.refreshWarnings()
      }
      .sheet(isPresented: $isShowingApps, onDismiss: saveContent) {
        AppPicker(selection: $selection, isPresented: $isShowingApps)
      }
      .sheet(isPresented: $isShowingDomains, onDismiss: saveContent) {
        DomainPicker(domains: $domains, isPresented: $isShowingDomains)
      }
      .sheet(isPresented: $isShowingPairing) { NightPairingView() }
      .sheet(isPresented: $isShowingCalibration) { NightCalibrationView() }
      .sheet(isPresented: $isShowingEmergency) {
        EmergencyView().presentationDetents([.medium])
      }
      .confirmationDialog("Remove this device?", isPresented: $isConfirmingRemoval) {
        Button("Remove Device", role: .destructive) {
          night.updateConfig {
            $0.isEnabled = false
            $0.unit = nil
            $0.calibration = nil
          }
        }
      } message: {
        Text("Slab Night turns off, and you'll need to pair and calibrate again.")
      }
    }
    .tint(themeManager.themeColor)
  }

  // MARK: Sections

  private var statusSection: some View {
    Section {
      Toggle(
        "Slab Night",
        isOn: Binding(
          get: { config.isEnabled },
          set: { isOn in night.updateConfig { $0.isEnabled = isOn } })
      )
      .disabled(night.isLocked || (!config.isEnabled && !config.isReady))

      if config.isEnabled {
        LabeledContent("Status", value: night.state.title)
      }
      if let rssi = night.latestRSSI {
        LabeledContent("Beacon signal", value: "\(rssi) dBm")
      }
      if night.state == .blocking {
        Button("Emergency Unblock", role: .destructive) { isShowingEmergency = true }
      }
    } footer: {
      if night.isLocked {
        Text("Settings are locked while Night is checking or blocking.")
      } else if config.isEnabled {
        Text(night.data.status.summary(schedule: config.schedule))
      } else if !config.isReady {
        Text("Finish the steps below to turn on Slab Night.")
      }
    }
  }

  private var warningsSection: some View {
    Section {
      ForEach(night.warnings) { warning in
        VStack(alignment: .leading, spacing: 6) {
          Label(warning.title, systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(.red)
            .font(.headline)
          Text(warning.message).font(.subheadline).foregroundStyle(.secondary)
          Button(warning == .scheduleMissing ? "Fix Night Hours" : "Open Settings") {
            if warning == .scheduleMissing {
              night.repairSchedule()
            } else {
              NightZoneMonitor.openSettings()
            }
          }
          .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
      }
    }
  }

  private var setupSection: some View {
    Section("Setup") {
      SetupRow(
        title: "Screen Time access", detail: "Lets Slab block apps and websites",
        isDone: requestAuthorizer.isAuthorized
      ) { requestAuthorizer.requestAuthorization() }

      SetupRow(
        title: "Always location", detail: locationDetail,
        isDone: night.authorizationStatus == .authorizedAlways
      ) { night.requestLocationAccess() }

      SetupRow(
        title: "Pair your device", detail: config.unit?.name ?? "Connect to your Slab Night",
        isDone: config.unit != nil
      ) { isShowingPairing = true }

      SetupRow(
        title: "Calibrate the room", detail: calibrationDetail, isDone: config.calibration != nil
      ) { isShowingCalibration = true }
      .disabled(config.unit == nil || !night.hasLocationAccess)

      SetupRow(
        title: "Apps to block",
        detail: count(
          FamilyActivityUtil.countSelectedActivities(config.selection, allowMode: false),
          "item"),
        isDone: config.hasBlockedContent
      ) { isShowingApps = true }

      SetupRow(
        title: "Websites to block", detail: count(config.domains.count, "website"),
        isDone: config.hasBlockedContent
      ) { isShowingDomains = true }
    }
  }

  private var hoursSection: some View {
    Section {
      DatePicker(
        "Start", selection: minuteBinding(\.startMinuteOfDay), displayedComponents: .hourAndMinute)
      DatePicker(
        "End", selection: minuteBinding(\.endMinuteOfDay), displayedComponents: .hourAndMinute)
    } header: {
      Text("Night hours")
    } footer: {
      if config.schedule.isValid {
        Text("Every night. Hours can cross midnight.")
      } else {
        Text("Night hours need at least 15 minutes on and 15 minutes off.").foregroundStyle(.red)
      }
    }
  }

  private var optionsSection: some View {
    Section {
      Toggle("Strict mode", isOn: configBinding(\.enableStrictMode))
      Toggle("Pucks can end Night", isOn: configBinding(\.allowPuckToEndNight))
    } header: {
      Text("Options")
    } footer: {
      Text("Strict mode stops apps, including Slab, from being deleted while Night is blocking.")
    }
  }

  private var detailsSection: some View {
    Section {
      if let unit = config.unit {
        NavigationLink("Device details") { NightDeviceView(unit: unit) }
          .disabled(night.isLocked)
      }
      NavigationLink("Event log") { NightLogView() }
      if config.unit != nil {
        Button("Remove Device", role: .destructive) { isConfirmingRemoval = true }
          .disabled(night.isLocked)
      }
    }
  }

  // MARK: Helpers

  private var locationDetail: String {
    switch night.authorizationStatus {
    case .authorizedAlways: "Slab can notice you entering the bedroom"
    case .authorizedWhenInUse: "Change to Always so Night works with Slab closed"
    case .notDetermined: "Allow it first, then choose Always"
    default: "Turned off. Set it to Always in Settings"
    }
  }

  private var calibrationDetail: String {
    guard let calibration = config.calibration else { return "Measure the bed and the doorway" }
    return "Enter at \(calibration.enterCutoff) dBm, leave under \(calibration.exitCutoff) dBm"
  }

  private func count(_ value: Int, _ noun: String) -> String {
    value == 0 ? "None" : "\(value) \(noun)\(value == 1 ? "" : "s")"
  }

  private func saveContent() {
    guard !night.isLocked else { return }
    night.updateConfig {
      $0.selection = selection
      $0.domains = domains
    }
  }

  private func configBinding(_ keyPath: WritableKeyPath<NightConfig, Bool>) -> Binding<Bool> {
    Binding(
      get: { config[keyPath: keyPath] },
      set: { value in night.updateConfig { $0[keyPath: keyPath] = value } })
  }

  private func minuteBinding(_ keyPath: WritableKeyPath<NightSchedule, Int>) -> Binding<Date> {
    Binding(
      get: { NightSchedule.date(forMinuteOfDay: config.schedule[keyPath: keyPath]) },
      set: { date in
        night.updateConfig { $0.schedule[keyPath: keyPath] = NightSchedule.minuteOfDay(for: date) }
      })
  }
}

private struct SetupRow: View {
  let title: String
  let detail: String
  let isDone: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 12) {
        Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
          .foregroundStyle(isDone ? .green : .secondary)
          .accessibilityLabel(isDone ? "Done" : "Not done")
        VStack(alignment: .leading, spacing: 2) {
          Text(title).foregroundStyle(Color.primary)
          Text(detail).font(.subheadline).foregroundStyle(Color.secondary)
        }
      }
    }
  }
}

struct NightLogView: View {
  @ObservedObject private var night = NightZoneMonitor.shared

  var body: some View {
    List(night.data.log.reversed()) { entry in
      VStack(alignment: .leading, spacing: 2) {
        Text(entry.title)
        if let detail = entry.detail {
          Text(detail).font(.subheadline).foregroundStyle(Color.secondary)
        }
        Text(entry.date.formatted(date: .abbreviated, time: .standard))
          .font(.caption.monospacedDigit())
          .foregroundStyle(.secondary)
      }
    }
    .overlay {
      if night.data.log.isEmpty {
        ContentUnavailableView("No Events", systemImage: "list.bullet.rectangle")
      }
    }
    .navigationTitle("Event Log")
    .refreshable { night.reload() }
    .toolbar { ShareLink(item: export) }
  }

  private var export: String {
    night.data.log.map { entry in
      [entry.date.ISO8601Format(), entry.title, entry.detail ?? ""].joined(separator: "\t")
    }.joined(separator: "\n")
  }
}
