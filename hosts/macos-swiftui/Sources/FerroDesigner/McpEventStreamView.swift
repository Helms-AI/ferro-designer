import SwiftUI
import AppKit
import FerroDesignerKit

// MARK: - Live Conversational MCP Event Stream Drawer

struct McpEventStreamDrawer: View {
    @Bindable var store: StudioStore
    var width: Double = 340
    @State private var expandedClusterIDs: Set<String> = []
    @State private var copiedCommand: Bool = false

    var body: some View {
        let p = store.activePalette
        let clusters = store.mcpTrafficClusters

        VStack(spacing: 0) {
            // Drawer Header
            HStack(spacing: 8) {
                Circle()
                    .fill(Color(rgb: store.policy.pauseExternalMcpWrites ? p.warning : p.success))
                    .frame(width: 7, height: 7)
                Text(McpStreamButton.label)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                    .lineLimit(1)
                Spacer()
                if !clusters.isEmpty {
                    Button("Clear") {
                        expandedClusterIDs.removeAll()
                        store.clearMcpTrafficEvents()
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                    .buttonStyle(.plain)
                }
                Button {
                    store.toggleMcpStreamPinned()
                } label: {
                    Image(systemName: store.workspaceLayout.mcpStreamPinned ? "pin.fill" : "pin")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(rgb: store.workspaceLayout.mcpStreamPinned ? p.accent : p.textSecondary))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help(store.workspaceLayout.mcpStreamPinned ? "Unpin MCP Stream (collapses when switching tabs)" : "Pin MCP Stream open across tabs")
                Button {
                    store.toggleMcpStreamDrawer()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("Hide the \(McpStreamButton.label)")
                .accessibilityLabel("Hide the \(McpStreamButton.label)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color(rgb: p.bgSurface))
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
            }

            // Read-Only Pause Guard Row
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Pause external writes")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text(store.policy.pauseExternalMcpWrites ? "Mutating CLI/MCP calls blocked" : "Live sync active")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color(rgb: p.textMuted))
                        .lineLimit(1)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { store.policy.pauseExternalMcpWrites },
                    set: { newValue in
                        if newValue != store.policy.pauseExternalMcpWrites {
                            store.toggleMcpReadOnlyPause()
                        }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(rgb: p.bgCanvas))
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
            }

            // Conversational Feed
            if clusters.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Spacer()
                    Text("Watching for CLI & MCP activity")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text("Connect Claude Code, Codex, or Antigravity over stdio MCP to watch changes narrated here in real time.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Text("ferro-designer mcp")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                            .lineLimit(1)
                        Spacer()
                        Button(copiedCommand ? "Copied" : "Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString("ferro-designer mcp", forType: .string)
                            copiedCommand = true
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 1_500_000_000)
                                copiedCommand = false
                            }
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .buttonStyle(.plain)
                    }
                    .padding(8)
                    .background(Color(rgb: p.bgCanvas))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                    Spacer()
                }
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(clusters) { cluster in
                                McpTrafficClusterRow(
                                    cluster: cluster,
                                    p: p,
                                    isExpanded: expandedClusterIDs.contains(cluster.id),
                                    onToggleExpand: {
                                        if expandedClusterIDs.contains(cluster.id) {
                                            expandedClusterIDs.remove(cluster.id)
                                        } else {
                                            expandedClusterIDs.insert(cluster.id)
                                        }
                                    },
                                    onJump: { target in
                                        store.jumpToMcpTarget(target)
                                    }
                                )
                                .id(cluster.id)
                            }
                        }
                        .padding(12)
                    }
                    .onChange(of: store.mcpTrafficEvents.count) { _, _ in
                        if let lastID = clusters.last?.id {
                            withAnimation(.easeOut(duration: 0.16)) {
                                proxy.scrollTo(lastID, anchor: .bottom)
                            }
                        }
                    }
                    .onAppear {
                        if let lastID = clusters.last?.id {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
            }
        }
        .frame(width: width)
        .background(Color(rgb: p.bgSurface))
    }
}

private struct McpTrafficClusterRow: View {
    let cluster: McpTrafficCluster
    let p: ThemePalette
    let isExpanded: Bool
    let onToggleExpand: () -> Void
    let onJump: (McpJumpTarget) -> Void

    private var shortTime: String {
        let formatter = ISO8601DateFormatter()
        guard let date = formatter.date(from: cluster.latestTimestamp) else {
            return String(cluster.latestTimestamp.prefix(19))
        }
        let out = DateFormatter()
        out.dateFormat = "HH:mm:ss"
        return out.string(from: date)
    }

    private var outcomeColor: PaletteRGB {
        switch cluster.outcome {
        case .ok: return p.success
        case .error: return p.danger
        case .blockedReadOnly: return p.warning
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Single quiet client tag + timestamp/duration metadata
            HStack(spacing: 6) {
                Text(cluster.clientName)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color(rgb: p.bgElevated))
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                Circle()
                    .fill(Color(rgb: outcomeColor))
                    .frame(width: 5, height: 5)
                Spacer()
                Text("\(shortTime) · \(cluster.totalDurationMs)ms")
                    .font(.system(size: 10, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(Color(rgb: p.textMuted))
            }

            // Conversational narration
            Text(cluster.summary)
                .font(.system(size: 12.5))
                .foregroundStyle(Color(rgb: p.textPrimary))
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            // Action row: Jump to change + Progressive disclosure for raw payload
            HStack(spacing: 10) {
                Button(action: onToggleExpand) {
                    HStack(spacing: 4) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                        Text(cluster.isBurst ? "Details (\(cluster.events.count))" : "Payload")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(Color(rgb: p.textSecondary))
                }
                .buttonStyle(.plain)

                if let jump = cluster.jumpTarget {
                    Button(jump.label) {
                        onJump(jump)
                    }
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.accentText))
                    .buttonStyle(.plain)
                }

                Spacer()
            }

            // Expandable sub-events & redacted JSON payload
            if isExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(cluster.events) { ev in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(ev.toolName)
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                            if !ev.rawArgsJSON.isEmpty && ev.rawArgsJSON != "{}" {
                                Text(ev.rawArgsJSON)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textMuted))
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if !ev.rawResultPreview.isEmpty {
                                Text(String(ev.rawResultPreview.prefix(240)))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textSecondary))
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(rgb: p.bgSurface))
                        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(10)
        .background(Color(rgb: p.bgCanvas))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
    }
}
