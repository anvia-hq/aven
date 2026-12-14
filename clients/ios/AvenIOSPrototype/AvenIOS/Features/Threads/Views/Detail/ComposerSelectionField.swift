import SwiftUI
import UIKit

/// UITextView exposes UTF-16 selection on every deployment target, including iOS 17.
struct ComposerSelectionField: UIViewRepresentable {
    @Binding var text: String
    @Binding var selection: NSRange
    let focused: Binding<Bool>
    let enabled: Bool
    let prompt: String
    var identifier = "composerField"
    var minimumLines = 1
    var maximumLines = 5
    let onMove: ((Int) -> Void)?
    let onDismiss: (() -> Void)?
    let onAccept: (() -> Void)?

    func makeUIView(context: Context) -> EditingView {
        let view = EditingView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.textColor = UIColor(Color.aven.foreground)
        view.font = .preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.returnKeyType = .send
        view.accessibilityIdentifier = identifier
        view.accessibilityLabel = prompt
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: EditingView, context: Context) {
        let coordinator = context.coordinator
        coordinator.field = self
        view.onMove = onMove
        view.onDismiss = onDismiss
        view.onAccept = onAccept
        coordinator.isUpdating = true
        view.isEditable = enabled
        view.isUserInteractionEnabled = enabled
        if view.markedTextRange == nil {
            if view.text != text { view.text = text }
            if selection.location != NSNotFound,
                Range(selection, in: text) != nil, view.selectedRange != selection
            {
                view.selectedRange = selection
            }
        }
        coordinator.isUpdating = false
        let wantsFocus = enabled && focused.wrappedValue
        if coordinator.requestedFocus != wantsFocus {
            coordinator.requestedFocus = wantsFocus
            DispatchQueue.main.async { [weak view, weak coordinator] in
                guard let view, coordinator?.requestedFocus == wantsFocus else { return }
                if wantsFocus, !view.isFirstResponder { view.becomeFirstResponder() }
                if !wantsFocus, view.isFirstResponder { view.resignFirstResponder() }
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: EditingView, context: Context) -> CGSize? {
        guard let width = proposal.width else { return nil }
        let line = ceil(uiView.font?.lineHeight ?? 20)
        let size = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: min(max(size.height, line * CGFloat(minimumLines)), line * CGFloat(maximumLines)))
    }

    func makeCoordinator() -> Coordinator { Coordinator(field: self) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var field: ComposerSelectionField
        var requestedFocus = false
        var isUpdating = false

        init(field: ComposerSelectionField) { self.field = field }

        func textViewDidChange(_ textView: UITextView) {
            guard !isUpdating else { return }
            field.text = textView.text
            textViewDidChangeSelection(textView)
            textView.invalidateIntrinsicContentSize()
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard !isUpdating else { return }
            let range = textView.markedTextRange == nil ? textView.selectedRange : NSRange(location: NSNotFound, length: 0)
            if field.selection != range { field.selection = range }
        }

        func textViewDidBeginEditing(_ textView: UITextView) { updateFocus(true) }
        func textViewDidEndEditing(_ textView: UITextView) { updateFocus(false) }

        private func updateFocus(_ focused: Bool) {
            guard !isUpdating else { return }
            requestedFocus = focused
            if field.focused.wrappedValue != focused { field.focused.wrappedValue = focused }
        }
    }

    final class EditingView: UITextView {
        var onMove: ((Int) -> Void)?
        var onDismiss: (() -> Void)?
        var onAccept: (() -> Void)?

        override var keyCommands: [UIKeyCommand]? {
            guard onDismiss != nil else { return super.keyCommands }
            let commands = [
                command(UIKeyCommand.inputUpArrow, #selector(moveUp)),
                command(UIKeyCommand.inputDownArrow, #selector(moveDown)),
                command(UIKeyCommand.inputEscape, #selector(closeSuggestions)),
                command("\t", #selector(acceptSuggestion)),
            ]
            return commands + (super.keyCommands ?? [])
        }

        private func command(_ input: String, _ action: Selector) -> UIKeyCommand {
            let command = UIKeyCommand(input: input, modifierFlags: [], action: action)
            command.wantsPriorityOverSystemBehavior = true
            return command
        }

        @objc private func moveUp() { onMove?(-1) }
        @objc private func moveDown() { onMove?(1) }
        @objc private func closeSuggestions() { onDismiss?() }
        @objc private func acceptSuggestion() {
            if let onAccept { onAccept() } else { insertText("\t") }
        }
    }
}

#if DEBUG
#Preview("Selection field") {
    @Previewable @State var text = "@docs/"
    @Previewable @State var selection = NSRange(location: 6, length: 0)
    @Previewable @State var focused = false
    ComposerSelectionField(
        text: $text, selection: $selection, focused: $focused, enabled: true,
        prompt: "Write a follow-up…", onMove: nil, onDismiss: nil, onAccept: nil
    )
    .previewChrome()
}
#endif
