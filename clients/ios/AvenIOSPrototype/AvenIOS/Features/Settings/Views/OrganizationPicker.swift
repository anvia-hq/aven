import SwiftUI

struct OrganizationPicker: View {
    let model: SettingsViewModel
    let canSwitch: Bool
    let onChanged: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let error = model.workspaceError {
                    NoticeBanner(tone: .error, systemImage: "exclamationmark.triangle", message: Text(error))
                        .listRowBackground(Color.clear)
                        .accessibilityIdentifier("workspaceError")
                }
                Section {
                    ForEach(model.workspace?.organizations ?? []) { organization in
                        row(organization)
                    }
                }
                .listRowBackground(Color.aven.card)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.aven.background)
            .navigationTitle("Workspaces")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .disabled(model.switchingTo != nil)
                }
            }
            .accessibilityIdentifier("organizationPicker")
        }
        .interactiveDismissDisabled(model.switchingTo != nil)
    }

    private func row(_ organization: Organization) -> some View {
        let isActive = model.workspace?.activeID == organization.id
        return Button {
            Task {
                guard canSwitch, await model.switchWorkspace(to: organization) else { return }
                dismiss()
                onChanged()
            }
        } label: {
            HStack(spacing: AvenSpacing.sm) {
                Text(organization.name)
                    .foregroundStyle(Color.aven.foreground)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if model.switchingTo == organization {
                    ProgressView()
                        .accessibilityLabel("Switching workspace")
                } else if isActive {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: AvenSpacing.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isActive || model.switchingTo != nil || !canSwitch)
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .accessibilityIdentifier("workspace.\(organization.id)")
    }
}

#if DEBUG
#Preview("Workspace picker") {
    @Previewable @State var model = SettingsViewModel(service: PreviewData.service(), remote: nil)
    OrganizationPicker(model: model, canSwitch: true, onChanged: {})
        .task { await model.loadWorkspaces() }
        .previewChrome()
}
#endif
