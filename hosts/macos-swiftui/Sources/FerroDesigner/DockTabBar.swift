import SwiftUI
import FerroDesignerKit
import FerroUIKit
import FerroUIAssistant

/// The header of a side dock that holds more than one panel: a tab for each panel, then the
/// controls of the dock itself. The controls act on the dock, so every panel shares its side,
/// its pin and its collapse.
struct DockTabBar<Accessory: View>: View {
    let panels: [DockPanel]
    let selection: DockPanel
    let dockEdge: AssistantDockEdge
    let isPinned: Bool
    let palette: ThemePalette
    let onSelect: (DockPanel) -> Void
    let onSelectDockEdge: (AssistantDockEdge) -> Void
    let onTogglePin: () -> Void
    let onCollapse: () -> Void
    /// Belongs to the panel in front, such as the Assistant's access level. It gets the room
    /// the tabs and the controls leave.
    @ViewBuilder let accessory: () -> Accessory

    static var height: CGFloat { 36 }

    var body: some View {
        let p = palette
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                ForEach(panels) { panel in
                    tab(panel, palette: p)
                }
            }
            .fixedSize()
            Spacer(minLength: 4)
            accessory()
                .layoutPriority(1)
            dockControls(palette: p)
        }
        .padding(.horizontal, 8)
        .frame(height: Self.height)
        .background(Color(rgb: p.bgSurface))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
        }
    }

    /// The same grammar as the app's main tabs: plain text, and a line under the one in front.
    private func tab(_ panel: DockPanel, palette p: ThemePalette) -> some View {
        let isSelected = panel == selection
        return Button {
            onSelect(panel)
        } label: {
            Text(panel.label)
                .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(Color(rgb: isSelected ? p.textPrimary : p.textSecondary))
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .overlay(alignment: .bottom) {
                    if isSelected {
                        Rectangle().fill(Color(rgb: p.accent)).frame(height: 2)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(panel.label)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private func dockControls(palette p: ThemePalette) -> some View {
        HStack(spacing: 4) {
            FerroActionMenu(
                title: "",
                systemImage: Self.symbol(for: dockEdge),
                accessibilityLabel: "Dock position",
                tokens: p.ferroThemeTokens,
                isCompact: true
            ) {
                ForEach(AssistantDockEdge.allCases) { edge in
                    Button {
                        onSelectDockEdge(edge)
                    } label: {
                        if edge == dockEdge {
                            Label("Dock \(edge.label)", systemImage: "checkmark")
                        } else {
                            Text("Dock \(edge.label)")
                        }
                    }
                }
            }
            .help("Dock at the left, right or bottom")

            Button(action: onTogglePin) {
                Image(systemName: isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(rgb: isPinned ? p.accent : p.textSecondary))
                    .frame(width: 22, height: 22)
                    .background(isPinned ? Color(rgb: p.accent).opacity(0.14) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
            }
            .buttonStyle(.plain)
            .help(isPinned ? "Unpin: the dock closes when you change screens" : "Pin: the dock stays open across screens")
            .accessibilityLabel(isPinned ? "Unpin dock" : "Pin dock")

            Button(action: onCollapse) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                    .frame(width: 22, height: 22)
                    .rotationEffect(.degrees(dockEdge == .left ? 90 : -90))
            }
            .buttonStyle(.plain)
            .help("Collapse dock")
            .accessibilityLabel("Collapse dock")
        }
        .fixedSize()
    }

    private static func symbol(for edge: AssistantDockEdge) -> String {
        switch edge {
        case .bottom: return "dock.bottom.rectangle"
        case .left: return "sidebar.left"
        case .right: return "sidebar.right"
        }
    }
}
