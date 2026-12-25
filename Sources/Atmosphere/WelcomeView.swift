import SwiftUI

/// Shown once on first launch, and again from Settings > General.
struct WelcomeView: View {
    static let key = "welcomeSeen"
    /// Closes the screen and starts the sound.
    let done: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
                    .accessibilityHidden(true)
                Text("Welcome to Atmosphere").font(.title.bold())
                Text("Free and open source. No account needed.").foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 18) {
                row("sparkles", "Pick a scene", "Click one in Discover to play it, and again to pause.")
                row("slider.horizontal.3", "Make it yours", "Change each sound in Studio, then save it as your own mix.")
                row("timer", "Focus and rest", "Click Focus in the player to start a timer.")
                row("menubar.rectangle", "Keep it playing", "Close the window and use the menu bar icon.")
            }
            Button(action: done) { Text("Start Listening").frame(maxWidth: 220) }
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
        }
        .padding(32)
        .frame(width: 460)
    }

    private func row(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.tint).frame(width: 34)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
