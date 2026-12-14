import AppKit
import NotchFleetKit
import SwiftUI

/// The window's layout, after T3 Code's settings: a sidebar on the left, and on the right a
/// header with where you are and the pane below it.
struct MainWindowView: View {
    let context: WindowContext
    @Bindable var state: WindowState

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(context: context, selection: $state.pane)
            Rectangle().fill(T3.border).frame(width: 1)
            VStack(spacing: 0) {
                header
                ScrollView {
                    pane
                        .padding(.horizontal, 32)
                        .padding(.vertical, 24)
                        .frame(maxWidth: 820, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.automatic)
            }
            .background(Color.black)
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
    }

    /// "Settings / General", in the 52 pt title bar.
    private var header: some View {
        HStack(spacing: 6) {
            Text("Settings").foregroundStyle(T3.muted)
            Text("/").foregroundStyle(T3.dim)
            Text(state.pane.title).foregroundStyle(T3.text)
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.horizontal, 32)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // The window's close, minimize and zoom buttons sit in this space.
            Color.clear.frame(height: 52)

            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 0) {
                    Text("NotchFleet").font(.system(size: 14, weight: .semibold)).foregroundStyle(T3.text)
                    Text("Settings").font(.system(size: 11)).foregroundStyle(T3.secondary)
                }
            }
            .padding(.horizontal, 7)
            .padding(.bottom, 14)

            ForEach(WindowPane.allCases) { pane in
                SidebarItem(pane: pane, isSelected: pane == selection, badge: badge(for: pane)) {
                    selection = pane
                }
            }

            Spacer(minLength: 16)
            Text("Unofficial. Not affiliated with T3 Tools, Inc.")
                .font(.system(size: 11))
                .foregroundStyle(T3.dim)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 8)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 14)
        .frame(width: 232)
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
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: pane.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 18)
                Text(pane.title)
                    .font(.system(size: 14, weight: .medium))
                Spacer(minLength: 4)
                if let badge {
                    Circle().fill(badge).frame(width: 7, height: 7)
                }
            }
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
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
