import SwiftUI

/// A question's choices as tappable chips; tapping one answers. The chip being sent shows a
/// check, so the selection does not rely on colour alone.
struct ChoiceChips: View {
    let choices: [InputQuestion.Choice]
    let selected: String?
    let isDisabled: Bool
    let onChoose: (InputQuestion.Choice) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if dynamicTypeSize.isAccessibilitySize {
            // Large text: one chip per line, so no choice is pushed off screen.
            VStack(alignment: .leading, spacing: 6) { chips }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) { chips }
            }
            .scrollClipDisabled()
        }
    }

    private var chips: some View {
        ForEach(choices, id: \.value) { choice in
            chip(choice, isSelected: selected == choice.value)
        }
    }

    private func chip(_ choice: InputQuestion.Choice, isSelected: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: AvenSpacing.chipRadius + 4, style: .continuous)
        return Button {
            onChoose(choice)
        } label: {
            HStack(spacing: 4) {
                if isSelected {
                    Image(systemName: "checkmark").font(.caption.weight(.bold))
                }
                Text(choice.label)
            }
            .font(Font.aven.chip)
            .foregroundStyle(isSelected ? Color.aven.onNeedsYou : Color.aven.foreground)
            .padding(.horizontal, 14)
            .frame(minHeight: AvenSpacing.minTapTarget)
            .background(isSelected ? Color.aven.needsYou : Color.aven.needsYouFill, in: shape)
            .overlay { shape.strokeBorder(Color.aven.needsYouLine, lineWidth: 1) }
            .contentShape(shape)
        }
        .buttonStyle(PressableStyle())
        .disabled(isDisabled)
        .accessibilityLabel(choice.label)
        .accessibilityHint("Answers with this choice")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("choice.\(choice.label)")
    }
}

#if DEBUG
#Preview("Chips") {
    ChoiceChips(choices: PreviewData.singleQuestion.questions[0].choices, selected: nil, isDisabled: false, onChoose: { _ in })
        .padding()
        .previewChrome()
}

#Preview("Sending, AX3") {
    ChoiceChips(
        choices: PreviewData.singleQuestion.questions[0].choices, selected: "Near expiry", isDisabled: true, onChoose: { _ in }
    )
    .padding()
    .previewChrome()
    .dynamicTypeSize(.accessibility3)
}
#endif
