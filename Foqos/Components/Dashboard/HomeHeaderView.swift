import SwiftUI

struct HomeHeaderView: View {
  let onSettingsTapped: () -> Void
  var titleFont: Font = .largeTitle

  var body: some View {
    HStack(alignment: .center) {
      AppTitle(font: titleFont)
        .lineLimit(1)
      Spacer()
      RoundedButton("", action: onSettingsTapped, iconName: "gear")
        .accessibilityLabel("Settings")
    }
    .padding(.trailing, 16)
    .padding(.top, 16)
  }
}

#Preview {
  HomeHeaderView(onSettingsTapped: {})
}
