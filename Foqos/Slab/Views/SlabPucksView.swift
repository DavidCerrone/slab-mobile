import SwiftData
import SwiftUI

struct SlabPucksView: View {
  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject private var strategyManager: StrategyManager
  @ObservedObject private var store = SlabPuckStore.shared
  @Query(sort: \BlockedProfiles.order) private var profiles: [BlockedProfiles]

  @State private var editor: Editor?

  private enum Editor: Identifiable {
    case new
    case edit(SlabPuck)

    var id: String {
      switch self {
      case .new: "new"
      case .edit(let puck): puck.id.value
      }
    }
  }

  var body: some View {
    NavigationStack {
      List {
        Section {
          ForEach(store.pucks) { puck in
            Button {
              editor = .edit(puck)
            } label: {
              HStack {
                VStack(alignment: .leading, spacing: 2) {
                  Text(puck.name).foregroundStyle(Color.primary)
                  Text(profileName(for: puck)).font(.subheadline).foregroundStyle(Color.secondary)
                }
                Spacer()
                Text(puck.id.value).font(.caption.monospaced()).foregroundStyle(Color.secondary)
              }
            }
          }

          Button {
            editor = .new
          } label: {
            Label("Set Up a Puck", systemImage: "plus")
          }
          .disabled(profiles.isEmpty)
        } footer: {
          Text(footer)
        }
        .disabled(strategyManager.isBlocking)
      }
      .navigationTitle("Slab Tap")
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
      .sheet(item: $editor) { editor in
        switch editor {
        case .new: SlabPuckEditor(puck: nil, profiles: profiles)
        case .edit(let puck): SlabPuckEditor(puck: puck, profiles: profiles)
        }
      }
    }
  }

  private var footer: String {
    if strategyManager.isBlocking { return "Pucks can't be changed while blocking is on." }
    if profiles.isEmpty { return "Create a profile on Home first, then link a puck to it." }
    return
      "Hold your unlocked iPhone to a puck, then tap the Slab notification to start its profile. Do the same again to stop it."
  }

  private func profileName(for puck: SlabPuck) -> String {
    profiles.first { $0.id == puck.profileId }?.name ?? "Profile deleted"
  }
}

private struct SlabPuckEditor: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.modelContext) private var context
  @EnvironmentObject private var nfcWriter: NFCWriter
  @EnvironmentObject private var themeManager: ThemeManager

  let puck: SlabPuck?
  let profiles: [BlockedProfiles]

  @StateObject private var scanner = SlabTapScanner()
  @State private var name: String
  @State private var profileId: UUID?
  @State private var newID = SlabTapID.random()
  @State private var errorMessage: String?
  @State private var isConfirmingDelete = false

  init(puck: SlabPuck?, profiles: [BlockedProfiles]) {
    self.puck = puck
    self.profiles = profiles
    _name = State(initialValue: puck?.name ?? "")
    _profileId = State(
      initialValue: profiles.first { $0.id == puck?.profileId }?.id ?? profiles.first?.id)
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("Name, for example Desk", text: $name)
          Picker("Profile", selection: $profileId) {
            ForEach(profiles) { profile in
              Text(profile.name).tag(UUID?.some(profile.id))
            }
          }
        } footer: {
          Text("The profile will use the NFC strategy, so only a puck can start or stop it.")
        }

        Section {
          Button(puck == nil ? "Write Puck" : "Write to Another Tag") { write() }
            .disabled(profileId == nil)
        } footer: {
          Text(
            puck == nil
              ? "Use a blank NTAG213, 215 or 216. Anything already on the tag is replaced."
              : "Makes a replacement puck with the same ID, \(puck?.id.value ?? "").")
        }

        if puck == nil {
          Section {
            Button("Pair a Tag That Has an ID") {
              scanner.readID { save(id: $0) }
            }
            .disabled(profileId == nil)
          } footer: {
            Text(
              "Use this for the tag inside a Slab Night, or a puck set up on another iPhone. Nothing is written."
            )
          }
        }

        if puck != nil {
          Section {
            Button("Remove Puck", role: .destructive) { isConfirmingDelete = true }
          }
        }
      }
      .navigationTitle(puck == nil ? "New Puck" : "Edit Puck")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        if let puck {
          ToolbarItem(placement: .confirmationAction) {
            Button("Save") { save(id: puck.id) }.disabled(profileId == nil)
          }
        }
      }
      .alert(
        "Slab Tap",
        isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
      ) {
        Button("OK", role: .cancel) {}
      } message: {
        Text(errorMessage ?? "")
      }
      .onReceive(scanner.$message.compactMap { $0 }) { errorMessage = $0 }
      .confirmationDialog("Remove this puck?", isPresented: $isConfirmingDelete) {
        Button("Remove Puck", role: .destructive) {
          if let puck { SlabPuckStore.shared.remove(puck) }
          dismiss()
        }
      } message: {
        Text("Tapping it won't do anything until you set it up again.")
      }
    }
    .tint(themeManager.themeColor)
  }

  private func write() {
    let id = puck?.id ?? newID
    nfcWriter.writeURL(
      id.tagURLString,
      prompt: "Hold the top of your iPhone on the tag until it's written.",
      onSuccess: { save(id: id) },
      onFailure: { errorMessage = $0 }
    )
  }

  private func save(id: SlabTapID) {
    guard let profile = profiles.first(where: { $0.id == profileId }) else { return }
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    SlabPuckStore.shared.save(
      SlabPuck(id: id, name: trimmed.isEmpty ? "Puck \(id.value)" : trimmed, profileId: profile.id))

    profile.blockingStrategyId = NFCBlockingStrategy.id
    profile.updatedAt = Date()
    BlockedProfiles.updateSnapshot(for: profile)
    do {
      try context.save()
      dismiss()
    } catch {
      errorMessage = "The puck was saved, but its profile wasn't: \(error.localizedDescription)"
    }
  }
}
