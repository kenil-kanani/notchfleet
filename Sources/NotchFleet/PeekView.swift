import NotchFleetKit
import SwiftUI

/// Peek beside the notch. It slides out from under the notch when it has something to say
/// and slides back when it doesn't.
struct PeekView: View {
    let model: AppModel
    /// The pointer came onto Peek or left it.
    var onHover: (Bool) -> Void = { _ in }
    /// Peek was clicked.
    var onClick: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let status = model.peekStatus
        ZStack(alignment: .topLeading) {
            if let status, let layout = model.layout {
                PeekBody(status: status, layout: layout, animates: model.peekAnimates && !reduceMotion)
                    .contentShape(Rectangle())
                    .onHover(perform: onHover)
                    .onTapGesture(perform: onClick)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint(Text("Shows what each of your agents is doing"))
                    .accessibilityAction { onClick() }
                    .transition(
                        .move(edge: layout.hasNotch ? .leading : .top).combined(with: .opacity)
                    )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
        .ignoresSafeArea()
        .animation(.spring(response: 0.42, dampingFraction: 0.82), value: status)
    }
}

/// Peek's black shape with the eyes in it.
private struct PeekBody: View {
    let status: PeekStatus
    let layout: NotchLayout
    let animates: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            UnevenRoundedRectangle(
                bottomLeadingRadius: layout.bottomLeftRadius,
                bottomTrailingRadius: layout.bottomRightRadius,
                style: .continuous
            )
            .fill(.black)

            PeekEyesView(appearance: status.appearance, animates: animates)
                .offset(x: layout.eyesOrigin.x, y: layout.eyesOrigin.y)
        }
        .frame(width: layout.frame.width, height: layout.frame.height)
        .accessibilityElement()
        .accessibilityLabel(Text("Peek: \(status.summary)"))
    }
}

/// Peek's eyes at real size, 16 × 12 pt, with blinks and small glances.
struct PeekEyesView: View {
    let appearance: PeekAppearance
    let animates: Bool

    @State private var openness: CGFloat = 1
    @State private var drift: CGFloat = 0

    var body: some View {
        EyesShape(shape: appearance.shape)
            .fill(Color(appearance.tint))
            .frame(width: PeekEyes.size.width, height: PeekEyes.size.height)
            .scaleEffect(x: 1, y: openness, anchor: .center)
            .offset(x: drift)
            .shadow(color: appearance.glow.map(Color.init) ?? .clear, radius: 2.4)
            .id(appearance.shape)
            .transition(.scale(scale: 0.6).combined(with: .opacity))
            .task(id: animates && appearance.blinks) {
                guard animates, appearance.blinks else { return }
                await blinkForever()
            }
            .task(id: animates && appearance.drifts) {
                guard animates, appearance.drifts else {
                    drift = 0
                    return
                }
                await driftForever()
            }
    }

    private func blinkForever() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(Double.random(in: 3.5...6.5)))
            guard !Task.isCancelled else { break }
            withAnimation(.easeIn(duration: 0.07)) { openness = 0.1 }
            try? await Task.sleep(for: .milliseconds(110))
            withAnimation(.easeOut(duration: 0.12)) { openness = 1 }
        }
        openness = 1
    }

    private func driftForever() async {
        let glances: [CGFloat] = [1.6, 0, -1.6, 0]
        var next = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(Double.random(in: 1.4...2.6)))
            guard !Task.isCancelled else { break }
            withAnimation(.easeInOut(duration: 0.6)) { drift = glances[next] }
            next = (next + 1) % glances.count
        }
        drift = 0
    }
}

/// Peek's eyes as a SwiftUI shape, scaled to fill the frame it's given.
struct EyesShape: Shape {
    let shape: EyeShape

    func path(in rect: CGRect) -> Path {
        let scale = CGAffineTransform(
            scaleX: rect.width / PeekEyes.size.width,
            y: rect.height / PeekEyes.size.height
        )
        let place = scale.concatenating(CGAffineTransform(translationX: rect.minX, y: rect.minY))
        return Path(PeekEyes.path(for: shape)).applying(place)
    }
}

extension Color {
    init(_ color: PeekColor) {
        self.init(.sRGB, red: color.red, green: color.green, blue: color.blue)
    }
}
