import AppKit
import NotchFleetKit
import SwiftUI

/// The window's layout, after T3 Code's settings: a sidebar on the left, and on the right a
/// header with where you are and the pane below it.
struct MainWindowView: View {
    let context: WindowContext
    @Bindable var state: WindowState

    /// Narrower than this, the sidebar shrinks to icons and rows stack. Only a tiling window
    /// manager makes the window this narrow, since it's otherwise at least 720 pt wide.
    private static let compactWidth: CGFloat = 700

    var body: some View {
        GeometryReader { geometry in
            let isCompact = geometry.size.width < Self.compactWidth
            HStack(spacing: 0) {
                Sidebar(context: context, selection: $state.pane, isCompact: isCompact)
                Rectangle().fill(T3.border).frame(width: 1)
                VStack(spacing: 0) {
                    header(isCompact: isCompact)
                    ScrollView {
                        pane
                            .padding(.horizontal, isCompact ? 20 : 32)
                            .padding(.vertical, 24)
                            .frame(maxWidth: 820, alignment: .leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .scrollIndicators(.automatic)
                }
                .background(Color.black)
            }
            .environment(\.isCompactWindow, isCompact)
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
    }

    /// "Settings / General", in the 52 pt title bar.
    private func header(isCompact: Bool) -> some View {
        HStack(spacing: 6) {
            Text("Settings").foregroundStyle(T3.muted)
            Text("/").foregroundStyle(T3.dim)
            Text(state.pane.title).foregroundStyle(T3.text)
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.horizontal, isCompact ? 20 : 32)
        .frame(maxWidth: .infinity, minHeight: 52, maxHeight: 52, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1) }
    }

    @ViewBuilder private var pane: some View {
        switch state.pane {
        case .general: GeneralPane(context: context)
        case .t3Code: T3CodePane(context: context)
        case .peek: PeekPane(context: context)
        case .about: AboutPane()
        }
    }
}

private struct Sidebar: View {
    let context: WindowContext
    @Binding var selection: WindowPane
    /// Icons only, in a narrow window.
    let isCompact: Bool

    var body: some View {
        VStack(alignment: isCompact ? .center : .leading, spacing: 2) {
            // The window's close, minimize and zoom buttons sit in this space.
            Color.clear.frame(height: 52)

            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 28, height: 28)
                if !isCompact {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("NotchFleet").font(.system(size: 14, weight: .semibold)).foregroundStyle(T3.text)
                        Text("Settings").font(.system(size: 11)).foregroundStyle(T3.secondary)
                    }
                }
            }
            .padding(.horizontal, isCompact ? 0 : 7)
            .padding(.bottom, 14)

            ForEach(WindowPane.allCases) { pane in
                SidebarItem(
                    pane: pane, isSelected: pane == selection, badge: badge(for: pane), isCompact: isCompact
                ) {
                    selection = pane
                }
            }

            Spacer(minLength: 16)
            if !isCompact {
                Text("Unofficial. Not affiliated with T3 Tools, Inc.")
                    .font(.system(size: 11))
                    .foregroundStyle(T3.dim)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8)
            }
        }
        .padding(.horizontal, isCompact ? 8 : 12)
        .padding(.bottom, 14)
        .frame(width: isCompact ? 64 : 232)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color(hex: 0x0A0A0A))
    }

    /// A dot on T3 Code when the sign-in needs you.
    private func badge(for pane: WindowPane) -> Color? {
        guard pane == .t3Code else { return nil }
        switch context.connections.status {
        case .signedOut: return T3.red
        case .signInEnding: return T3.amber
        default: return nil
        }
    }
}

private struct SidebarItem: View {
    let pane: WindowPane
    let isSelected: Bool
    let badge: Color?
    let isCompact: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: pane.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)
                    .overlay(alignment: .topTrailing) {
                        if isCompact, let badge {
                            Circle().fill(badge).frame(width: 6, height: 6).offset(x: 4, y: -3)
                        }
                    }
                if !isCompact {
                    Text(pane.title)
                        .font(.system(size: 14, weight: .medium))
                    Spacer(minLength: 4)
                    if let badge {
                        Circle().fill(badge).frame(width: 7, height: 7)
                    }
                }
            }
            .frame(maxWidth: isCompact ? .infinity : nil)
            .foregroundStyle(isSelected || isHovered ? T3.text : T3.muted)
            .padding(.horizontal, 8)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(isSelected ? 0.07 : isHovered ? 0.04 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(isCompact ? pane.title : "")
        .accessibilityLabel(pane.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
