import SwiftUI
import AppKit
import UniformTypeIdentifiers
import FerroDesignerKit

// MARK: - Capability Router (Live Detection + Persisted Route Overrides)

struct CapabilityRouterView: View {
    @Bindable var store: StudioStore
    private let candidateProviders = ["claude", "codex", "antigravity", "gemini-cli", "ollama", "mobbin"]

    var body: some View {
        let p = store.activePalette
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Capability Router")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        Text(store.detectedHarnessIDs.isEmpty
                             ? "No harnesses detected — install claude, codex, or Ollama and refresh."
                             : "Detected: \(store.detectedHarnessIDs.joined(separator: ", "))")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                    Spacer()
                    FerroSecondaryButton(title: "Refresh", palette: p) {
                        Task { await store.refreshHarnesses() }
                    }
                    Picker("Mode", selection: Binding(
                        get: { store.executionMode },
                        set: { mode in
                            store.executionMode = mode
                            store.persistSettings()
                        }
                    )) {
                        ForEach(ExecutionMode.allCases) { m in
                            Text(m.label).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 220)
                }

                ForEach(store.routes) { route in
                    let specialty = CapabilitySpecialty(rawValue: route.specialty)
                    let resolved = specialty.map { store.resolvedDispatchTarget(for: $0) }
                    let displayAvailability: String = {
                        guard let resolved else { return route.availability }
                        if resolved.model == nil && resolved.modelID.isEmpty { return "Unavailable" }
                        if resolved.usedFallback { return "Fallback" }
                        return route.availability
                    }()
                    let providerOptions = candidateProviders.contains(route.providerId)
                        ? candidateProviders
                        : [route.providerId] + candidateProviders

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(route.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                            Text("\(route.specialty) · fallback: \(route.fallbackChain.joined(separator: " → "))")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textMuted))
                            if let resolved {
                                let fallbackNote = resolved.usedFallback ? " (fallback via \(resolved.providerId))" : ""
                                Text("Resolved → \(resolved.modelLabel)\(fallbackNote)")
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(resolvedColor(for: resolved, palette: p))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                        Spacer(minLength: 10)
                        StudioMenuPicker(
                            selection: Binding(
                                get: { route.providerId },
                                set: { store.setRouteOverride(specialty: route.specialty, providerId: $0) }
                            ),
                            options: providerOptions,
                            label: { $0 },
                            palette: p
                        )
                        .frame(width: 140)
                        StatusTag(displayAvailability, tone: availabilityColor(displayAvailability, palette: p), cornerRadius: p.radiusSm)
                    }
                    .padding(12)
                    .background(Color(rgb: p.bgSurface))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 4))
                }
            }
            .padding(24)
        }
        .background(Color(rgb: p.bgCanvas))
    }

    private func resolvedColor(for target: ResolvedDispatchTarget, palette p: ThemePalette) -> Color {
        if target.model == nil && target.modelID.isEmpty {
            return Color(rgb: p.textMuted)
        }
        return target.usedFallback ? Color(rgb: p.warning) : Color(rgb: p.textSecondary)
    }

    private func availabilityColor(_ status: String, palette p: ThemePalette) -> Color {
        switch status {
        case "Ready": return Color(rgb: p.success)
        case "Fallback": return Color(rgb: p.warning)
        default: return Color(rgb: p.textMuted)
        }
    }
}

// MARK: - Multi-App Connectors Registry (ferro-web@v0.1.0 + Browser PKCE + Custom Services)

struct ConnectorsView: View {
    @Bindable var store: StudioStore
    @State private var searchQuery = ""
    @State private var categoryFilter = "all"
    @State private var showAddServiceSheet = false

    private var filteredConnectors: [ConnectorRecord] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return store.connectors.filter { conn in
            let matchesCategory: Bool = {
                switch categoryFilter {
                case "design": return conn.category == "design_system" || conn.category == "design_reference"
                case "code": return conn.category == "code_hosting" || conn.category == "issue_tracking" || conn.category == "knowledge_base"
                case "storage": return conn.category == "cloud_storage"
                case "custom": return conn.sourceLayer == "user_custom" || conn.category == "custom"
                default: return true
                }
            }()
            if !matchesCategory { return false }
            if q.isEmpty { return true }
            return conn.name.lowercased().contains(q)
                || conn.id.lowercased().contains(q)
                || conn.categoryDisplayName.lowercased().contains(q)
                || conn.resourcesSummary.lowercased().contains(q)
        }
    }

    var body: some View {
        let p = store.activePalette
        let configBinding = Binding<ConnectorRecord?>(
            get: {
                guard let cid = store.configuringConnectorID else { return nil }
                return store.connectors.first(where: { $0.id == cid })
            },
            set: { store.configuringConnectorID = $0?.id }
        )
        let connectedCount = store.connectors.filter(\.isConnected).count

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Connectors")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        Text("\(store.connectors.count) services · \(connectedCount) connected · Shared Keychain registry")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                    Spacer()
                    FerroSecondaryButton(title: "Refresh", palette: p) {
                        Task { await store.refreshConnectorsAndStorageAsync() }
                    }
                    Menu {
                        Button("Import from Claude Design…") {
                            store.showClaudeImportSheet = true
                        }
                        Button("Import Local Bundle…") {
                            importLocalFile()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("Import")
                                .font(.system(size: 12, weight: .medium))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .semibold))
                        }
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .overlay(RoundedRectangle(cornerRadius: p.radiusSm).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    FerroPrimaryButton(title: "Add Service", palette: p) {
                        showAddServiceSheet = true
                    }
                }

                // Single compact filter bar (toolbar ceiling <= 2)
                HStack(spacing: 10) {
                    TextField("", text: $searchQuery, prompt: Text("Filter services…").foregroundStyle(Color(rgb: p.textSecondary)))
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 280)
                    StudioMenuPicker(
                        selection: $categoryFilter,
                        options: ["all", "design", "code", "storage", "custom"],
                        label: { id in
                            switch id {
                            case "design": return "Design"
                            case "code": return "Code & Issues"
                            case "storage": return "Storage"
                            case "custom": return "Custom"
                            default: return "All Categories"
                            }
                        },
                        palette: p
                    )
                    .frame(width: 152)
                    Spacer()
                }

                if !store.lastConnectorStatus.isEmpty {
                    HStack(spacing: 10) {
                        Text(store.lastConnectorStatus)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                        Spacer()
                        if store.lastConnectorStatus.contains("Connector Network") {
                            FerroSecondaryButton(title: "Open Policy Settings", palette: p) {
                                store.navigate(to: .cliMcp)
                            }
                        }
                    }
                }

                if filteredConnectors.isEmpty {
                    Text("No services match this filter.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color(rgb: p.textMuted))
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(rgb: p.bgSurface))
                        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                } else {
                    ForEach(filteredConnectors) { conn in
                        connectorRow(conn, palette: p)
                    }
                }
            }
            .padding(24)
        }
        .background(Color(rgb: p.bgCanvas))
        .sheet(item: configBinding) { conn in
            ConnectorConfigSheet(store: store, connector: conn)
        }
        .sheet(isPresented: $showAddServiceSheet) {
            AddCustomConnectorSheet(store: store)
        }
    }

    @ViewBuilder
    private func connectorRow(_ conn: ConnectorRecord, palette p: ThemePalette) -> some View {
        let isAuthenticating = store.authenticatingConnectorID == conn.id
        let hasKeychain = store.secretStore.hasSecret(account: "connector.\(conn.id)")
        let hasPortal = conn.portalURL != nil && !(conn.portalURL?.isEmpty ?? true)

        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(conn.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text(conn.sourceLayer == "user_custom" ? "Custom" : conn.categoryDisplayName)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(rgb: p.textMuted))
                }
                Text("\(conn.authLabel) · \(conn.resourcesSummary)")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)

            if !conn.accounts.isEmpty {
                Menu {
                    ForEach(conn.accounts) { account in
                        Button {
                            store.setDefaultConnectorAccount(handleID: account.accountHandleID)
                        } label: {
                            if account.isDefault {
                                Label("\(account.label) (Default)", systemImage: "checkmark")
                            } else {
                                Text(account.label)
                            }
                        }
                    }
                    if let active = conn.accounts.first(where: \.isDefault) ?? conn.accounts.first {
                        Divider()
                        Button("Disconnect \(active.label)", role: .destructive) {
                            store.disconnectConnectorAccount(handleID: active.accountHandleID, providerID: conn.id)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(conn.defaultAccountLabel ?? "Account")
                            .font(.system(size: 11.5, weight: .medium))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                    }
                    .foregroundStyle(Color(rgb: p.textSecondary))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }

            StatusTag(
                conn.status,
                tone: conn.blockedByPolicy ? Color(rgb: p.warning) : (conn.isConnected ? Color(rgb: p.success) : Color(rgb: p.textSecondary)),
                cornerRadius: p.radiusSm
            )

            if hasPortal {
                FerroSecondaryButton(title: "Open Web", palette: p) {
                    store.openConnectorPortal(id: conn.id)
                }
            }
            FerroSecondaryButton(title: "Configure", palette: p) {
                store.configuringConnectorID = conn.id
            }
            if conn.blockedByPolicy {
                // Policy-locked services do not expose sign-in actions.
            } else if isAuthenticating {
                ProgressView()
                    .controlSize(.small)
                FerroSecondaryButton(title: "Cancel", palette: p) {
                    store.cancelConnectorAuth()
                }
            } else if hasKeychain {
                FerroSecondaryButton(title: "Disconnect", palette: p) {
                    store.disconnectConnector(id: conn.id)
                }
            } else {
                FerroSecondaryButton(title: conn.isConnected ? "Re-auth" : "Sign in", palette: p) {
                    store.connectConnector(id: conn.id)
                }
            }
            if conn.sourceLayer == "user_custom" {
                Button {
                    store.removeCustomConnectorService(id: conn.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(rgb: p.textMuted))
                }
                .buttonStyle(.plain)
                .help("Remove custom service")
            }
        }
        .padding(14)
        .background(Color(rgb: p.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
    }

    private func importLocalFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            store.importLocalDesignBundle(from: url, mode: .fork)
        }
    }
}

private struct AddCustomConnectorSheet: View {
    @Bindable var store: StudioStore
    @Environment(\.dismiss) private var dismiss
    @State private var step = 1
    @State private var serviceID = ""
    @State private var displayName = ""
    @State private var endpointURL = ""
    @State private var accountLabel = ""
    @State private var clientID = ""
    @State private var authorizeURL = ""
    @State private var tokenURL = ""
    @State private var scopes = ""
    @State private var isDiscovering = false
    @State private var statusNote: String? = nil
    @State private var errorMessage: String? = nil

    private var step1MissingReason: String? {
        if serviceID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Enter a service ID to continue."
        }
        if endpointURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Enter an issuer or MCP URL."
        }
        return nil
    }

    var body: some View {
        let p = store.activePalette
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add OAuth or MCP Service")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text("Step \(step) of 2 · Shared across Ferro apps")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }
                Spacer()
                FerroSecondaryButton(title: "Close", palette: p) { dismiss() }
            }

            Divider().overlay(Color(rgb: p.borderSubtle))

            if step == 1 {
                labeledInput("Service ID", placeholder: "e.g. figma-enterprise", text: $serviceID, palette: p)
                labeledInput("Display Name", placeholder: "e.g. Figma Enterprise", text: $displayName, palette: p)
                labeledInput("Issuer or MCP URL", placeholder: "https://mcp.example.com", text: $endpointURL, palette: p)
                labeledInput("Account Label (optional)", placeholder: "work or personal", text: $accountLabel, palette: p)
            } else {
                Text("Confirm OAuth endpoints and optional client ID.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                labeledInput("OAuth Client ID (optional)", placeholder: "Client ID", text: $clientID, palette: p)
                labeledInput("Authorize URL", placeholder: "https://auth.example.com/authorize", text: $authorizeURL, palette: p)
                labeledInput("Token URL", placeholder: "https://auth.example.com/token", text: $tokenURL, palette: p)
                labeledInput("Scopes (space-separated)", placeholder: "read offline_access", text: $scopes, palette: p)
            }

            if let statusNote {
                Text(statusNote)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(rgb: p.textSecondary))
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(rgb: p.danger))
            }

            HStack {
                if step > 1 {
                    FerroSecondaryButton(title: "Previous Step", palette: p) {
                        step = 1
                    }
                }
                Spacer()
                if step == 1 {
                    VStack(alignment: .trailing, spacing: 4) {
                        FerroPrimaryButton(
                            title: isDiscovering ? "Discovering…" : "Discover & Continue",
                            palette: p,
                            isDisabled: step1MissingReason != nil || isDiscovering
                        ) {
                            Task { await discoverAndContinue() }
                        }
                        if let reason = step1MissingReason {
                            Text(reason)
                                .font(.system(size: 10.5))
                                .foregroundStyle(Color(rgb: p.textMuted))
                        }
                    }
                } else {
                    FerroPrimaryButton(title: "Add Service", palette: p) {
                        saveCustomService()
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 480)
        .background(Color(rgb: p.bgSurface))
    }

    private func labeledInput(_ title: String, placeholder: String, text: Binding<String>, palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color(rgb: p.textSecondary))
            TextField("", text: text, prompt: Text(placeholder).foregroundStyle(Color(rgb: p.textMuted)))
                .textFieldStyle(.roundedBorder)
        }
    }

    @MainActor
    private func discoverAndContinue() async {
        errorMessage = nil
        statusNote = nil
        isDiscovering = true
        defer { isDiscovering = false }

        let result = await store.discoverOAuthService(url: endpointURL.trimmingCharacters(in: .whitespacesAndNewlines))
        switch result {
        case .success(let summary):
            authorizeURL = summary.authorizeURL
            tokenURL = summary.tokenURL
            statusNote = "Discovered OAuth metadata supporting PKCE S256."
        case .failure:
            statusNote = "No .well-known metadata found — enter endpoints manually or continue for MCP."
        }
        step = 2
    }

    private func saveCustomService() {
        errorMessage = nil
        let scopeList = scopes
            .split(whereSeparator: { $0 == " " || $0 == "," })
            .map(String.init)
        let res = store.addCustomConnectorService(
            id: serviceID,
            displayName: displayName,
            issuerURL: endpointURL,
            authorizeURL: authorizeURL,
            tokenURL: tokenURL,
            scopes: scopeList,
            accountLabel: accountLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : accountLabel,
            clientId: clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : clientID
        )
        switch res {
        case .success:
            dismiss()
        case .failure(let err):
            errorMessage = err.localizedDescription
        }
    }
}

private struct ConnectorConfigSheet: View {
    @Bindable var store: StudioStore
    let connector: ConnectorRecord
    @Environment(\.dismiss) private var dismiss
    @State private var clientId = ""
    @State private var authorizeURL = ""
    @State private var tokenURL = ""
    @State private var scopes = ""
    @State private var isDiscovering = false
    @State private var discoveryNote: String? = nil

    var body: some View {
        let p = store.activePalette
        VStack(alignment: .leading, spacing: 14) {
            Text("Configure \(connector.name) OAuth")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Color(rgb: p.textPrimary))

            Text(connector.id == "claude-design"
                 ? "Leave Client ID blank to use Claude Code browser sign-in (claude.ai), or supply a custom OAuth 2.0 PKCE client."
                 : "Register loopback redirect URI http://127.0.0.1:<port>/oauth/callback in your OAuth app settings.")
                .font(.system(size: 11.5))
                .foregroundStyle(Color(rgb: p.textSecondary))

            VStack(alignment: .leading, spacing: 4) {
                Text("OAuth Client ID")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                TextField("Client ID", text: $clientId)
                    .textFieldStyle(.roundedBorder)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Authorize URL (HTTPS)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    Spacer()
                    if let target = connector.issuerURL ?? connector.portalURL, !target.isEmpty {
                        FerroSecondaryButton(
                            title: isDiscovering ? "Discovering…" : "Discover .well-known",
                            palette: p,
                            isDisabled: isDiscovering
                        ) {
                            Task {
                                isDiscovering = true
                                discoveryNote = nil
                                let res = await store.discoverOAuthService(url: target)
                                isDiscovering = false
                                switch res {
                                case .success(let summary):
                                    authorizeURL = summary.authorizeURL
                                    tokenURL = summary.tokenURL
                                    discoveryNote = "Updated endpoints from \(summary.issuer)."
                                case .failure(let err):
                                    discoveryNote = err.localizedDescription
                                }
                            }
                        }
                    }
                }
                TextField(connector.authorizeURL ?? "https://...", text: $authorizeURL)
                    .textFieldStyle(.roundedBorder)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Token URL (HTTPS)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                TextField(connector.tokenURL ?? "https://...", text: $tokenURL)
                    .textFieldStyle(.roundedBorder)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Scopes")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                TextField(connector.id == "figma" ? "file_content:read" : "read", text: $scopes)
                    .textFieldStyle(.roundedBorder)
            }
            if let discoveryNote {
                Text(discoveryNote)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(rgb: p.textSecondary))
            }

            HStack {
                Spacer()
                FerroSecondaryButton(title: "Cancel", palette: p) { dismiss() }
                FerroPrimaryButton(title: "Save", palette: p) {
                    store.configureConnector(
                        id: connector.id,
                        config: ConnectorOAuthConfig(
                            clientId: clientId.trimmingCharacters(in: .whitespaces).isEmpty ? nil : clientId.trimmingCharacters(in: .whitespaces),
                            authorizeURL: authorizeURL.trimmingCharacters(in: .whitespaces).isEmpty ? nil : authorizeURL.trimmingCharacters(in: .whitespaces),
                            tokenURL: tokenURL.trimmingCharacters(in: .whitespaces).isEmpty ? nil : tokenURL.trimmingCharacters(in: .whitespaces),
                            scopes: scopes.trimmingCharacters(in: .whitespaces).isEmpty ? nil : scopes.trimmingCharacters(in: .whitespaces)
                        )
                    )
                    dismiss()
                }
            }
        }
        .padding(20)
        .frame(width: 480)
        .background(Color(rgb: p.bgSurface))
        .onAppear {
            let existing = store.connectorConfigs[connector.id]
            clientId = existing?.clientId ?? ""
            authorizeURL = existing?.authorizeURL ?? connector.authorizeURL ?? ""
            tokenURL = existing?.tokenURL ?? connector.tokenURL ?? ""
            scopes = existing?.scopes ?? ""
        }
    }
}

// MARK: - Storage Providers (9 Backends + Real DLQ Retry; Zero Token Diff / Pull Boxes)

struct StorageManagerView: View {
    @Bindable var store: StudioStore
    @State private var configuringProvider: StorageProviderRecord? = nil

    var body: some View {
        let p = store.activePalette
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Storage Providers")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        Text("\(store.storageProviders.count) providers · \(store.deadLetterQueue.count) queued retries")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                    Spacer()
                    if !store.deadLetterQueue.isEmpty {
                        FerroSecondaryButton(title: "Retry Queued (\(store.deadLetterQueue.count))", palette: p) {
                            Task { _ = await store.retryDeadLettersAsync() }
                        }
                    }
                    FerroPrimaryButton(title: "Sync All", palette: p, isDisabled: store.activeDesignSystem == nil) {
                        Task { await store.syncAllStorageProviders() }
                    }
                }

                if !store.lastStorageStatus.isEmpty {
                    Text(store.lastStorageStatus)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 12)], spacing: 12) {
                    ForEach(store.storageProviders) { sp in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(sp.name)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                Spacer()
                                StatusTag(sp.status, tone: sp.isConnected ? Color(rgb: p.success) : Color(rgb: p.textSecondary), cornerRadius: p.radiusSm)
                            }
                            Text("\(sp.protocolLabel) · \(sp.platformNote)")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                                .lineLimit(1)
                            HStack(spacing: 8) {
                                if sp.id != "local-vault" {
                                    FerroSecondaryButton(title: "Configure", palette: p) {
                                        configuringProvider = sp
                                    }
                                }
                                FerroSecondaryButton(title: "Sync", palette: p, isDisabled: store.activeDesignSystem == nil) {
                                    Task { await store.syncStorageProvider(id: sp.id) }
                                }
                            }
                        }
                        .padding(14)
                        .background(Color(rgb: p.bgSurface))
                        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    }
                }

                if !store.deadLetterQueue.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("QUEUED RETRIES")
                            .font(.system(size: 10.5, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(Color(rgb: p.textMuted))
                        ForEach(store.deadLetterQueue) { item in
                            HStack(spacing: 10) {
                                Text(item.providerId)
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.warning))
                                Text(item.lastError ?? item.reason)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textSecondary))
                                    .lineLimit(1)
                                Spacer()
                                Text("attempts: \(item.attemptCount)")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textMuted))
                            }
                            .padding(10)
                            .background(Color(rgb: p.bgSurface))
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                        }
                    }
                }
            }
            .padding(24)
        }
        .background(Color(rgb: p.bgCanvas))
        .sheet(item: $configuringProvider) { provider in
            StorageConfigSheet(store: store, provider: provider)
        }
    }
}

private struct StorageConfigSheet: View {
    @Bindable var store: StudioStore
    let provider: StorageProviderRecord
    @Environment(\.dismiss) private var dismiss
    @State private var endpointURL = ""
    @State private var repository = ""
    @State private var localFolder = ""

    var body: some View {
        let p = store.activePalette
        VStack(alignment: .leading, spacing: 14) {
            Text("Configure \(provider.name)")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Color(rgb: p.textPrimary))

            if provider.id == "git" {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Repository (owner/name)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    TextField("owner/repo", text: $repository)
                        .textFieldStyle(.roundedBorder)
                }
            }
            if provider.id == "nextcloud-webdav" || provider.id == "s3-compatible" {
                VStack(alignment: .leading, spacing: 4) {
                    Text("HTTPS Endpoint URL")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    TextField("https://...", text: $endpointURL)
                        .textFieldStyle(.roundedBorder)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Local Sync Folder (optional)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                HStack {
                    TextField("/path/to/folder", text: $localFolder)
                        .textFieldStyle(.roundedBorder)
                    FerroSecondaryButton(title: "Choose…", palette: p) {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        panel.canCreateDirectories = true
                        if panel.runModal() == .OK, let url = panel.url {
                            localFolder = url.path
                        }
                    }
                }
            }
            HStack {
                Spacer()
                FerroSecondaryButton(title: "Cancel", palette: p) { dismiss() }
                FerroPrimaryButton(title: "Save", palette: p) {
                    store.configureStorageProvider(
                        id: provider.id,
                        config: StorageProviderConfig(
                            endpointURL: endpointURL.isEmpty ? nil : endpointURL,
                            repository: repository.isEmpty ? nil : repository,
                            localFolderPath: localFolder.isEmpty ? nil : localFolder
                        )
                    )
                    dismiss()
                }
            }
        }
        .padding(20)
        .frame(width: 440)
        .background(Color(rgb: p.bgSurface))
        .onAppear {
            let existing = store.storageConfigs[provider.id]
            endpointURL = existing?.endpointURL ?? ""
            repository = existing?.repository ?? ""
            localFolder = existing?.localFolderPath ?? ""
        }
    }
}

// MARK: - CLI / MCP & Audit (Truthful Protected Locks + Persisted Policy + Filterable JSONL)

struct CliMcpAuditView: View {
    @Bindable var store: StudioStore
    @State private var selectedCategory: String = "all"

    private let mcpTools: [(name: String, summary: String)] = [
        ("repo_design_context", "Bound tokens, Dark/Light overrides, components, assets, and drift violations for a repo."),
        ("audit_repo", "Scan a repository against active Design System adherence rules (schema_version: 1)."),
        ("component_parity", "Cross-repo component implementation parity matrix for a project."),
        ("ds_assets", "List bundled assets with absolute paths and categories."),
        ("designer_status", "Runtime version, 7 contracts, execution modes, and targets."),
        ("designer_tck", "Run all 7 zero-vtable contract TCK suites."),
        ("ds_get", "Inspect a persisted design system bundle and SHA-256 lock."),
        ("export_bundle", "Compile a design system to a target format."),
        ("router_get", "List detected local AI harnesses alphabetically."),
        ("gate_audit_wcag", "Audit official palettes against WCAG 2.1 AA/AAA."),
        ("project_list", "List persisted GitHub Projects from projects.json."),
        ("storage_sync", "Sync design system bundle to a configured storage provider."),
        ("connector_connect", "Start PKCE OAuth flow for a connector."),
        ("forge_object_3d", "Generate a live 2D/3D asset using an installed local harness."),
        ("widget_catalog_export", "Export constrained token-bound adaptive widget catalog.")
    ]

    var body: some View {
        let p = store.activePalette
        let categories = ["all"] + Array(Set(store.auditEvents.map(\.category))).sorted()
        let filteredEvents = selectedCategory == "all"
            ? store.auditEvents
            : store.auditEvents.filter { $0.category == selectedCategory }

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
                    FerroSecondaryButton(title: "Export JSONL", palette: p) {
                        exportAuditLog()
                    }
                    FerroPrimaryButton(title: "Run 7 Contract Checks", palette: p) {
                        store.runCoreTCK()
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("LIVE WORKSPACE WATCHER & MCP SERVER")
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(Color(rgb: p.textMuted))

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("ferro-designer mcp")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                            Text(store.workspaceWatcherStatus)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer()
                        StatusTag(
                            store.isWatchingWorkspace ? "Watching" : "Idle",
                            tone: store.isWatchingWorkspace ? Color(rgb: p.success) : Color(rgb: p.textMuted),
                            cornerRadius: p.radiusSm
                        )
                    }
                    .padding(10)
                    .background(Color(rgb: p.bgSurface))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))

                    HStack {
                        Text("CAPABILITY CATALOG (\(StudioCapabilityCatalog.allDescriptors.count) · 100% CLI & MCP PARITY)")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .tracking(0.8)
                            .foregroundStyle(Color(rgb: p.textMuted))
                        Spacer()
                    }
                    .padding(.top, 4)

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(StudioCapabilityCatalog.allDescriptors) { item in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.mcpToolName)
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                    .lineLimit(1)
                                Text(item.summary)
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color(rgb: p.textSecondary))
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(rgb: p.bgSurface))
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                            .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("ASSISTANT EXECUTION & AUTONOMY")
                            .font(.system(size: 10.5, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(Color(rgb: p.textMuted))
                        Spacer()
                        FerroSecondaryButton(title: "Reset Panel Sizes & Dock", palette: p) {
                            store.resetWorkspaceLayout()
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Harness access mode")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                Text(store.assistantConfig.accessMode.summary)
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color(rgb: p.textSecondary))
                            }
                            Spacer(minLength: 12)
                            Picker("Access mode", selection: Binding(
                                get: { store.assistantConfig.accessMode },
                                set: { mode in
                                    var cfg = store.assistantConfig
                                    cfg.accessMode = mode
                                    store.updateAssistantConfig(cfg)
                                }
                            )) {
                                ForEach(AssistantAccessMode.allCases) { mode in
                                    Text(mode.label).tag(mode)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(width: 280)
                        }
                        .padding(10)
                        .background(Color(rgb: p.bgSurface))
                        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))

                        policyToggle("Inherit active project repo working directory", isOn: Binding(
                            get: { store.assistantConfig.inheritActiveRepoCwd },
                            set: { on in
                                var cfg = store.assistantConfig
                                cfg.inheritActiveRepoCwd = on
                                store.updateAssistantConfig(cfg)
                            }
                        ), description: "Run harness tools rooted inside the selected cloned repository (falls back to active design system bundle).", palette: p)

                        policyToggle("Auto-apply proposals in Auto-Parallel", isOn: Binding(
                            get: { store.assistantConfig.autoApplyProposals },
                            set: { on in
                                var cfg = store.assistantConfig
                                cfg.autoApplyProposals = on
                                store.updateAssistantConfig(cfg)
                            }
                        ), description: "Immediately apply returned token/component proposals when running in Auto-Parallel mode.", palette: p)

                        HStack(spacing: 12) {
                            HStack {
                                Text("Harness timeout")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                Spacer()
                                StudioMenuPicker(
                                    selection: Binding(
                                        get: { store.assistantConfig.timeoutSeconds },
                                        set: { val in
                                            var cfg = store.assistantConfig
                                            cfg.timeoutSeconds = val
                                            store.updateAssistantConfig(cfg)
                                        }
                                    ),
                                    options: [60, 120, 180, 300, 600],
                                    label: { "\($0)s" },
                                    palette: p
                                )
                                .frame(width: 110)
                            }
                            .padding(10)
                            .background(Color(rgb: p.bgSurface))
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))

                            HStack {
                                Text("Conversation history window")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(Color(rgb: p.textPrimary))
                                Spacer()
                                StudioMenuPicker(
                                    selection: Binding(
                                        get: { store.assistantConfig.maxHistoryTurns },
                                        set: { val in
                                            var cfg = store.assistantConfig
                                            cfg.maxHistoryTurns = val
                                            store.updateAssistantConfig(cfg)
                                        }
                                    ),
                                    options: [6, 12, 20, 40],
                                    label: { "\($0) turns" },
                                    palette: p
                                )
                                .frame(width: 120)
                            }
                            .padding(10)
                            .background(Color(rgb: p.bgSurface))
                            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("PROCESS SAFETY POLICY")
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(Color(rgb: p.textMuted))

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("read_only_default")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                            Text(store.policy.readOnlyDefault ? "Active — all writes and network calls require explicit opt-in below." : "Relaxed while one or more opt-in capabilities are enabled.")
                                .font(.system(size: 11))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                        }
                        Spacer()
                        StatusTag(
                            store.policy.readOnlyDefault ? "On · Protected" : "Opt-in active",
                            tone: store.policy.readOnlyDefault ? Color(rgb: p.success) : Color(rgb: p.warning),
                            cornerRadius: p.radiusSm
                        )
                    }
                    .padding(10)
                    .background(Color(rgb: p.bgSurface))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))

                    policyToggle("allow_storage_sync", isOn: Binding(
                        get: { store.policy.allowStorageSync },
                        set: { store.setPolicyFlag(storageSync: $0) }
                    ), description: "Allow syncing bundles to remote storage and opening GitHub PRs.", palette: p)
                    policyToggle("allow_connector_network", isOn: Binding(
                        get: { store.policy.allowConnectorNetwork },
                        set: { store.setPolicyFlag(connectorNetwork: $0) }
                    ), description: "Allow initiating OAuth 2.0 PKCE flows with connectors.", palette: p)
                    policyToggle("allow_local_3d_tools", isOn: Binding(
                        get: { store.policy.allowLocal3dTools },
                        set: { store.setPolicyFlag(local3dTools: $0) }
                    ), description: "Allow MCP forge_object_3d tool to invoke installed AI harnesses.", palette: p)
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("REDACTED AUDIT TRAIL")
                            .font(.system(size: 10.5, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(Color(rgb: p.textMuted))
                        Spacer()
                        StudioMenuPicker(
                            selection: $selectedCategory,
                            options: categories,
                            label: { $0 == "all" ? "All categories" : $0 },
                            palette: p
                        )
                        .frame(width: 170)
                    }

                    ForEach(filteredEvents) { ev in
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
                        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    }
                }
            }
            .padding(24)
        }
        .background(Color(rgb: p.bgCanvas))
    }

    private func policyToggle(_ key: String, isOn: Binding<Bool>, description: String, palette p: ThemePalette) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(key)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                Text(description)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(rgb: p.textSecondary))
            }
            Spacer(minLength: 12)
            Toggle(key, isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(rgb: p.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
    }

    private func exportAuditLog() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "ferro-designer-audit.jsonl"
        if panel.runModal() == .OK, let url = panel.url,
           let data = try? Data(contentsOf: store.auditLogger.fileURL) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
