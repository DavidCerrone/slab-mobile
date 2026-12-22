import SwiftUI
import WidgetKit

struct SlabNightEntry: TimelineEntry {
  let date: Date
  let state: NightState
  let isEnabled: Bool

  var title: String {
    guard isEnabled else { return "Night off" }
    switch state {
    case .idle: return "Night idle"
    case .armed, .checking: return "Night armed"
    case .blocking: return "Night active"
    }
  }

  var systemImage: String {
    switch state {
    case .blocking where isEnabled: "moon.zzz.fill"
    case .armed where isEnabled, .checking where isEnabled: "moon.fill"
    default: "moon"
    }
  }
}

struct SlabNightProvider: TimelineProvider {
  func placeholder(in context: Context) -> SlabNightEntry {
    SlabNightEntry(date: .now, state: .armed, isEnabled: true)
  }

  func getSnapshot(in context: Context, completion: @escaping (SlabNightEntry) -> Void) {
    completion(context.isPreview ? placeholder(in: context) : current())
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<SlabNightEntry>) -> Void) {
    // The app and the monitor reload this on every change; the hourly refresh is a fallback.
    completion(Timeline(entries: [current()], policy: .after(.now.addingTimeInterval(3600))))
  }

  private func current() -> SlabNightEntry {
    let data = NightStore.load()
    let isNight = data.config.activeWindow(at: .now) != nil
    return SlabNightEntry(
      date: .now, state: isNight ? data.status.state : .idle, isEnabled: data.config.isEnabled)
  }
}

struct SlabNightWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "SlabNightWidget", provider: SlabNightProvider()) { entry in
      SlabNightWidgetView(entry: entry)
        .containerBackground(.background, for: .widget)
    }
    .configurationDisplayName("Slab Night")
    .description("Shows whether Slab Night is armed or blocking.")
    .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryInline, .accessoryRectangular])
  }
}

private struct SlabNightWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: SlabNightEntry

  var body: some View {
    switch family {
    case .accessoryCircular:
      Image(systemName: entry.systemImage)
        .font(.title2)
        .accessibilityLabel(entry.title)
    case .accessoryInline, .accessoryRectangular:
      Label(entry.title, systemImage: entry.systemImage)
    default:
      VStack(alignment: .leading) {
        Image(systemName: entry.systemImage).font(.largeTitle)
        Spacer()
        Text(entry.title).font(.headline)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
  }
}
