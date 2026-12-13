import NotchFleetKit
import SwiftUI

/// The card that grows out of the notch. The black shape springs to the card's size, then
/// the content fades in. Folding away runs the other way: content first, then the shape.
///
/// It's drawn as the notch itself, grown: pure black with no border or shadow, and top
/// corners that curve out into the menu bar the way the notch's own corners do.
struct NotchCardView: View {
    /// How far the top corners curve out into the menu bar.
    static let earRadius: CGFloat = 10

    let card: QuestionCard
    let controller: QuestionCardController
    let onResize: (CGSize) -> Void

    @State private var contentSize: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isPill: Bool {
        if case .confirmed = card.phase { return true }
        return false
    }

    var body: some View {
        let isVisible = card.phase != .hidden
        let ear = Self.earRadius
        let bodySize = isVisible && contentSize != .zero ? contentSize : card.anchor.notchSize
        let shapeSize = CGSize(width: bodySize.width + ear * 2, height: bodySize.height)
        let radius: CGFloat = isPill ? 18 : 24

        ZStack(alignment: .top) {
            NotchShape(earRadius: ear, bottomRadius: radius)
                .fill(.black)
                .frame(width: shapeSize.width, height: shapeSize.height)

            if isVisible {
                content
                    .fixedSize()
                    .onGeometryChange(for: CGSize.self) {
                        $0.size
                    } action: { size in
                        contentSize = size
                        onResize(CGSize(width: size.width + ear * 2, height: size.height))
                    }
                    .transition(
                        .asymmetric(
                            insertion: .opacity.animation(.easeOut(duration: 0.18).delay(reduceMotion ? 0 : 0.16)),
                            removal: .opacity.animation(.easeIn(duration: 0.1))
                        )
                    )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .animation(
            reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.86),
            value: shapeSize
        )
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var content: some View {
        switch card.phase {
        case .hidden:
            EmptyView()
        case .confirmed(let confirmation):
            ConfirmationPill(confirmation: confirmation, topInset: card.anchor.notchSize.height)
                .id("pill")
        default:
            QuestionCardContent(card: card, controller: controller)
                .padding(.top, card.anchor.notchSize.height + 8)
                .padding(.horizontal, 16)
                .padding(.bottom, 14)
                .frame(width: 480)
                .id("card")
        }
    }
}

/// The notch's outline: top corners that curve outward into the menu bar, straight sides,
/// and round bottom corners. The ears take `earRadius` on each side of the body.
private struct NotchShape: Shape {
    var earRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(earRadius, bottomRadius) }
        set {
            earRadius = newValue.first
            bottomRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let ear = max(0, min(earRadius, rect.height / 2, rect.width / 4))
        let bottom = max(0, min(bottomRadius, rect.height - ear, (rect.width - ear * 2) / 2))
        let left = rect.minX + ear
        let right = rect.maxX - ear
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: left, y: rect.minY + ear), control: CGPoint(x: left, y: rect.minY))
        path.addLine(to: CGPoint(x: left, y: rect.maxY - bottom))
        path.addCurve(
            to: CGPoint(x: left + bottom, y: rect.maxY),
            control1: CGPoint(x: left, y: rect.maxY - bottom * 0.45),
            control2: CGPoint(x: left + bottom * 0.45, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: right - bottom, y: rect.maxY))
        path.addCurve(
            to: CGPoint(x: right, y: rect.maxY - bottom),
            control1: CGPoint(x: right - bottom * 0.45, y: rect.maxY),
            control2: CGPoint(x: right, y: rect.maxY - bottom * 0.45)
        )
        path.addLine(to: CGPoint(x: right, y: rect.minY + ear))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: right, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

// MARK: Card

private struct QuestionCardContent: View {
    let card: QuestionCard
    let controller: QuestionCardController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(header: card.header)
            switch card.phase {
            case .answering, .sending:
                if let form = card.form, let question = form.current {
                    QuestionBody(card: card, controller: controller, form: form, question: question)
                }
            case .notSent(let reason):
                T3Note(text: reason, color: T3.red, symbol: "exclamationmark.circle")
                if let summary = card.form?.summary, !summary.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        QuestionHeading(title: card.form?.questions.count ?? 1 > 1 ? "Your answers" : "Your answer")
                        Inset(text: summary)
                    }
                }
                Footer(controller: controller) {
                    Button {
                        controller.primaryAction()
                    } label: {
                        Label("Retry", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(T3ButtonStyle(kind: .primary, isCompact: true))
                }
            case .needsAccess(let reason):
                if let question = card.form?.current {
                    QuestionText(text: question.question)
                }
                T3Note(text: reason, color: T3.amber, symbol: "lock")
                Footer(controller: controller, opensInline: false) {
                    OpenButton(controller: controller, kind: .primary)
                }
            case .unreadable:
                T3Note(text: "NotchFleet couldn't read this question. Answer it in T3 Code.", color: T3.amber)
                Footer(controller: controller, opensInline: false) {
                    OpenButton(controller: controller, kind: .primary)
                }
            case .hidden, .confirmed:
                EmptyView()
            }
        }
    }
}

/// Status, machine and age, then the thread's title, then its project and model.
private struct CardHeader: View {
    let header: QuestionCard.Header

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: "questionmark.bubble")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(T3.indigo)
                Text("Input").fontWeight(.medium).foregroundStyle(T3.indigo)
                Text("·").foregroundStyle(T3.dim)
                Text(header.machine).foregroundStyle(T3.secondary)
                Spacer(minLength: 8)
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text(Self.age(from: header.arrivedAt, to: context.date))
                        .foregroundStyle(T3.secondary)
                        .monospacedDigit()
                }
            }
            .font(.system(size: 12))

            Text(header.title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(T3.text)
                .lineLimit(1)

            if !header.meta.isEmpty {
                HStack(spacing: 6) {
                    Circle().fill(Self.providerColor(header.provider)).frame(width: 6, height: 6)
                    Text(header.meta).lineLimit(1)
                }
                .font(.system(size: 12))
                .foregroundStyle(T3.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    static func age(from start: Date, to now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(start) / 60)
        if minutes < 1 { return "now" }
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        return hours < 24 ? "\(hours)h" : "\(hours / 24)d"
    }

    static func providerColor(_ provider: String?) -> Color {
        let provider = provider?.lowercased() ?? ""
        if provider.hasPrefix("claude") { return Color(hex: 0xD97757) }
        if provider.hasPrefix("codex") { return Color(hex: 0xE5E5E5) }
        return T3.muted
    }
}

/// The question, its options, a field for your own answer, and the buttons.
private struct QuestionBody: View {
    let card: QuestionCard
    let controller: QuestionCardController
    let form: QuestionForm
    let question: UserQuestion

    private var isSending: Bool { card.phase == .sending }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            QuestionHeading(title: question.header, counter: form.counter)
            QuestionText(text: question.question)
        }
        .id(question.id)

        if !question.options.isEmpty || question.allowsCustomAnswer {
            VStack(spacing: 2) {
                ForEach(Array(question.options.enumerated()), id: \.offset) { index, option in
                    OptionRow(
                        number: index + 1,
                        option: option,
                        isMultiSelect: question.multiSelect,
                        isSelected: form.isSelected(option),
                        showsOptionKey: card.isTyping
                    ) {
                        card.form?.toggle(option)
                    }
                }
                if question.allowsCustomAnswer {
                    AnswerField(
                        placeholder: question.options.isEmpty ? "Type your answer…" : "Type another answer…",
                        text: Binding(get: { card.form?.customAnswer ?? "" }, set: { card.form?.type($0) }),
                        isTyping: Binding(get: { card.isTyping }, set: { card.isTyping = $0 })
                    )
                    .padding(.top, question.options.isEmpty ? 0 : 4)
                }
            }
            .disabled(isSending)
        }

        Footer(controller: controller, hint: hint) {
            if !form.isFirst {
                Button {
                    controller.previous()
                } label: {
                    Label("Previous", systemImage: "chevron.left")
                }
                .buttonStyle(T3ButtonStyle(kind: .outline, isCompact: true))
                .disabled(isSending)
            }
            Button {
                controller.primaryAction()
            } label: {
                if isSending {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini).tint(.white)
                        Text("Sending")
                    }
                } else {
                    Text(form.primaryTitle)
                }
            }
            .buttonStyle(T3ButtonStyle(kind: .primary, isCompact: true))
            .disabled(isSending || (form.isLast ? form.answers == nil : !form.canAdvance))
        }
    }

    private var hint: String? {
        guard question.multiSelect, question.required == true else { return nil }
        return "Pick at least \(question.minSelections ?? 1)"
    }
}

private struct QuestionHeading: View {
    let title: String
    var counter: String?

    var body: some View {
        HStack {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(T3.muted)
            Spacer()
            if let counter {
                Text(counter).font(.system(size: 12)).foregroundStyle(T3.secondary).monospacedDigit()
            }
        }
    }
}

private struct QuestionText: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 14))
            .foregroundStyle(T3.text)
            .lineSpacing(3)
            .lineLimit(10)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }
}

private struct OptionRow: View {
    let number: Int
    let option: UserQuestion.Option
    let isMultiSelect: Bool
    let isSelected: Bool
    /// While the answer field has the keyboard, the shortcut is ⌥ and the number.
    let showsOptionKey: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                marker.padding(.top, 2)
                VStack(alignment: .leading, spacing: 1) {
                    Text(option.label)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(T3.text)
                        .lineLimit(2)
                    if !option.description.isEmpty {
                        Text(option.description)
                            .font(.system(size: 11))
                            .foregroundStyle(T3.secondary)
                            .lineLimit(2)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if number <= 9 {
                    KeyCap(text: showsOptionKey ? "⌥\(number)" : "\(number)")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.white.opacity(isSelected ? 0.05 : isHovered ? 0.03 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(Text("Press \(number)"))
    }

    @ViewBuilder private var marker: some View {
        let shape = isMultiSelect ? AnyShape(RoundedRectangle(cornerRadius: 4, style: .continuous)) : AnyShape(Circle())
        ZStack {
            shape.fill(isSelected ? T3.primary : .clear)
            shape.stroke(isSelected ? .clear : Color.white.opacity(0.2), lineWidth: 1)
            if isSelected {
                if isMultiSelect {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(.white)
                } else {
                    Circle().fill(.white).frame(width: 6, height: 6)
                }
            }
        }
        .frame(width: 16, height: 16)
    }
}

private struct KeyCap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(T3.muted)
            .padding(.horizontal, 5)
            .frame(minWidth: 20, minHeight: 20)
            .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.07)))
            .fixedSize()
    }
}

/// Your own answer. It takes the keyboard only when clicked: until then it's drawn as text,
/// so nothing can put the keyboard in it while you're typing somewhere else.
private struct AnswerField: View {
    let placeholder: String
    @Binding var text: String
    @Binding var isTyping: Bool

    @State private var isEditing = false
    @FocusState private var isFocused: Bool

    var body: some View {
        Group {
            if isEditing {
                TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(T3.secondary), axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...4)
                    .focused($isFocused)
                    .onAppear { isFocused = true }
            } else {
                Text(text.isEmpty ? placeholder : text)
                    .foregroundStyle(text.isEmpty ? T3.secondary : T3.text)
                    .lineLimit(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { isEditing = true }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint(Text("Type your own answer"))
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(T3.text)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(minHeight: 32)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isFocused ? T3.primary : T3.input, lineWidth: 1)
        )
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(T3.primary.opacity(isFocused ? 0.28 : 0), lineWidth: 3)
        )
        .animation(.easeOut(duration: 0.12), value: isFocused)
        .onChange(of: isFocused) { _, focused in
            isTyping = focused
            if !focused { isEditing = false }
        }
        // Esc ends typing from the panel.
        .onChange(of: isTyping) { _, typing in
            if !typing { isFocused = false }
        }
    }
}

private struct Inset: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12.5))
            .foregroundStyle(Color(hex: 0xE5E5E5))
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(hex: 0x0A0A0A)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(T3.border))
    }
}

/// Later and Open in T3 Code on the left, the card's own buttons on the right.
private struct Footer<Trailing: View>: View {
    let controller: QuestionCardController
    var hint: String?
    /// Whether Open in T3 Code sits on the left. Cards that only open T3 Code put it on the right.
    var opensInline = true
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 8) {
            Button("Later") { controller.later() }
                .buttonStyle(T3ButtonStyle(kind: .ghost, isCompact: true))
                .help("Hide this question for 5 minutes (Esc)")
            if opensInline {
                OpenButton(controller: controller, kind: .ghost)
            }
            if let hint {
                Text(hint).font(.system(size: 12)).foregroundStyle(T3.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            trailing
        }
    }
}

private struct OpenButton: View {
    let controller: QuestionCardController
    let kind: T3ButtonStyle.Kind

    var body: some View {
        Button {
            controller.openInT3Code()
        } label: {
            HStack(spacing: 6) {
                Text("Open in T3 Code")
                Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold))
            }
        }
        .buttonStyle(T3ButtonStyle(kind: kind, isCompact: true))
    }
}

// MARK: Pill

/// One line under the camera, for a moment, after a question is done.
private struct ConfirmationPill: View {
    let confirmation: QuestionCard.Confirmation
    let topInset: CGFloat

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(color)
            Text(title).foregroundStyle(T3.text)
            if let detail {
                Text(detail).foregroundStyle(T3.secondary)
            }
        }
        .font(.system(size: 12.5, weight: .medium))
        .lineLimit(1)
        .frame(height: 22)
        .padding(.horizontal, 18)
        .frame(minWidth: 300)
        .padding(.top, topInset)
        .padding(.bottom, 10)
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        switch confirmation {
        case .sent(let agent): "Answer sent to \(agent)"
        case .answeredElsewhere: "Answered in T3 Code"
        }
    }

    private var detail: String? {
        switch confirmation {
        case .sent: "· agent continues"
        case .answeredElsewhere: nil
        }
    }

    private var color: Color {
        switch confirmation {
        case .sent: T3.green
        case .answeredElsewhere: T3.secondary
        }
    }
}
