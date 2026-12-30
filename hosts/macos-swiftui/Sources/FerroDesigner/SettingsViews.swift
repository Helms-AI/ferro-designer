import SwiftUI
import FerroDesignerKit

// MARK: - Capability Router

struct CapabilityRouterView: View {
    @Bindable var store: StudioStore

    var body: some View {
        let p = store.activePalette
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Capability Router")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        Text("Live harnesses detected: \(store.detectedHarnessIDs.isEmpty ? "Defaults active" : store.detectedHarnessIDs.joined(separator: ", "))")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                    Spacer()
                    Picker("Mode", selection: $store.executionMode) {
                        ForEach(ExecutionMode.allCases) { m in
                            Text(m.label).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 220)
                }

                ForEach(store.routes) { route in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(route.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                            Text("\(route.specialty) · fallback: \(route.fallbackChain.joined(separator: " → "))")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textMuted))
                        }
                        Spacer()
                        StatusTag(route.providerId, tone: Color(rgb: p.accent), isStatus: false)
                        StatusTag(route.availability, tone: Color(rgb: p.success))
                    }
                    .padding(12)
                    .background(Color(rgb: p.bgSurface))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                }
            }
            .padding(24)
        }
        .background(Color(rgb: p.bgCanvas))
    }
}

// MARK: - 3rd-Party Connectors (OAuth PKCE / Local MCP)

struct ConnectorsView: View {
    @Bindable var store: StudioStore

    var body: some View {
        let p = store.activePalette
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Connectors")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        Text("OAuth 2.0 PKCE (S256) credentials live exclusively inside macOS Keychain.")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                    Spacer()
                    FerroPrimaryButton(title: "Import from Claude Design", palette: p) {
                        store.showClaudeImportSheet = true
                    }
                }

                ForEach(store.connectors) { conn in
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(conn.name)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                            Text("\(conn.authLabel) · \(conn.resourcesSummary)")
                                .font(.system(size: 12))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                        }
                        Spacer()
                        StatusTag(conn.status, tone: conn.isConnected ? Color(rgb: p.success) : Color(rgb: p.textSecondary))
                    }
                    .padding(14)
                    .background(Color(rgb: p.bgSurface))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                }
            }
            .padding(24)
        }
        .background(Color(rgb: p.bgCanvas))
    }
}

// MARK: - Storage Providers (9 Backends + DLQ; No Token Diff / Pull Boxes)

struct StorageManagerView: View {
    @Bindable var store: StudioStore

    var body: some View {
        let p = store.activePalette
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Storage Providers")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        Text("\(store.storageProviders.count) providers enabled · \(store.deadLetterQueue.count) queued retries")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                    Spacer()
                    if !store.deadLetterQueue.isEmpty {
                        FerroSecondaryButton(title: "Retry Queued", palette: p) {
                            _ = store.retryDeadLetters()
                        }
                    }
                    FerroPrimaryButton(title: "Sync All", palette: p) {
                        store.saveActiveDesignSystemToDisk()
                    }
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 12)], spacing: 12) {
                    ForEach(store.storageProviders) { sp in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(sp.name)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                Spacer()
                                StatusTag(sp.status, tone: sp.isConnected ? Color(rgb: p.success) : Color(rgb: p.textSecondary))
                            }
                            Text("\(sp.protocolLabel) · \(sp.platformNote)")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                        }
                        .padding(14)
                        .background(Color(rgb: p.bgSurface))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    }
                }
            }
            .padding(24)
        }
        .background(Color(rgb: p.bgCanvas))
    }
}

// MARK: - CLI / MCP & Audit

struct CliMcpAuditView: View {
    @Bindable var store: StudioStore

    var body: some View {
        let p = store.activePalette
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("CLI / MCP & Audit")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        Text("Pure-Ferro core checks: \(store.lastTckSummary)")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                    Spacer()
                    FerroPrimaryButton(title: "Run 7 Contract Checks", palette: p) {
                        store.runCoreTCK()
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("PROCESS SAFETY POLICY (PROTECTED)")
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(Color(rgb: p.textMuted))
                    policyRow("read_only_default", value: "On · Protected", palette: p)
                    policyRow("allow_storage_sync", value: "Off · Opt-in flag required", palette: p)
                    policyRow("allow_connector_network", value: "Off · Opt-in flag required", palette: p)
                    policyRow("allow_local_3d_tools", value: "Off · Opt-in flag required", palette: p)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("REDACTED AUDIT TRAIL")
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(Color(rgb: p.textMuted))
                    ForEach(store.auditEvents) { ev in
                        HStack(spacing: 10) {
                            Text(ev.category)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.accent))
                            Text(ev.detail)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(9)
                        .background(Color(rgb: p.bgSurface))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    }
                }
            }
            .padding(24)
        }
        .background(Color(rgb: p.bgCanvas))
    }

    private func policyRow(_ key: String, value: String, palette: ThemePalette) -> some View {
        HStack {
            Text(key)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Color(rgb: palette.textPrimary))
            Spacer()
            Text(value)
                .font(.system(size: 12))
                .foregroundStyle(Color(rgb: palette.textSecondary))
        }
        .padding(10)
        .background(Color(rgb: palette.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(rgb: palette.borderSubtle), lineWidth: 1))
    }
}
