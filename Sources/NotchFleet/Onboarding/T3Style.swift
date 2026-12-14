import NotchFleetKit
import SwiftUI

/// Colors and controls that follow T3 Code's dark UI (from apps/web/src/index.css), so
/// NotchFleet's windows feel like part of T3 Code.
enum T3 {
    static let surface = Color(hex: 0x111111)
    static let text = Color(hex: 0xF5F5F5)
    static let muted = Color(hex: 0xA3A3A3)
    static let secondary = Color(hex: 0x8F8F8F)
    static let dim = Color(hex: 0x5C5C5C)
    static let border = Color.white.opacity(0.08)
    static let input = Color.white.opacity(0.11)
    static let primary = Color(hex: 0x346BF1)

    static let green = Color(hex: 0x34D399)
    static let amber = Color(hex: 0xFBBF24)
    static let indigo = Color(hex: 0xA5B4FC)
    static let blue = Color(hex: 0x60A5FA)
    static let red = Color(hex: 0xF87171)
    /// Guest requests.
    static let pink = Color(hex: 0xF0ABFC)
}

extension Color {
    init(hex: UInt32) {
        self.init(PeekColor(hex: hex))
    }
}

// MARK: Buttons

struct T3ButtonStyle: ButtonStyle {
    enum Kind {
        case primary
        case outline
        case ghost
    }

    var kind: Kind
    /// 28 pt tall with 13 pt text, for cards in the notch. Windows use 32 pt.
    var isCompact = false

    func makeBody(configuration: Configuration) -> some View {
        T3ButtonBody(kind: kind, isCompact: isCompact, isPressed: configuration.isPressed) { configuration.label }
    }
}

private struct T3ButtonBody<Label: View>: View {
    let kind: T3ButtonStyle.Kind
    let isCompact: Bool
    let isPressed: Bool
    @ViewBuilder let label: Label

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        label
            .font(.system(size: isCompact ? 13 : 14, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, isCompact ? 10 : 12)
            .frame(height: isCompact ? 28 : 32)
            .foregroundStyle(foreground)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(background))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(kind == .outline ? T3.input : .clear, lineWidth: 1)
            }
            .overlay(alignment: .top) {
                if kind == .primary {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.16), .clear], startPoint: .top, endPoint: .center),
                            lineWidth: 1
                        )
                }
            }
            .opacity(isEnabled ? 1 : 0.64)
            .scaleEffect(isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: isPressed)
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .contentShape(Rectangle())
            .onHover { isHovered = $0 && isEnabled }
    }

    private var foreground: Color {
        switch kind {
        case .primary: .white
        case .outline: T3.text
        case .ghost: isHovered ? T3.text : T3.muted
        }
    }

    private var background: Color {
        switch kind {
        case .primary: isHovered ? T3.primary.mix(with: .white, by: 0.08) : T3.primary
        case .outline: isHovered ? Color.white.opacity(0.06) : Color(hex: 0x0A0A0A)
        case .ghost: isHovered ? Color.white.opacity(0.05) : .clear
        }
    }
}

extension Color {
    /// Blends toward another color. A small stand-in for `Color.mix`, which needs macOS 15.
    func mix(with other: Color, by amount: Double) -> Color {
        let base = NSColor(self).usingColorSpace(.sRGB) ?? .black
        let top = NSColor(other).usingColorSpace(.sRGB) ?? .white
        return Color(
            .sRGB,
            red: base.redComponent + (top.redComponent - base.redComponent) * amount,
            green: base.greenComponent + (top.greenComponent - base.greenComponent) * amount,
            blue: base.blueComponent + (top.blueComponent - base.blueComponent) * amount
        )
    }
}

// MARK: Pieces

/// A small colored label, like "Running" or "Recommended".
struct T3Badge: View {
    let text: String
    var color: Color?

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(color ?? T3.muted)
            .padding(.horizontal, 6)
            .frame(height: 18)
            .background(RoundedRectangle(cornerRadius: 4).fill((color ?? .white).opacity(color == nil ? 0.06 : 0.16)))
            .fixedSize()
    }
}

/// A tinted box with an icon, for things worth knowing.
struct T3Note: View {
    let text: String
    var color: Color = T3.blue
    var symbol = "info.circle"

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(color)
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(T3.text)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(color.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(color.opacity(0.22)))
    }
}

/// Secondary text under a control.
struct T3Hint: View {
    let text: String
    var color = T3.secondary

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A selectable card with a radio dot, a title and a description.
struct T3RadioCard<Tag: View>: View {
    let title: String
    let detail: String
    let isSelected: Bool
    @ViewBuilder var tag: Tag
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    Circle()
                        .strokeBorder(isSelected ? .clear : Color.white.opacity(0.2), lineWidth: 1)
                        .background(Circle().fill(isSelected ? T3.primary : .clear))
                    if isSelected {
                        Circle().fill(.white).frame(width: 6, height: 6)
                    }
                }
                .frame(width: 16, height: 16)
                .padding(.top, 2)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(T3.text)
                        tag
                    }
                    Text(detail)
                        .font(.system(size: 12.5))
                        .foregroundStyle(T3.muted)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(T3SelectableBackground(isSelected: isSelected))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A machine with an icon, a name, details and something on the right.
struct T3MachineRow<Trailing: View>: View {
    let symbol: String
    let name: String
    let detail: String
    var isSelected = false
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .foregroundStyle(T3.muted)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.06)))
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 14, weight: .medium)).foregroundStyle(T3.text)
                Text(detail).font(.system(size: 12)).foregroundStyle(T3.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(T3SelectableBackground(isSelected: isSelected))
    }
}

struct T3SelectableBackground: View {
    let isSelected: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(isSelected ? T3.primary.opacity(0.08) : Color.white.opacity(0.025))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? T3.primary.opacity(0.55) : T3.border)
            )
    }
}

/// A text field with T3 Code's input look.
struct T3TextField: View {
    let placeholder: String
    @Binding var text: String
    var isInvalid = false
    var onSubmit: () -> Void = {}

    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(T3.secondary))
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(T3.text)
            .focused($isFocused)
            .onSubmit(onSubmit)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(ringColor, lineWidth: 1)
            )
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(ringColor.opacity(isFocused ? 0.28 : 0), lineWidth: 3)
            )
            .animation(.easeOut(duration: 0.12), value: isFocused)
    }

    private var ringColor: Color {
        if isInvalid { return T3.red }
        return isFocused ? T3.primary : T3.input
    }
}

/// A feature with a tinted icon square, a title and a line of detail.
struct T3Feature: View {
    let symbol: String
    let color: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(color)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(color.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(T3.text)
                Text(detail).font(.system(size: 12.5)).foregroundStyle(T3.muted)
            }
        }
    }
}
