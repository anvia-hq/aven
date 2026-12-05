import SwiftUI

struct ModelPicker: View {
    let catalog: ThreadModelCatalogState
    @Binding var selection: ThreadModelSelection?
    let loadCatalog: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var loadAttempt = 0

    var body: some View {
        NavigationStack {
            List {
                Section {
                    option("Server default", value: nil, identifier: "modelOption.default")
                }
                catalogSections
                if let selection, !selection.model.efforts.isEmpty {
                    effortSection(for: selection)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.aven.background)
            .navigationTitle("Model")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("modelPickerDone")
                }
            }
        }
        .presentationBackground(Color.aven.background)
        .task(id: loadAttempt) {
            if catalog == .loading || loadAttempt > 0 { await loadCatalog() }
        }
    }

    @ViewBuilder
    private var catalogSections: some View {
        switch catalog {
        case .loading:
            Section {
                ProgressView("Loading models…")
            }
        case .ready(let providers):
            if providers.isEmpty {
                Section {
                    Text("No models are available. Aven will use the server default.")
                        .foregroundStyle(Color.aven.foregroundSoft)
                        .accessibilityIdentifier("modelCatalogEmpty")
                }
            }
            ForEach(providers) { provider in
                Section(provider.name) {
                    ForEach(provider.models) { model in
                        option(
                            model.name,
                            value: selection?.choosing(model, from: provider)
                                ?? ThreadModelSelection(providerID: provider.id, providerName: provider.name, model: model),
                            identifier: "modelOption.\(provider.id).\(model.id)"
                        )
                    }
                }
            }
        case .failed(let error):
            Section {
                Label(error.message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.aven.failed)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("modelCatalogError")
                if error.recoverable {
                    Button("Retry") { loadAttempt += 1 }
                        .accessibilityIdentifier("modelCatalogRetry")
                }
            }
        }
    }

    private func option(_ title: String, value: ThreadModelSelection?, identifier: String) -> some View {
        let selected = selection?.providerID == value?.providerID && selection?.model.id == value?.model.id
        return choiceRow(title, label: value.map { "\(title), \($0.providerName)" } ?? title, selected: selected, identifier: identifier) {
            selection = value
        }
    }

    private func effortSection(for selection: ThreadModelSelection) -> some View {
        Section("Reasoning effort") {
            ForEach(selection.model.efforts, id: \.self) { effort in
                let title = effort.capitalized
                choiceRow(
                    title, label: "\(title) effort", selected: selection.resolvedEffort == effort, identifier: "modelEffort.\(effort)"
                ) {
                    self.selection?.effort = effort
                }
            }
        }
    }

    private func choiceRow(
        _ title: String, label: String, selected: Bool, identifier: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: AvenSpacing.sm) {
                Text(title).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: AvenSpacing.xs)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(Color.aven.foreground)
            .frame(minHeight: AvenSpacing.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }
}

#if DEBUG
#Preview("Loading") {
    ModelPicker(catalog: .loading, selection: .constant(nil)) {}
        .previewChrome()
}

#Preview("Server default") {
    ModelPicker(catalog: .ready([]), selection: .constant(nil)) {}
        .previewChrome()
}

#Preview("Model without effort, AX3") {
    let provider = MockModelCatalog.providers[1]
    let selection = ThreadModelSelection(providerID: provider.id, providerName: provider.name, model: provider.models[0])
    return ModelPicker(catalog: .ready(MockModelCatalog.providers), selection: .constant(selection)) {}
        .previewChrome()
        .dynamicTypeSize(.accessibility3)
}
#endif
