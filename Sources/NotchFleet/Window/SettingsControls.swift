import AppKit
import SwiftUI

// The pieces of NotchFleet's window, after T3 Code's settings: a pane title, rows grouped in
// rounded boxes, and T3 Code's switch and select controls.

extension EnvironmentValues {
    /// Whether the window is narrow, like when a tiling window manager squeezes it. Rows then
    /// put their controls under their text instead of beside it.
    var isCompactWindow: Bool {
        get { self[CompactWindowKey.self] }
        set { self[CompactWindowKey.self] = newValue }
    }
}

private struct CompactWindowKey: EnvironmentKey {
    static let defaultValue = false
}

/// Lays out a row's text and its controls side by side, or stacked in a narrow window.
struct RowLayout<Content: View, Controls: View>: View {
    @ViewBuilder var text: Content
    @ViewBuilder var controls: Controls

    @Environment(\.isCompactWindow) private var isCompact

    var body: some View {
        if Controls.self == EmptyView.self {
            text.frame(maxWidth: .infinity, alignment: .leading)
        } else if isCompact {
            VStack(alignment: .leading, spacing: 10) {
                text.frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 8) { controls }.fixedSize()
            }
        } else {
            HStack(spacing: 16) {
                text.frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 8) { controls }.fixedSize()
            }
        }
    }
}

/// A pane's title and the sentence under it.
struct PaneHeader: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(T3.text)
            Text(detail)
                .font(.system(size: 13))
                .foregroundStyle(T3.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Rows in a rounded box, with an optional heading above it. Put a `RowDivider` between rows.
struct SettingsGroup<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(T3.secondary)
                    .padding(.horizontal, 4)
            }
            VStack(spacing: 0) { content }
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.025)))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.06)))
        }
    }
}

/// A setting: its name and an optional line of detail on the left, its control on the right.
struct SettingsRow<Control: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder var control: Control

    var body: some View {
        RowLayout {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(T3.text)
                if let detail {
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(T3.muted)
                        .lineSpacing(1.5)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } controls: {
            control
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

/// The hairline between rows in a group.
struct RowDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.05))
            .frame(height: 1)
            .padding(.horizontal, 16)
    }
}

/// A row that opens a web page.
struct LinkRow: View {
    let title: String
    let detail: String
    let url: URL

    var body: some View {
        Link(destination: url) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(T3.text)
                    Text(detail).font(.system(size: 12)).foregroundStyle(T3.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(T3.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(url.absoluteString)
    }
}

// MARK: Switch

/// T3 Code's switch: a 32 × 18 pt track that turns blue when on.
struct T3SwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        T3Switch(isOn: configuration.$isOn)
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label }
            }
    }
}

private struct T3Switch: View {
    @Binding var isOn: Bool
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            Capsule()
                .fill(isOn ? T3.primary : T3.input)
                .frame(width: 32, height: 18)
                .overlay(alignment: isOn ? .trailing : .leading) {
                    Circle()
                        .fill(.white)
                        .frame(width: 14, height: 14)
                        .shadow(color: .black.opacity(0.4), radius: 1, y: 1)
                        .padding(2)
                }
                .animation(.easeOut(duration: 0.15), value: isOn)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.45)
    }
}

// MARK: Select

/// T3 Code's select: a dark field with the current choice and a chevron. Clicking it opens a
/// standard menu of the choices, with a check beside the current one.
struct T3Select<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [Value]
    let title: (Value) -> String

    @State private var anchor = MenuAnchor()
    @State private var isHovered = false

    var body: some View {
        Button {
            anchor.popUp(
                options.map { option in
                    MenuAnchor.Choice(title: title(option), isSelected: option == selection) {
                        selection = option
                    }
                })
        } label: {
            HStack(spacing: 8) {
                Text(title(selection))
                    .font(.system(size: 13))
                    .foregroundStyle(T3.text)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(T3.secondary)
            }
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHovered ? Color(hex: 0x141414) : Color(hex: 0x0A0A0A))
            )
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(T3.input))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(MenuAnchorView(anchor: anchor))
        .onHover { isHovered = $0 }
        .accessibilityLabel(title(selection))
        .accessibilityAddTraits(.isButton)
    }
}

/// Opens a menu just under a SwiftUI view, so a custom-drawn control gets a real macOS menu.
@MainActor
final class MenuAnchor {
    struct Choice {
        let title: String
        let isSelected: Bool
        let action: () -> Void
    }

    fileprivate weak var view: NSView?

    func popUp(_ choices: [Choice]) {
        guard let view else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.appearance = view.effectiveAppearance
        for choice in choices {
            let item = ActionMenuItem(title: choice.title, action: choice.action)
            item.state = choice.isSelected ? .on : .off
            menu.addItem(item)
        }
        // Just below the control, lined up with its left edge.
        let below = view.isFlipped ? view.bounds.maxY + 4 : view.bounds.minY - 4
        menu.popUp(positioning: nil, at: NSPoint(x: view.bounds.minX, y: below), in: view)
    }
}

private struct MenuAnchorView: NSViewRepresentable {
    let anchor: MenuAnchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        anchor.view = view
    }
}

/// A menu item that runs a closure.
final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, keyEquivalent: String = "", action handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: keyEquivalent)
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    @objc private func run() {
        handler()
    }
}
