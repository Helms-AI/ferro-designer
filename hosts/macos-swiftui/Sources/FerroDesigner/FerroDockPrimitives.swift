import SwiftUI
import AppKit
import FerroDesignerKit

// MARK: - Shared Atomic Dock, Splitter & Execution Access Primitives
// Mirrors Helms-AI/ferro-ui SplitterHandle, EdgeTabHandle & ExecutionAccessBadge.

struct FerroSplitter: View {
    enum Orientation {
        case horizontal // drags width (left/right seam)
        case vertical   // drags height (top/bottom seam)
    }

    let orientation: Orientation
    /// True when dragging inward toward the center increases a right-docked or bottom-docked panel's size.
    var inverted: Bool = false
    @Binding var value: Double
    let range: ClosedRange<Double>
    let defaultValue: Double
    let palette: ThemePalette
    let onCommit: () -> Void

    @State private var isHovered: Bool = false
    @State private var isDragging: Bool = false
    @State private var dragStartValue: Double = 0
    @State private var cursorPushed: Bool = false

    private var active: Bool { isHovered || isDragging }

    var body: some View {
        let p = palette
        ZStack {
            Rectangle()
                .fill(Color.clear)
            Rectangle()
                .fill(Color(rgb: active ? p.accent : p.borderSubtle))
                .frame(
                    width: orientation == .horizontal ? (active ? 2 : 1) : nil,
                    height: orientation == .vertical ? (active ? 2 : 1) : nil
                )
        }
        .frame(
            width: orientation == .horizontal ? 8 : nil,
            height: orientation == .vertical ? 8 : nil
        )
        .frame(
            maxWidth: orientation == .vertical ? .infinity : 8,
            maxHeight: orientation == .horizontal ? .infinity : 8
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
            if hovering && !cursorPushed {
                (orientation == .horizontal ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push()
                cursorPushed = true
            } else if !hovering && !isDragging && cursorPushed {
                NSCursor.pop()
                cursorPushed = false
            }
        }
        .onDisappear {
            if cursorPushed {
                NSCursor.pop()
                cursorPushed = false
            }
        }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { gesture in
                    if !isDragging {
                        isDragging = true
                        dragStartValue = value
                    }
                    let delta = orientation == .horizontal
                        ? Double(gesture.translation.width)
                        : Double(gesture.translation.height)
                    let signed = inverted ? -delta : delta
                    value = WorkspaceLayoutState.clamp(dragStartValue + signed, to: range)
                }
                .onEnded { _ in
                    isDragging = false
                    if !isHovered && cursorPushed {
                        NSCursor.pop()
                        cursorPushed = false
                    }
                    onCommit()
                }
        )
        .onTapGesture(count: 2) {
            value = WorkspaceLayoutState.clamp(defaultValue, to: range)
            onCommit()
        }
        .accessibilityLabel(orientation == .horizontal ? "Resize panel width" : "Resize panel height")
        .accessibilityValue("\(Int(value.rounded())) pixels")
        .help("Drag to resize · Double-click to reset")
    }
}

struct FerroEdgeTabHandle: View {
    let title: String
    var count: Int = 0
    var vertical: Bool = false
    let palette: ThemePalette
    let action: () -> Void

    var body: some View {
        let p = palette
        Button(action: action) {
            Group {
                if vertical {
                    VStack(spacing: 8) {
                        Image(systemName: "line.3.horizontal")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color(rgb: p.textMuted))
                        Text(title)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                            .fixedSize()
                            .rotationEffect(.degrees(-90))
                            .frame(width: 18, height: max(48, CGFloat(title.count) * 7.5))
                        if count > 0 {
                            Text("\(count)")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.accent))
                        }
                    }
                    .frame(width: 28)
                    .frame(maxHeight: .infinity)
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "line.3.horizontal")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Color(rgb: p.textMuted))
                        Text(title)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        if count > 0 {
                            Text("\(count)")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.accent))
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                }
            }
            .background(Color(rgb: p.bgElevated))
            .overlay(
                RoundedRectangle(cornerRadius: p.radiusSm)
                    .stroke(Color(rgb: p.borderSubtle), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
        }
        .buttonStyle(.plain)
        .help("Open \(title)")
    }
}

struct FerroExecutionAccessBadge: View {
    let mode: AssistantAccessMode
    let palette: ThemePalette
    let onOpenSettings: () -> Void

    private var tone: Color {
        switch mode {
        case .unrestricted: return Color(rgb: palette.warning)
        case .workspace: return Color(rgb: palette.textSecondary)
        case .readOnly: return Color(rgb: palette.success)
        }
    }

    var body: some View {
        Button(action: onOpenSettings) {
            HStack(spacing: 4) {
                Circle()
                    .fill(tone)
                    .frame(width: 5.5, height: 5.5)
                Text(mode.label)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(tone)
                    .lineLimit(1)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(tone.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: palette.radiusSm))
        }
        .buttonStyle(.plain)
        .help("\(mode.summary) Click to configure in Settings.")
    }
}
