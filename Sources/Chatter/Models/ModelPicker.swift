import SwiftUI

struct ModelPicker: View {
    @Bindable var settings: ModelSettings

    var body: some View {
        Picker("Model", selection: $settings.selectedModel) {
            ForEach(AIModel.allCases) { model in
                Text(model.title).tag(model)
            }
        }
        .pickerStyle(.menu)
        .fixedSize()
        .help("Model used for the next reply")
    }
}
