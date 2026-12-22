import SwiftUI

struct AboutView: View {
  private static let license = """
    MIT License

    Copyright (c) 2024 Ali Waseem

    Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

    The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

    THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
    """

  var body: some View {
    List {
      Section {
        Text(
          "Slab blocks distracting apps with Slab Tap pucks and a Slab Night bedroom beacon. Everything stays on this iPhone."
        )
      }
      Section {
        Text("Slab is based on Foqos, an open-source app blocker by Ali Waseem.")
        Link("Foqos on GitHub", destination: URL(string: "https://github.com/awaseem/foqos")!)
        Text(Self.license).font(.caption).foregroundStyle(.secondary)
      } header: {
        Text("Credits")
      }
    }
    .navigationTitle("About Slab")
    .navigationBarTitleDisplayMode(.inline)
  }
}

#Preview {
  NavigationStack { AboutView() }
}
