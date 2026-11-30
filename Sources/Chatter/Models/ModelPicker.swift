import SwiftUI

struct ModelPicker: View {
    @Bindable var settings: ModelSettings

    var body: some View {
        Menu(settings.selectedModel.title) {
            Picker("Model", selection: $settings.selectedModel) {
                ForEach(AIModel.allCases) { model in
                    Text(model.title).tag(model)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        }
        .menuStyle(.borderlessButton)
        .foregroundStyle(.secondary)
        .fixedSize()
        .help("Model used for the next reply")
    }
}
