import SwiftUI

/// The Settings window (Command+,). Settings that aren't here live in the settings file.
struct SettingsWindow: View {
    @Bindable var settings: SettingsStore
    let secrets: any SecretStore

    var body: some View {
        // Its own tab bar, because macOS draws the standard one in the system accent.
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(SettingsTab.allCases, id: \.self) { tab in
                    SettingsTabButton(tab: tab, isSelected: settings.selectedTab == tab) { settings.selectedTab = tab }
                }
            }
            .padding(.vertical, 8)
            Divider()
            Group {
                switch settings.selectedTab {
                case .general: GeneralSettingsView(settings: settings)
                case .models: ModelsSettingsView(settings: settings, secrets: secrets)
                case .shortcuts: ShortcutsSettingsView(settings: settings)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .navigationTitle(settings.selectedTab.title)
        .background(ThinScrollers(trigger: settings.selectedTab))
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
        .accentStyle(settings.config)
    }
}

extension SettingsTab: CaseIterable {
    static let allCases: [SettingsTab] = [.general, .models, .shortcuts]

    var title: String {
        switch self {
        case .general: "General"
        case .models: "Models"
        case .shortcuts: "Shortcuts"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .models: "cpu"
        case .shortcuts: "keyboard"
        }
    }
}

/// A settings tab: an icon above its name, in the accent when selected.
private struct SettingsTabButton: View {
    let tab: SettingsTab
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false
    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: tab.symbol).font(.system(size: 18))
                Text(tab.title).font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .frame(width: 76, height: 50)
            .background(
                isSelected ? AnyShapeStyle(.tint.opacity(0.16)) : isHovered ? AnyShapeStyle(Palette.surface) : AnyShapeStyle(.clear),
                in: .rect(cornerRadius: 8)
            )
            .contentShape(.rect(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        // The system's focus ring is always blue; this one uses the accent.
        .focusEffectDisabled()
        .overlay {
            if isFocused { RoundedRectangle(cornerRadius: 8).strokeBorder(.tint, lineWidth: 2) }
        }
        .onHover { isHovered = $0 }
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
