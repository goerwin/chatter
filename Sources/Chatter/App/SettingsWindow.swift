import SwiftUI

/// The Settings window (Command+,). Settings that aren't here live in the settings file.
struct SettingsWindow: View {
    @Bindable var settings: SettingsStore
    let secrets: any SecretStore

    var body: some View {
        TabView(selection: $settings.selectedTab) {
            GeneralSettingsView(settings: settings)
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(SettingsTab.general)
            ModelsSettingsView(settings: settings, secrets: secrets)
                .tabItem { Label("Models", systemImage: "cpu") }
                .tag(SettingsTab.models)
            ShortcutsSettingsView(settings: settings)
                .tabItem { Label("Shortcuts", systemImage: "keyboard") }
                .tag(SettingsTab.shortcuts)
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Text("Saved in the settings file, except your API key.")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Open Settings File", action: settings.open)
            }
            .font(.callout)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.background)
            .overlay(alignment: .top) { Divider() }
        }
        .frame(width: 640, height: 520)
        .tint(settings.config.accentColor?.color)
    }
}
