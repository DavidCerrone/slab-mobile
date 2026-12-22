import SwiftUI

/// Records about 20 s in bed and at the doorway, then works out the cutoffs.
struct NightCalibrationView: View {
  @Environment(\.dismiss) private var dismiss
  @ObservedObject private var night = NightZoneMonitor.shared

  @State private var bed: [Int] = []
  @State private var doorway: [Int] = []
  @State private var recordingSpot: Spot?
  @State private var errorMessage: String?

  private enum Spot {
    case bed
    case doorway
  }

  private var calibration: NightCalibration? {
    NightCalibration(bed: bed, doorway: doorway, date: Date())
  }

  var body: some View {
    NavigationStack {
      List {
        Section {
          if let rssi = night.latestRSSI {
            LabeledContent("Beacon signal", value: "\(rssi) dBm")
          } else {
            ProgressRow("Listening for the beacon")
          }
        } footer: {
          Text("Keep Slab open. Hold the phone the way you normally would.")
        }

        spotSection(
          .bed, title: "1. In bed", detail: "Lie down with your phone in your hand.",
          samples: bed)
        spotSection(
          .doorway, title: "2. At the doorway", detail: "Stand in the bedroom doorway.",
          samples: doorway)

        if let calibration { resultSection(calibration) }
      }
      .navigationTitle("Calibrate the Room")
      .navigationBarTitleDisplayMode(.inline)
      .interactiveDismissDisabled(recordingSpot != nil)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }.disabled(recordingSpot != nil)
        }
      }
    }
  }

  private func spotSection(_ spot: Spot, title: String, detail: String, samples: [Int]) -> some View
  {
    Section(title) {
      Text(detail)
      if recordingSpot == spot {
        ProgressRow("Recording for 20 seconds")
      } else {
        if let median = NightSignal.median(samples) {
          LabeledContent("Median of \(samples.count) readings", value: "\(median) dBm")
        }
        Button(samples.isEmpty ? "Record" : "Record Again") { record(spot) }
          .disabled(recordingSpot != nil)
      }
      if let errorMessage, samples.isEmpty, recordingSpot == nil {
        Text(errorMessage).font(.subheadline).foregroundStyle(.red)
      }
    }
  }

  private func resultSection(_ calibration: NightCalibration) -> some View {
    Section {
      LabeledContent("Enter cutoff", value: "\(calibration.enterCutoff) dBm")
      LabeledContent("Exit cutoff", value: "\(calibration.exitCutoff) dBm")
      Button("Save") {
        night.updateConfig { $0.calibration = calibration }
        night.log(
          "Calibrated",
          detail:
            "Bed \(calibration.bedMedian) dBm, doorway \(calibration.doorwayMedian) dBm, enter \(calibration.enterCutoff) dBm, exit \(calibration.exitCutoff) dBm"
        )
        dismiss()
      }
      .disabled(recordingSpot != nil)
    } header: {
      Text("Result")
    } footer: {
      if calibration.isDoorwayTooStrong {
        Text(
          "The beacon is almost as strong at the doorway as in bed, so blocking may not stop when you leave. Move it closer to the bed, or lower its TX power in Device details, then record again."
        )
        .foregroundStyle(.red)
      }
    }
  }

  private func record(_ spot: Spot) {
    recordingSpot = spot
    errorMessage = nil
    Task { @MainActor in
      let samples = await night.recordSignal()
      recordingSpot = nil
      guard samples.count >= NightSignal.minimumSamples else {
        errorMessage = "Too few readings. Check that the beacon is on and not in setup mode."
        return
      }
      switch spot {
      case .bed: bed = samples
      case .doorway: doorway = samples
      }
    }
  }
}
