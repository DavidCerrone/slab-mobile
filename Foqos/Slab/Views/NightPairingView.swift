import SwiftUI

struct NightPairingView: View {
  @Environment(\.dismiss) private var dismiss
  @StateObject private var client = SlabConfigClient()

  var body: some View {
    NavigationStack {
      List {
        switch client.phase {
        case .idle, .failed:
          Section {
            Text("Hold the button on your Slab Night for 3 seconds, until it blinks blue.")
            Button("Find My Device") { client.startScanning() }
          } footer: {
            if case .failed(let message) = client.phase {
              Text(message).foregroundStyle(.red)
            }
          }
        case .scanning:
          Section {
            ForEach(client.devices) { device in
              Button(device.name) { client.connect(to: device) }
            }
            ProgressRow(client.devices.isEmpty ? "Looking for Slab devices" : "Still looking")
          } footer: {
            Text("Setup mode ends after 60 seconds. If nothing shows up, hold the button again.")
          }
        case .connecting:
          ProgressRow("Connecting")
        case .reading, .saving:
          ProgressRow("Reading settings. Tap Pair if iOS asks.")
        case .ready, .saved:
          Section {
            LabeledContent("Device", value: SlabContract.deviceName(minor: client.settings.minor))
            LabeledContent("Firmware", value: client.settings.firmwareVersion)
            if let battery = client.settings.batteryLevel {
              LabeledContent("Battery", value: "\(battery)%")
            }
            Button("Use This Device", action: save)
          }
        }
      }
      .navigationTitle("Pair Slab Night")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      }
    }
    .onDisappear { client.stop() }
  }

  private func save() {
    let settings = client.settings
    NightZoneMonitor.shared.updateConfig { config in
      let unit = NightUnit(
        beaconUUID: settings.beaconUUID, major: settings.major, minor: settings.minor,
        pairedAt: Date())
      // Cutoffs belong to one device in one spot.
      if config.unit?.minor != unit.minor { config.calibration = nil }
      config.unit = unit
    }
    // Leaving setup mode puts the device back to sending its beacon.
    client.stop()
    dismiss()
  }
}

struct ProgressRow: View {
  let title: String

  init(_ title: String) { self.title = title }

  var body: some View {
    HStack(spacing: 12) {
      ProgressView()
      Text(title).foregroundStyle(.secondary)
    }
  }
}

/// Battery, firmware and beacon settings, read over Bluetooth in setup mode.
struct NightDeviceView: View {
  let unit: NightUnit

  @StateObject private var client = SlabConfigClient()
  @State private var txPower = 0
  @State private var measuredPower = -59
  @State private var interval = 200

  /// The standard firmware stops at +3 dBm. Builds that use the front end go higher.
  private var maximumTXPower: Int { max(3, Int(client.settings.txPower)) }

  var body: some View {
    List {
      switch client.phase {
      case .idle, .failed:
        Section {
          Text("Hold the button on \(unit.name) for 3 seconds, until it blinks blue.")
          Button("Connect") { client.startScanning(for: unit.minor) }
        } footer: {
          if case .failed(let message) = client.phase { Text(message).foregroundStyle(.red) }
        }
      case .scanning: ProgressRow("Looking for \(unit.name)")
      case .connecting: ProgressRow("Connecting")
      case .reading: ProgressRow("Reading settings. Tap Pair if iOS asks.")
      case .saving: ProgressRow("Saving")
      case .ready, .saved: settings
      }
    }
    .navigationTitle(unit.name)
    .onChange(of: client.phase) { _, phase in
      guard phase == .ready else { return }
      txPower = Int(client.settings.txPower)
      measuredPower = Int(client.settings.measuredPower)
      interval = Int(client.settings.advertisingInterval)
    }
    .onDisappear { client.stop() }
  }

  @ViewBuilder
  private var settings: some View {
    Section {
      LabeledContent("Firmware", value: client.settings.firmwareVersion)
      if let battery = client.settings.batteryLevel {
        LabeledContent("Battery", value: "\(battery)%")
      }
    }
    Section {
      Stepper("TX power: \(txPower) dBm", value: $txPower, in: -40...maximumTXPower)
      Stepper(
        "Interval: \(interval) ms", value: $interval, in: SlabContract.advertisingIntervalRange,
        step: 50)
      Stepper("Signal at 1 m: \(measuredPower) dBm", value: $measuredPower, in: -127...0)
      Button("Save to Device") {
        client.save(
          txPower: Int8(txPower), measuredPower: Int8(measuredPower),
          advertisingInterval: UInt16(interval))
      }
    } header: {
      Text("Beacon")
    } footer: {
      if client.phase == .saved {
        Text("Saved. It takes effect when you leave this screen. Calibrate the room again.")
          .foregroundStyle(.green)
      } else {
        Text("Lower TX power if the beacon is still strong at the doorway, then calibrate again.")
      }
    }
  }
}
