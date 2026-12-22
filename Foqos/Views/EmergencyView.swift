import SwiftData
import SwiftUI

struct EmergencyView: View {
  @Environment(\.modelContext) private var context
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var scenePhase
  @EnvironmentObject var strategyManager: StrategyManager

  @State private var remainingUnblocks = 0
  @State private var isPerformingEmergencyUnblock = false

  var body: some View {
    EmergencyAccessContent(
      remainingUnblocks: remainingUnblocks,
      isPerformingEmergencyUnblock: isPerformingEmergencyUnblock,
      onUnblock: performEmergencyUnblock
    )
    .onAppear(perform: refreshStatus)
    .onChange(of: scenePhase) { _, phase in
      if phase == .active {
        refreshStatus()
      }
    }
  }

  private func refreshStatus() {
    remainingUnblocks = strategyManager.getRemainingEmergencyUnblocks()
  }

  private func performEmergencyUnblock() {
    guard !isPerformingEmergencyUnblock else { return }
    refreshStatus()
    guard remainingUnblocks > 0 else { return }
    isPerformingEmergencyUnblock = true

    strategyManager.emergencyUnblock(context: context)
    dismiss()
  }
}

private struct EmergencyAccessContent: View {
  let remainingUnblocks: Int
  var isPerformingEmergencyUnblock = false
  var onUnblock: () -> Void = {}

  @State private var isConfirmingLastUnblock = false

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        HStack(spacing: 8) {
          Image("FireAlarmSticker")
            .resizable()
            .scaledToFit()
            .frame(width: 44, height: 44)
            .accessibilityHidden(true)

          Text("Emergency Access")
            .font(.title2.bold())
        }

        VStack(alignment: .leading, spacing: 20) {
          VStack(alignment: .leading, spacing: 6) {
            Text(remainingText)
              .font(.title3.weight(.semibold))

            Text("Ends every block that's on, without a puck. The count doesn't refill.")
              .font(.subheadline)
              .foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }

          if remainingUnblocks > 0 {
            BreakGlassButton {
              unblockButton
            }
            .frame(height: 56)
          }
        }
        .padding(16)
      }
      .padding(.horizontal, 16)
      .padding(.top, 24)
      .padding(.bottom, 16)
    }
    .alert("Use your last unblock?", isPresented: $isConfirmingLastUnblock) {
      Button("Use last unblock", role: .destructive, action: onUnblock)
      Button("Keep it", role: .cancel) {}
    } message: {
      Text("There won't be any emergency unblocks after this one.")
    }
  }

  private var remainingText: String {
    switch remainingUnblocks {
    case 0: return "No unblocks left"
    case 1: return "1 unblock left"
    default: return "\(remainingUnblocks) unblocks left"
    }
  }

  private var unblockButton: some View {
    ActionButton(
      title: "Emergency Unblock",
      backgroundColor: .red,
      iconName: "exclamationmark.triangle.fill",
      iconColor: .white,
      isLoading: isPerformingEmergencyUnblock
    ) {
      if remainingUnblocks == 1 {
        isConfirmingLastUnblock = true
      } else {
        onUnblock()
      }
    }
    .lineLimit(1)
    .minimumScaleFactor(0.7)
    .accessibilityHint("Ends your current session.")
  }
}

#Preview("Available") {
  EmergencyAccessContent(remainingUnblocks: 5)
}

#Preview("Last unblock") {
  EmergencyAccessContent(remainingUnblocks: 1)
}

#Preview("Empty") {
  EmergencyAccessContent(remainingUnblocks: 0)
}
