import SwiftUI

/// The Settings window (Command+,). Settings that aren't here live in the settings file.
struct SettingsWindow: View {
    let settings: SettingsStore
    let secrets: any SecretStore

    var body: some View {
        TabView {
            GeneralSettingsView(settings: settings)
                .tabItem { Label("General", systemImage: "gearshape") }
            ModelsSettingsView(secrets: secrets)
                .tabItem { Label("Models", systemImage: "cpu") }
            ShortcutsSettingsView(settings: settings)
                .tabItem { Label("Shortcuts", systemImage: "keyboard") }
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Text("Saved in the settings file, except your API key.")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Open Settings File", action: settings.open)
            }
            .font(.callout)
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 560, height: 480)
    }
}
