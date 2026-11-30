import SwiftUI

/// The Settings window (Command+,). Settings that aren't here live in the settings file.
struct SettingsWindow: View {
    let settings: SettingsStore
    let secrets: any SecretStore

    var body: some View {
        TabView {
            ModelsSettingsView(secrets: secrets)
                .tabItem { Label("Models", systemImage: "cpu") }
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Text("Layout, colors and shortcuts are in the settings file.")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Open Settings File", action: settings.open)
            }
            .font(.callout)
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 520, height: 420)
    }
}
