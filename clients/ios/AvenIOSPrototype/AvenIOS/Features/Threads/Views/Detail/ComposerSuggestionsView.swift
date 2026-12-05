import SwiftUI

struct ComposerSuggestionEditor: View {
    let prompt: String
    var identifier = "composerField"
    var minimumLines = 1
    var maximumLines = 5
    var allowsFiles = true
    @Binding var text: String
    let focused: Binding<Bool>
    let enabled: Bool
    let search: (ComposerSuggestionState.Query) async throws -> ComposerSuggestionResults

    @State private var selection = NSRange()
    @State private var dismissed: ComposerSuggestionState.Trigger?
    @State private var result: ComposerSuggestionResults?
    @State private var resultQuery: ComposerSuggestionState.Query?
    @State private var highlight: Int?

    private var trigger: ComposerSuggestionState.Trigger? {
        guard let trigger = ComposerSuggestionState.trigger(in: text, selection: selection),
            allowsFiles || trigger.query.kind != .file
        else { return nil }
        return trigger
    }

    private var query: ComposerSuggestionState.Query? {
        guard enabled, focused.wrappedValue, let trigger, dismissed != trigger else { return nil }
        return trigger.query
    }

    private var entries: [ComposerSuggestion] {
        guard let query, resultQuery == query, case .available(let entries) = result else { return [] }
        return entries
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AvenSpacing.xs) {
            field
            if let query {
                ComposerSuggestionsView(
                    kind: query.kind, result: resultQuery == query ? result : nil, highlight: highlight, choose: choose, close: close)
            }
        }
        .onChange(of: trigger) { _, value in if value != dismissed { dismissed = nil } }
        .task(id: query) { await refresh(query) }
    }

    private var field: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(prompt).foregroundStyle(Color(uiColor: .placeholderText))
                    .accessibilityHidden(true).allowsHitTesting(false)
            }
            textView
            if minimumLines > 1, enabled, !focused.wrappedValue {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { focused.wrappedValue = true }
                    .accessibilityHidden(true)
            }
        }
    }

    private var textView: ComposerSelectionField {
        let navigation: ((Int) -> Void)? = query == nil ? nil : { delta in move(delta) }
        let dismissal: (() -> Void)? = query == nil ? nil : { close() }
        return ComposerSelectionField(
            text: $text, selection: $selection, focused: focused, enabled: enabled, prompt: prompt,
            identifier: identifier, minimumLines: minimumLines, maximumLines: maximumLines, onMove: navigation, onDismiss: dismissal,
            onAccept: acceptAction)
    }

    private var acceptAction: (() -> Void)? {
        guard let entry = highlightedEntry else { return nil }
        return { choose(entry) }
    }

    private func refresh(_ query: ComposerSuggestionState.Query?) async {
        guard !Task.isCancelled else { return }
        resultQuery = nil
        highlight = nil
        guard let query else { return }
        do {
            try await Task.sleep(for: .milliseconds(120))
            let response = try await search(query)
            guard !Task.isCancelled else { return }
            result = response
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            result = .unavailable
        }
        resultQuery = query
    }

    private var highlightedEntry: ComposerSuggestion? {
        guard let highlight, entries.indices.contains(highlight) else { return nil }
        return entries[highlight]
    }

    private func move(_ delta: Int) {
        guard !entries.isEmpty else { return }
        let index = highlight ?? (delta > 0 ? -1 : entries.count)
        highlight = min(max(index + delta, 0), entries.count - 1)
    }

    private func close() { dismissed = trigger }

    private func choose(_ entry: ComposerSuggestion) {
        guard let trigger, entries.contains(entry),
            let updated = trigger.inserting(entry.token, into: text, continuesQuery: entry.continuesQuery)
        else { return }
        text = updated.text
        selection = updated.cursor
        focused.wrappedValue = true
    }
}

private struct ComposerSuggestionsView: View {
    let kind: ComposerSuggestionState.Kind
    let result: ComposerSuggestionResults?
    let highlight: Int?
    let choose: (ComposerSuggestion) -> Void
    let close: () -> Void

    private var isFile: Bool { kind == .file }
    private var identifierPrefix: String { isFile ? "fileSuggestions" : "skillSuggestions" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(isFile ? "Workspace files" : "Skills").font(Font.aven.caption).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel(isFile ? "Close file suggestions" : "Close skill suggestions")
                .accessibilityIdentifier(isFile ? "closeFileSuggestions" : "closeSkillSuggestions")
            }
            switch result {
            case .none:
                ProgressView(isFile ? "Searching files…" : "Loading skills…")
                    .accessibilityIdentifier(identifierPrefix + "Loading")
            case .unavailable:
                Text(isFile ? "Workspace unavailable" : "Skills unavailable")
                    .accessibilityIdentifier(identifierPrefix + "Unavailable")
            case .available(let entries) where entries.isEmpty:
                Text(isFile ? "No matching files" : "No matching skills")
                    .accessibilityIdentifier(identifierPrefix + "Empty")
            case .available(let entries):
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                                Button {
                                    choose(entry)
                                } label: {
                                    rowLabel(entry)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                        .contentShape(Rectangle())
                                        .background(highlight == index ? Color.aven.control : .clear)
                                }
                                .accessibilityLabel(spokenLabel(entry))
                                .accessibilityAddTraits(highlight == index ? .isSelected : [])
                                .accessibilityIdentifier(entry.id)
                                .id(index)
                            }
                        }
                    }
                    .frame(maxHeight: min(CGFloat(entries.count) * 56, isFile ? 128 : 168))
                    .onChange(of: highlight) { _, index in if let index { proxy.scrollTo(index) } }
                }
            }
        }
        .buttonStyle(.plain)
        .font(Font.aven.caption)
        .foregroundStyle(Color.aven.foreground)
        .padding(.horizontal, AvenSpacing.xs)
        .padding(.bottom, AvenSpacing.xs)
        .background(Color.aven.raised, in: RoundedRectangle(cornerRadius: AvenSpacing.xs))
    }
    @ViewBuilder private func rowLabel(_ entry: ComposerSuggestion) -> some View {
        switch entry {
        case .file(let file):
            Label(file.name, systemImage: file.kind == .directory ? "folder" : "doc")
        case .skill(let skill):
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(skill.name).fontWeight(.semibold)
                        Text(skill.source.rawValue).foregroundStyle(Color.aven.mutedForeground)
                    }
                    Text(skill.summary).foregroundStyle(Color.aven.foregroundSoft)
                }
                .padding(.vertical, AvenSpacing.xs)
            } icon: {
                Image(systemName: "text.badge.star")
            }
        }
    }

    private func spokenLabel(_ entry: ComposerSuggestion) -> String {
        switch entry {
        case .file(let file):
            "\(file.kind == .directory ? "Folder" : "File"), \(file.name)"
        case .skill(let skill):
            "\(skill.name), \(skill.source.rawValue). \(skill.summary)"
        }
    }

}

#if DEBUG
#Preview("Workspace unavailable") {
    ComposerSuggestionsView(kind: .file, result: .unavailable, highlight: nil, choose: { _ in }, close: {})
        .previewChrome()
}

#Preview("Long file path") {
    ComposerSuggestionsView(
        kind: .file, result: .available([.file(.init(name: "docs/\(MockThreadFiles.unicodeName)", kind: .file))]),
        highlight: nil, choose: { _ in }, close: {}
    )
    .previewChrome()
}

#Preview("Repository, personal and built-in skills") {
    let skills = ComposerSuggestion.matchingSkills(MockComposerSkills.available(workspaceReady: true), query: "")
    ComposerSuggestionsView(
        kind: .skill, result: .available(skills.map(ComposerSuggestion.skill)), highlight: nil, choose: { _ in }, close: {}
    )
    .previewChrome()
}

#Preview("Composer suggestion editor") {
    @Previewable @State var text = ""
    @Previewable @State var focused = false
    ComposerSuggestionEditor(prompt: "Write a follow-up…", text: $text, focused: $focused, enabled: true) { _ in .available([]) }
        .previewChrome()
}
#endif
