import NotchFleetKit
import SwiftUI

/// The card that grows out of the notch. The black shape springs out from the notch to
/// the card's size, and the content sharpens and fades in as the shape uncovers it. Folding
/// away runs the other way: the content fades while the shape draws back into the notch.
///
/// It's drawn as the notch itself, grown: pure black with no border or shadow, and top
/// corners that curve out into the menu bar the way the notch's own corners do.
struct NotchCardView: View {
    /// How far the top corners curve out into the menu bar.
    static let earRadius: CGFloat = 10
    /// The notch's own bottom corners, which the card folds back into.
    static let notchRadius: CGFloat = 10

    let card: NotchCard
    let controller: NotchCardController
    let onResize: (CGSize) -> Void

    @State private var contentSize: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isPill: Bool {
        if case .confirmed = card.phase { return true }
        return false
    }

    /// Open once the content has its size, so the shape grows straight to it.
    private var isOpen: Bool { card.isOpen && contentSize != .zero }

    private var outline: Outline {
        // With Reduce Motion the card fades in and out at its full size instead.
        guard isOpen || (reduceMotion && contentSize != .zero) else {
            return Outline(size: card.anchor.notchSize, ear: 0, radius: Self.notchRadius)
        }
        let ear = Self.earRadius
        return Outline(
            size: CGSize(width: contentSize.width + ear * 2, height: contentSize.height),
            ear: ear,
            radius: isPill ? 18 : 24
        )
    }

    var body: some View {
        let outline = outline
        ZStack(alignment: .top) {
            shape(outline)
                .opacity(reduceMotion && !isOpen ? 0 : 1)
                .animation(.easeInOut(duration: 0.2), value: isOpen)

            if card.phase != .hidden {
                content
                    .opacity(isOpen ? 1 : 0)
                    .scaleEffect(isOpen || reduceMotion ? 1 : 0.94, anchor: .top)
                    .blur(radius: isOpen || reduceMotion ? 0 : 6)
                    .animation(contentAnimation, value: isOpen)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // The content only shows inside the shape, so the shape uncovers it as it grows.
        .mask(alignment: .top) { shape(outline) }
        .ignoresSafeArea()
        .onChange(of: card.phase == .hidden) { _, isHidden in
            // The next card measures itself afresh before the shape grows.
            if isHidden { contentSize = .zero }
        }
        .environment(\.colorScheme, .dark)
    }

    private func shape(_ outline: Outline) -> some View {
        NotchShape(earRadius: outline.ear, bottomRadius: outline.radius)
            .fill(.black)
            .frame(width: outline.size.width, height: outline.size.height)
            .animation(shapeAnimation, value: outline)
    }

    /// Out with a little give, back in without it. Reduce Motion snaps the shape and fades.
    private var shapeAnimation: Animation? {
        if reduceMotion { return nil }
        return isOpen ? .spring(response: 0.42, dampingFraction: 0.8) : .spring(response: 0.34, dampingFraction: 0.94)
    }

    /// In just behind the shape, out ahead of it.
    private var contentAnimation: Animation {
        if reduceMotion { return .easeInOut(duration: 0.2) }
        return isOpen ? .spring(response: 0.34, dampingFraction: 0.9).delay(0.06) : .easeIn(duration: 0.12)
    }

    /// The card, or the one-line confirmation. Swapping one for the other cross-fades while
    /// the shape morphs to the new size. Each measures itself and spans the full width, so
    /// the one fading out stays put instead of moving with a container that shrinks.
    private var content: some View {
        ZStack(alignment: .top) {
            switch card.phase {
            case .hidden:
                EmptyView()
            case .confirmed(let confirmation):
                ConfirmationPill(confirmation: confirmation, topInset: card.anchor.notchSize.height)
                    .fixedSize()
                    .onGeometryChange(for: CGSize.self, of: \.size) { measure($0, isPill: true) }
                    .frame(maxWidth: .infinity, alignment: .top)
                    .transition(swap)
            case let phase:
                CardContent(card: card, controller: controller, phase: phase)
                    .padding(.top, card.anchor.notchSize.height + 8)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 14)
                    .frame(width: 480)
                    .modifier(ResultGestures(phase: phase, controller: controller))
                    .fixedSize()
                    .onGeometryChange(for: CGSize.self, of: \.size) { measure($0, isPill: false) }
                    .frame(maxWidth: .infinity, alignment: .top)
                    .transition(swap)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: isPill)
    }

    /// Only the card or pill that's on its way in sets the size, not the one fading out.
    private func measure(_ size: CGSize, isPill: Bool) {
        guard isPill == self.isPill, card.phase != .hidden else { return }
        contentSize = size
        onResize(CGSize(width: size.width + Self.earRadius * 2, height: size.height))
    }

    private var swap: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: .top))
    }
}

/// The shape's size and corners, animated together.
private struct Outline: Equatable {
    var size: CGSize
    var ear: CGFloat
    var radius: CGFloat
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

private struct CardContent: View {
    let card: NotchCard
    let controller: NotchCardController
    /// Given, not read from `card`, so a card fading out keeps showing what it showed.
    let phase: NotchCard.Phase

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if phase != .fleet && phase != .detail {
                CardHeader(header: card.header)
            }
            switch phase {
            case .fleet:
                FleetBody(card: card, controller: controller)
                    .transition(.opacity)
            case .detail:
                if let detail = card.detail {
                    DetailBody(card: card, controller: controller, detail: detail)
                        .transition(.opacity)
                }
            case .request(let request):
                RequestBody(controller: controller, request: request)
            case .result(let run):
                ResultBody(card: card, controller: controller, run: run)
            case .answering, .sending:
                if let form = card.form, let question = form.current {
                    QuestionBody(
                        card: card, controller: controller, form: form, question: question,
                        isSending: phase == .sending)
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
        // Going from the fleet to a thread and back cross-fades while the shape resizes.
        .animation(.easeOut(duration: 0.16), value: phase == .detail)
    }
}

/// Status, machine and age, then the thread's title, then its project and model.
private struct CardHeader: View {
    let header: NotchCard.Header

    /// T3 Code's name, color and icon for each kind of wait, and for how a run ended.
    private var status: (label: String, color: Color, symbol: String) {
        switch header.status {
        case .request(.question): ("Input", T3.indigo, "questionmark.bubble")
        case .request(.approval): ("Approval", T3.amber, "checkmark.shield")
        case .request(.wait): ("Waiting", T3.amber, "hourglass")
        case .request(.guestRequest): ("Guest", T3.pink, "person.crop.circle.badge.clock")
        case .finished: ("Done", T3.green, "checkmark.circle")
        case .failed: ("Failed", T3.red, "exclamationmark.circle")
        }
    }

    var body: some View {
        let status = status
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: status.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(status.color)
                Text(status.label).fontWeight(.medium).foregroundStyle(status.color)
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
    let card: NotchCard
    let controller: NotchCardController
    let form: QuestionForm
    let question: UserQuestion
    let isSending: Bool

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
    /// Commands, paths and names, in a monospaced font.
    var isCode = false
    var lineLimit: Int?

    var body: some View {
        Text(text)
            .font(isCode ? .system(size: 12, design: .monospaced) : .system(size: 12.5))
            .foregroundStyle(Color(hex: 0xE5E5E5))
            .lineSpacing(2)
            .lineLimit(lineLimit)
            .truncationMode(.tail)
            .textSelection(.enabled)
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
    let controller: NotchCardController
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
    let controller: NotchCardController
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

// MARK: Requests

/// What an approval, wait or guest message asks for, and the way to T3 Code, where it's
/// finished. Return opens it, Esc is Later.
private struct RequestBody: View {
    let controller: NotchCardController
    let request: NotchCard.WaitingRequest

    var body: some View {
        let content = RequestContent(request)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: content.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(content.color)
                    .frame(width: 14)
                Text(content.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(T3.text)
                    .lineLimit(2)
            }
            if let inset = content.inset {
                Inset(text: inset, isCode: content.isCode, lineLimit: 6)
            }
            if let note = content.note {
                Text(note)
                    .font(.system(size: 12))
                    .foregroundStyle(T3.muted)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)

        HStack(spacing: 8) {
            Text(content.hint).font(.system(size: 12)).foregroundStyle(T3.secondary).lineLimit(1)
            Spacer(minLength: 8)
            Button("Later") { controller.later() }
                .buttonStyle(T3ButtonStyle(kind: .outline, isCompact: true))
                .help("Hide this for 5 minutes (Esc)")
            OpenButton(controller: controller, kind: .primary)
        }
    }
}

/// The words and icon for a request, using T3 Code's own names for approvals.
private struct RequestContent {
    var title: String
    var symbol: String
    var color: Color
    /// The command, path or name, shown as it is.
    var inset: String?
    var isCode = true
    var note: String?
    var hint = "Finish it in T3 Code"

    init(_ request: NotchCard.WaitingRequest) {
        color = T3.amber
        switch (request.kind, request.detail) {
        case (.guestRequest, _):
            let name = request.askedBy.map { "\($0) (guest)" } ?? "A guest"
            title = "\(name) wants to send a message"
            symbol = "person.crop.circle.badge.clock"
            color = T3.pink
            note = "Guest messages wait until you send or dismiss them."
            hint = "Send or dismiss in T3 Code"
        case (_, .approval(let prompt?, _, _)):
            title = "\(request.agent.capitalizedFirst) wants your approval"
            symbol = "checkmark.shield"
            inset = prompt
            hint = "Approve or decline in T3 Code"
        case (_, .approval(nil, let kind, let reason)):
            (title, symbol) = Self.approval(kind)
            note = reason
            hint = "Approve or decline in T3 Code"
        case (_, .secret(let name)):
            title = "Secret requested"
            symbol = "key"
            color = T3.indigo
            inset = name
            note = "Secrets are never typed into NotchFleet."
        case (_, .machineLink(let address)):
            title = "Machine link requested"
            symbol = "link"
            color = T3.indigo
            inset = address
            note = "Pairing codes are never typed into NotchFleet."
        case (_, .move(let machine)):
            title = machine.map { "Wants to move this thread to \($0)" } ?? "Wants to move this thread"
            symbol = "arrow.right.circle"
            color = T3.indigo
        case (_, .feedback):
            title = "Wants to send a report to the T3 team"
            symbol = "text.bubble"
            color = T3.indigo
            note = "Review what it sends in T3 Code."
        case (.approval, nil):
            title = "\(request.agent.capitalizedFirst) wants your approval"
            symbol = "checkmark.shield"
            note = "Open the thread to see what the agent wants to do."
            hint = "Approve or decline in T3 Code"
        case (_, nil):
            title = "Waiting for you"
            symbol = "hourglass"
            note = "Something in T3 Code needs you, like a secret or a sign-in step."
        }
    }

    private static func approval(_ kind: RequestDetail.ApprovalKind?) -> (String, String) {
        switch kind {
        case .command: ("Command approval", "terminal")
        case .fileChange: ("File change approval", "doc.badge.ellipsis")
        case .fileRead: ("File read approval", "doc.text.magnifyingglass")
        case .permission: ("App permission approval", "lock.shield")
        case .appRequest: ("App access approval", "puzzlepiece.extension")
        case nil: ("Approval needed", "checkmark.shield")
        }
    }
}

extension String {
    /// "the agent" as the start of a sentence.
    fileprivate var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

// MARK: Results

/// What a run ended with. A finished run shows the agent's last message and leaves on its
/// own. A failure says why it stopped, with a way to the thread.
private struct ResultBody: View {
    let card: NotchCard
    let controller: NotchCardController
    let run: NotchCard.RunCard

    var body: some View {
        switch run.result {
        case .finished:
            if let message = run.detail?.message {
                Text(message)
                    .font(.system(size: 12.5))
                    .foregroundStyle(T3.muted)
                    .lineSpacing(3)
                    .lineLimit(3)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let followUp = card.followUp {
                FollowUpRow(card: card, controller: controller, followUp: followUp)
            }
            if let countdown = card.countdown {
                CountdownBar(countdown: countdown, color: T3.green)
            }
        case .failed:
            T3Note(text: failure, color: T3.red, symbol: "exclamationmark.circle")
                .lineLimit(4)
            HStack(spacing: 8) {
                Spacer(minLength: 8)
                Button("Dismiss") { controller.dismiss() }
                    .buttonStyle(T3ButtonStyle(kind: .ghost, isCompact: true))
                    .help("Dismiss (Esc)")
                OpenButton(controller: controller, kind: .primary)
            }
        }
    }

    /// What the provider said, or else T3 Code's name for the error.
    private var failure: String {
        let failure = run.detail?.failure
        return failure?.message ?? failure?.title ?? "The run stopped with an error. The thread has the details."
    }
}

/// A reply to a finished run, on its Done card. The card stays until it's sent.
private struct FollowUpRow: View {
    let card: NotchCard
    let controller: NotchCardController
    let followUp: NotchCard.FollowUp

    var body: some View {
        ReplyField(
            reply: followUp,
            placeholder: "Reply to \(followUp.agent)…",
            text: Binding(
                get: { card.followUp?.draft.text ?? "" },
                set: { card.followUp?.draft.text = $0 }
            ),
            isTyping: Binding(
                get: { card.isTyping },
                set: { isTyping in
                    card.isTyping = isTyping
                    if isTyping { controller.startFollowUp() } else { controller.endFollowUp() }
                }
            ),
            send: { controller.sendFollowUp() }
        )
    }
}

/// A message for the agent, sent as the thread's next turn. Like the answer field, it takes
/// the keyboard only when clicked. Return sends.
private struct ReplyField: View {
    let reply: NotchCard.FollowUp
    let placeholder: String
    let text: Binding<String>
    let isTyping: Binding<Bool>
    let send: () -> Void

    private var isSending: Bool { reply.status == .sending }

    var body: some View {
        if case .notSent(let reason) = reply.status {
            T3Note(text: reason, color: T3.red, symbol: "exclamationmark.circle")
        }
        HStack(alignment: .bottom, spacing: 8) {
            AnswerField(placeholder: placeholder, text: text, isTyping: isTyping)
                .disabled(isSending)
            if reply.draft.message != nil || isSending {
                Button(action: send) {
                    if isSending {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.mini).tint(.white)
                            Text("Sending")
                        }
                    } else if case .notSent = reply.status {
                        Label("Retry", systemImage: "arrow.clockwise")
                    } else {
                        Text("Send")
                    }
                }
                .buttonStyle(T3ButtonStyle(kind: .primary, isCompact: true))
                .disabled(isSending)
                .help("Send (Return)")
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.12), value: reply.draft.message == nil)
    }
}

/// How long a result has left. It drains while the card waits and stops while held.
private struct CountdownBar: View {
    let countdown: Countdown
    let color: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !countdown.isRunning)) { context in
            let fraction = countdown.fraction(at: context.date)
            Capsule()
                .fill(Color.white.opacity(0.08))
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule().fill(color.opacity(0.8)).frame(width: proxy.size.width * fraction)
                    }
                }
        }
        .frame(height: 2)
        .padding(.horizontal, 8)
        .padding(.top, 2)
        .padding(.bottom, -6)
        .accessibilityHidden(true)
    }
}

/// A result stays while the pointer is on it. Clicking a finished one opens its thread, the
/// way clicking a notification does. The fleet view stays while the pointer is on it.
private struct ResultGestures: ViewModifier {
    let phase: NotchCard.Phase
    let controller: NotchCardController

    func body(content: Content) -> some View {
        if case .result(let run) = phase {
            content
                .contentShape(Rectangle())
                .onHover { controller.hover($0) }
                .onTapGesture { if run.result == .finished { controller.openInT3Code() } }
                .accessibilityAction(named: "Open in T3 Code") { controller.openInT3Code() }
        } else if phase == .fleet || phase == .detail {
            content
                .contentShape(Rectangle())
                .onHover { controller.fleetHovered($0) }
        } else {
            content
        }
    }
}

// MARK: Fleet

/// What needs you, what's working, and what's ready for review, each under its own heading.
/// Clicking a row opens it up close, or a request's card. Pointing at a row offers Open in
/// T3 Code, and Clear for a run ready for review.
private struct FleetBody: View {
    let card: NotchCard
    let controller: NotchCardController

    var body: some View {
        let fleet = card.fleet
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(T3.blue)
                Text("Fleet").fontWeight(.medium).foregroundStyle(T3.text)
                Text("·").foregroundStyle(T3.dim)
                Text(card.header.machine).foregroundStyle(T3.secondary)
                Spacer(minLength: 8)
                if card.fleetNote == nil, !fleet.rows.isEmpty {
                    let needsYou = fleet.needsYouCount > 0
                    HStack(spacing: 6) {
                        if needsYou {
                            Circle().fill(T3.amber).frame(width: 6, height: 6)
                        }
                        Text(fleet.headline)
                            .fontWeight(needsYou ? .medium : .regular)
                            .foregroundStyle(needsYou ? T3.text : T3.secondary)
                    }
                    .lineLimit(1)
                }
            }
            .font(.system(size: 12))
            .accessibilityElement(children: .combine)

            if let note = card.fleetNote {
                T3Note(text: note, color: T3.amber, symbol: "exclamationmark.triangle")
            } else if fleet.rows.isEmpty {
                Text("No agents are running. Peek perks up when one starts.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(T3.muted)
                    .padding(.bottom, 2)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(fleet.sections) { section in
                        VStack(alignment: .leading, spacing: 1) {
                            SectionHeading(section: section.section, controller: controller)
                            ForEach(section.rows) { row in
                                FleetRowView(
                                    row: row,
                                    project: card.projects[row.threadID],
                                    startedAt: row.runID.flatMap { card.runStarts[$0] },
                                    controller: controller
                                )
                            }
                        }
                    }
                }
                if fleet.hiddenCount > 0 {
                    Text("\(fleet.hiddenCount) more in T3 Code")
                        .font(.system(size: 12))
                        .foregroundStyle(T3.secondary)
                        .padding(.horizontal, 8)
                }
            }
        }
    }
}

/// A section's name, with Clear beside Ready for review.
private struct SectionHeading: View {
    let section: FleetOverview.Section
    let controller: NotchCardController

    var body: some View {
        HStack(spacing: 8) {
            Text(section.title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(T3.secondary)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if section == .review {
                Button("Clear") { controller.clearReview() }
                    .buttonStyle(QuietButtonStyle())
                    .help("Take every run out of Ready for review")
            }
        }
        .frame(height: 18)
        .padding(.horizontal, 8)
    }
}

/// One thread: what it's doing, its title, project and model, and how long its run has gone
/// or how long ago it ended.
private struct FleetRowView: View {
    let row: FleetRow
    let project: String?
    let startedAt: Date?
    let controller: NotchCardController

    @State private var isHovered = false

    var body: some View {
        let look = Self.look(row.state)
        HStack(spacing: 10) {
            Image(systemName: look.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(look.color)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(T3.text)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(look.label).foregroundStyle(Self.isLabelColored(row.state) ? look.color : T3.secondary)
                    if !meta.isEmpty {
                        Text("·").foregroundStyle(T3.dim)
                        Circle().fill(CardHeader.providerColor(row.providerInstanceID)).frame(width: 6, height: 6)
                        Text(meta).foregroundStyle(T3.secondary)
                    }
                }
                .font(.system(size: 11.5))
                .lineLimit(1)
            }
            Spacer(minLength: 8)
            trailing
        }
        .frame(minHeight: 30)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.white.opacity(isHovered ? 0.05 : 0))
        )
        .contentShape(Rectangle())
        .onTapGesture { controller.selectRow(row) }
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .help(hint)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(Text(hint))
        .accessibilityAction { controller.selectRow(row) }
        .accessibilityAction(named: "Open in T3 Code") { controller.openThread(row) }
        .accessibilityActions {
            if row.state.isEnded {
                Button("Clear") { controller.clearReview(row) }
            }
        }
    }

    /// The time when the pointer is elsewhere, and Open in T3 Code, with Clear for an ended
    /// run, when it's on the row.
    @ViewBuilder private var trailing: some View {
        if isHovered {
            HStack(spacing: 2) {
                if row.state.isEnded {
                    RowIconButton(symbol: "xmark", help: "Clear") { controller.clearReview(row) }
                }
                RowIconButton(symbol: "arrow.up.right", help: "Open in T3 Code") { controller.openThread(row) }
            }
        } else if row.state.needsYou {
            Text(row.state == .question ? "Answer" : "Show")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(T3.text)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(Capsule().strokeBorder(T3.input))
        } else if let startedAt {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(RunTime.text(for: context.date.timeIntervalSince(startedAt)))
            }
            .font(.system(size: 12))
            .foregroundStyle(T3.secondary)
            .monospacedDigit()
        } else if let endedAt = row.endedAt {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Text(CardHeader.age(from: endedAt, to: context.date))
            }
            .font(.system(size: 12))
            .foregroundStyle(T3.secondary)
            .monospacedDigit()
        }
    }

    private var hint: String {
        switch row.state {
        case .question: "Answer in the notch"
        case .approval, .waiting, .guestRequest: "Show what it's waiting for"
        default: "See what it's doing"
        }
    }

    private var meta: String {
        [project, row.model.map(AgentNames.model)].compactMap(\.self).joined(separator: " · ")
    }

    /// Waits and ended runs say so in color. Work in progress stays quiet.
    static func isLabelColored(_ state: FleetRow.State) -> Bool {
        state.needsYou || state.isEnded
    }

    /// T3 Code's colors and icons for each kind of wait, as on the cards.
    static func look(_ state: FleetRow.State) -> (label: String, color: Color, symbol: String) {
        switch state {
        case .question: ("Asked you a question", T3.indigo, "questionmark.bubble")
        case .approval: ("Wants your approval", T3.amber, "checkmark.shield")
        case .waiting: ("Waiting for you", T3.amber, "hourglass")
        case .guestRequest: ("Guest message waiting", T3.pink, "person.crop.circle.badge.clock")
        case .working: ("Working", T3.blue, "ellipsis.circle")
        case .starting: ("Starting", T3.secondary, "clock")
        case .queued: ("Queued", T3.secondary, "clock")
        case .finished: ("Done", T3.green, "checkmark.circle")
        case .failed: ("Failed", T3.red, "exclamationmark.circle")
        }
    }
}

/// A small icon button for a row, shown while the pointer is on it.
private struct RowIconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isHovered ? T3.text : T3.muted)
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.white.opacity(isHovered ? 0.08 : 0))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(Text(help))
    }
}

/// Text that acts as a button, for small actions beside headings.
private struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        QuietButton(configuration: configuration)
    }

    private struct QuietButton: View {
        let configuration: Configuration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(isHovered || configuration.isPressed ? T3.text : T3.secondary)
                .contentShape(Rectangle())
                .onHover { isHovered = $0 }
        }
    }
}

// MARK: Thread

/// One thread up close: how its run is going or how it ended, the agent's latest message, its
/// newest steps, the files it changed, and Reply and Stop. Esc goes back to the fleet.
private struct DetailBody: View {
    let card: NotchCard
    let controller: NotchCardController
    let detail: NotchCard.ThreadDetail

    var body: some View {
        let row = detail.row
        let look = FleetRowView.look(row.state)
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Button {
                    controller.backToFleet()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                        Text("Fleet")
                    }
                }
                .buttonStyle(QuietButtonStyle())
                .help("Back to the fleet (Esc)")
                Text("·").foregroundStyle(T3.dim)
                Image(systemName: look.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(look.color)
                Text(look.label).fontWeight(.medium).foregroundStyle(look.color)
                Text("·").foregroundStyle(T3.dim)
                Text(card.header.machine).foregroundStyle(T3.secondary).lineLimit(1)
                Spacer(minLength: 8)
                time
            }
            .font(.system(size: 12))

            Text(row.title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(T3.text)
                .lineLimit(2)
                .padding(.top, 2)

            if !meta.isEmpty {
                HStack(spacing: 6) {
                    Circle().fill(CardHeader.providerColor(row.providerInstanceID)).frame(width: 6, height: 6)
                    Text(meta).lineLimit(1)
                }
                .font(.system(size: 12))
                .foregroundStyle(T3.secondary)
            }
        }
        .accessibilityElement(children: .combine)

        if let activity = detail.activity {
            ActivityView(activity: activity, expanded: detail.expanded, controller: controller)
        } else if let error = detail.readError {
            T3Note(text: error, color: T3.amber, symbol: "exclamationmark.triangle")
        } else {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Reading the thread…").font(.system(size: 12.5)).foregroundStyle(T3.muted)
            }
        }

        if case .notStopped(let reason) = detail.stop {
            T3Note(text: reason, color: T3.red, symbol: "exclamationmark.circle")
        }

        if let reply = detail.reply {
            ReplyField(
                reply: reply,
                placeholder: row.state.section == .working
                    ? "Message for \(reply.agent), sent when this turn ends…" : "Reply to \(reply.agent)…",
                text: Binding(
                    get: { card.detail?.reply?.draft.text ?? "" },
                    set: { card.detail?.reply?.draft.text = $0 }
                ),
                isTyping: Binding(
                    get: { card.isTyping },
                    set: { controller.detailTypingChanged($0) }
                ),
                send: { controller.sendDetailReply() }
            )
        }

        HStack(spacing: 8) {
            if detail.canStop {
                StopButton(stop: detail.stop) { controller.stopDetailRun() }
            }
            Spacer(minLength: 8)
            Button {
                controller.openThread(row)
            } label: {
                HStack(spacing: 6) {
                    Text("Open in T3 Code")
                    Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold))
                }
            }
            .buttonStyle(T3ButtonStyle(kind: .outline, isCompact: true))
        }
    }

    private var meta: String {
        [card.projects[detail.row.threadID], detail.row.model.map(AgentNames.model)]
            .compactMap(\.self).joined(separator: " · ")
    }

    /// How long the run has gone, or how long ago it ended.
    @ViewBuilder private var time: some View {
        if let startedAt = detail.row.runID.flatMap({ card.runStarts[$0] }) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(RunTime.text(for: context.date.timeIntervalSince(startedAt)))
            }
            .foregroundStyle(T3.secondary)
            .monospacedDigit()
        } else if let endedAt = detail.row.endedAt {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                Text(CardHeader.age(from: endedAt, to: context.date))
            }
            .foregroundStyle(T3.secondary)
            .monospacedDigit()
        }
    }
}

/// The agent's latest message, its newest steps, and the files the run changed.
private struct ActivityView: View {
    let activity: ThreadActivity
    let expanded: Set<String>
    let controller: NotchCardController

    var body: some View {
        if let message = activity.message {
            Text(message)
                .font(.system(size: 12.5))
                .foregroundStyle(T3.muted)
                .lineSpacing(3)
                .lineLimit(4)
                .truncationMode(.tail)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        if !activity.steps.isEmpty {
            VStack(alignment: .leading, spacing: 1) {
                Text("Latest steps")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(T3.secondary)
                    .frame(height: 18)
                    .padding(.horizontal, 8)
                    .accessibilityAddTraits(.isHeader)
                ForEach(activity.steps) { step in
                    StepRow(step: step, isExpanded: expanded.contains(step.id)) { controller.toggleStep(step.id) }
                }
            }
        }
        if !activity.changedFiles.isEmpty {
            ChangedFilesView(activity: activity)
        }
        if activity.isEmpty {
            Text("Nothing to show yet.").font(.system(size: 12.5)).foregroundStyle(T3.muted)
        }
    }
}

/// One step. Clicking a step with output shows it: what a command printed, or a file's diff.
private struct StepRow: View {
    let step: ActivityStep
    let isExpanded: Bool
    let toggle: () -> Void

    @State private var isHovered = false

    private var canExpand: Bool { step.output != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(step.status == .failed ? T3.red : T3.secondary)
                    .frame(width: 16)
                Text(step.title)
                    .font(step.kind == .command ? .system(size: 12, design: .monospaced) : .system(size: 12.5))
                    .foregroundStyle(T3.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let place = step.place {
                    Text(place).font(.system(size: 11.5)).foregroundStyle(T3.secondary).lineLimit(1)
                        .truncationMode(.head)
                }
                Spacer(minLength: 6)
                status
                if canExpand {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(T3.secondary)
                        .frame(width: 10)
                }
            }
            .frame(minHeight: 22)
            .contentShape(Rectangle())
            .onTapGesture { if canExpand { toggle() } }

            if isExpanded {
                OutputView(step: step)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.white.opacity(isHovered && canExpand ? 0.04 : 0))
        )
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(canExpand ? .isButton : [])
        .accessibilityHint(canExpand ? Text(isExpanded ? "Hides the output" : "Shows the output") : Text(""))
    }

    @ViewBuilder private var status: some View {
        switch step.status {
        case .running:
            ProgressView().controlSize(.mini)
        case .failed:
            Text("Failed").font(.system(size: 11.5, weight: .medium)).foregroundStyle(T3.red)
        case .done:
            if let additions = step.additions, let deletions = step.deletions {
                LineCounts(additions: additions, deletions: deletions)
            }
        }
    }

    private var symbol: String {
        switch step.kind {
        case .command: "terminal"
        case .fileChange: "doc.text"
        case .tool: "wrench.and.screwdriver"
        case .error: "exclamationmark.circle"
        }
    }
}

/// A step's output, short enough for the notch: a command's first and last lines, or a
/// diff's first lines in color. It can be selected and copied.
private struct OutputView: View {
    let step: ActivityStep

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(attributed)
                .font(.system(size: 11.5, design: .monospaced))
                .lineSpacing(1.5)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if step.isCut {
                Text("T3 Code cut this short. Open the thread for the rest.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(T3.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(hex: 0x0A0A0A)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(T3.border))
        .padding(.leading, 24)
    }

    private var attributed: AttributedString {
        var text = AttributedString()
        let isDiff = step.kind == .fileChange
        for (index, line) in step.outputLines.enumerated() {
            if index > 0 { text.append(AttributedString("\n")) }
            switch line {
            case .text(let content):
                var part = AttributedString(content.isEmpty ? " " : content)
                part.foregroundColor = isDiff ? Self.diffColor(content) : Color(hex: 0xD4D4D4)
                text.append(part)
            case .skipped(let count):
                var part = AttributedString("⋯ \(count) more \(count == 1 ? "line" : "lines")")
                part.foregroundColor = T3.secondary
                text.append(part)
            }
        }
        return text
    }

    private static func diffColor(_ line: String) -> Color {
        if line.hasPrefix("+") { return T3.green }
        if line.hasPrefix("-") { return T3.red }
        if line.hasPrefix("@@") { return T3.indigo }
        return Color(hex: 0xD4D4D4)
    }
}

/// The files a run changed, with the lines added and removed.
private struct ChangedFilesView: View {
    /// How many files are named. The rest are counted.
    private static let shownLimit = 3

    let activity: ThreadActivity

    var body: some View {
        let files = activity.changedFiles
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(files.count == 1 ? "1 file changed" : "\(files.count) files changed")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(T3.secondary)
                Spacer(minLength: 8)
                LineCounts(additions: activity.additions, deletions: activity.deletions)
            }
            .frame(height: 18)
            ForEach(files.prefix(Self.shownLimit), id: \.path) { file in
                HStack(spacing: 8) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(T3.secondary)
                        .frame(width: 16)
                    Text(file.name).font(.system(size: 12.5)).foregroundStyle(T3.text).lineLimit(1)
                    Spacer(minLength: 8)
                    LineCounts(additions: file.additions, deletions: file.deletions)
                }
            }
            if files.count > Self.shownLimit {
                Text("\(files.count - Self.shownLimit) more")
                    .font(.system(size: 11.5))
                    .foregroundStyle(T3.secondary)
                    .padding(.leading, 24)
            }
        }
        .padding(.horizontal, 8)
        .accessibilityElement(children: .combine)
    }
}

/// "+12 −3" in green and red.
private struct LineCounts: View {
    let additions: Int
    let deletions: Int

    var body: some View {
        HStack(spacing: 4) {
            Text("+\(additions)").foregroundStyle(T3.green)
            Text("−\(deletions)").foregroundStyle(T3.red)
        }
        .font(.system(size: 11.5, weight: .medium))
        .monospacedDigit()
        .accessibilityLabel(Text("\(additions) added, \(deletions) removed"))
    }
}

/// Stop, which asks for a second click before it stops the run.
private struct StopButton: View {
    let stop: NotchCard.ThreadDetail.Stop
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            switch stop {
            case .confirming:
                Label("Click again to stop", systemImage: "stop.fill")
                    .foregroundStyle(T3.red)
            case .stopping:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Stopping")
                }
            case .idle, .notStopped:
                Label("Stop", systemImage: "stop.fill")
            }
        }
        .buttonStyle(T3ButtonStyle(kind: .ghost, isCompact: true))
        .disabled(stop == .stopping)
        .help("Stop this run. Click twice.")
    }
}

// MARK: Pill

/// One line under the camera, for a moment, after a question is done.
private struct ConfirmationPill: View {
    let confirmation: NotchCard.Confirmation
    let topInset: CGFloat

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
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
        case .messageSent(let agent): "Message sent to \(agent)"
        case .messageQueued(let agent): "Message queued for \(agent)"
        case .stopped(let agent): "Stopped \(agent)"
        case .answeredElsewhere: "Answered in T3 Code"
        case .handledInT3Code: "Handled in T3 Code"
        }
    }

    private var detail: String? {
        switch confirmation {
        case .sent, .messageSent: "· agent continues"
        case .messageQueued: "· sent when this turn ends"
        case .answeredElsewhere, .handledInT3Code, .stopped: nil
        }
    }

    private var symbol: String {
        if case .stopped = confirmation { return "stop.circle" }
        return "checkmark.circle"
    }

    private var color: Color {
        switch confirmation {
        case .sent, .messageSent, .messageQueued: T3.green
        case .answeredElsewhere, .handledInT3Code, .stopped: T3.secondary
        }
    }
}
