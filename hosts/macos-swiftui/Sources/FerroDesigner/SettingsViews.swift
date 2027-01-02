import SwiftUI
import AppKit
import UniformTypeIdentifiers
import FerroDesignerKit

// MARK: - Capability Router (Live Detection + Persisted Route Overrides)

struct CapabilityRouterView: View {
    @Bindable var store: StudioStore
    private let candidateProviders = StudioStore.routableProviderIDs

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
                            store.setExecutionMode(mode)
                        }
                    )) {
                        ForEach(ExecutionMode.allCases) { m in
                            Text(m.label).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 220)
                }

                if let note = store.chosenModelRoutingNote {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(note)
                            .font(.system(size: 12))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 10)
                        FerroSecondaryButton(title: "Use Auto", palette: p) {
                            store.letRouterPickModel()
                        }
                    }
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

    private func filtered(_ rows: [ConnectorRow]) -> [ConnectorRow] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return rows.filter { row in
            let matchesCategory: Bool = {
                switch categoryFilter {
                case "design": return row.categoryKey == "design_system" || row.categoryKey == "design_reference"
                case "code": return row.categoryKey == "code_hosting" || row.categoryKey == "issue_tracking" || row.categoryKey == "knowledge_base"
                case "storage": return row.categoryKey == "cloud_storage"
                case "custom": return row.isAdded || row.categoryKey == "custom"
                default: return true
                }
            }()
            if !matchesCategory { return false }
            if q.isEmpty { return true }
            return row.name.lowercased().contains(q)
                || row.id.lowercased().contains(q)
                || row.category.lowercased().contains(q)
                || row.detail.lowercased().contains(q)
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
        let rows = store.connectorRows()
        let shownRows = filtered(rows)
        // A service counts as connected only when Ferro Designer itself holds a sign-in for it.
        let connectedCount = rows.filter { $0.state == .connected }.count

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Connectors")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                        Text("\(rows.count) services · \(connectedCount) connected · \(SecretStorage.process.summary)")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                    Spacer()
                    FerroSecondaryButton(title: "Refresh", palette: p) {
                        Task { await store.refreshConnectorsAndStorageAsync() }
                    }
                    StudioActionMenu(title: "Import", palette: p) {
                        Button("Import from Claude Design…") {
                            store.showClaudeImportSheet = true
                        }
                        Button("Import Local Bundle…") {
                            importLocalFile()
                        }
                    }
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

                // The one place that leads to the setting every disabled sign-in button names.
                if !store.policy.allowsConnectorSignIn {
                    HStack(spacing: 10) {
                        Text("Connector Network is off, so no service can sign in.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                        Spacer()
                        FerroSecondaryButton(title: "Open Settings", palette: p) {
                            store.navigate(to: .cliMcp)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color(rgb: p.bgSurface))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                }

                if !store.lastConnectorStatus.isEmpty {
                    Text(store.lastConnectorStatus)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                }

                if shownRows.isEmpty {
                    Text("No services match this filter.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color(rgb: p.textMuted))
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(rgb: p.bgSurface))
                        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                } else {
                    ForEach(shownRows) { row in
                        connectorRow(row, palette: p)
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

    /// One status, one category label, at most one button, and a menu for the rest.
    @ViewBuilder
    private func connectorRow(_ row: ConnectorRow, palette p: ThemePalette) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(row.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text(row.category)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(rgb: p.textMuted))
                }
                Text(row.detail)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                    .lineLimit(1)
                    .truncationMode(.tail)
                // Why the service stands as it does. A sentence wraps here; it would not fit a tag.
                if let note = row.note {
                    Text(inlineCode: note)
                        .font(.system(size: 12))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)

            StatusTag(row.status, tone: statusColor(row.tone, palette: p), cornerRadius: p.radiusSm)

            if row.isWorking {
                ProgressView()
                    .controlSize(.small)
            }
            if let action = row.action {
                FerroSecondaryButton(title: action.title, palette: p, isDisabled: row.actionIsBlocked) {
                    perform(action, on: row)
                }
            }
            if !row.menu.isEmpty {
                StudioActionMenu(title: row.menuTitle, palette: p) {
                    ForEach(Array(row.menu.enumerated()), id: \.offset) { index, item in
                        // One divider sets the items that remove something apart from the rest.
                        if item.removesSomething, index > 0, !row.menu[index - 1].removesSomething {
                            Divider()
                        }
                        menuButton(item, on: row)
                    }
                }
            }
        }
        .padding(14)
        .background(Color(rgb: p.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 4).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
    }

    private func statusColor(_ tone: ConnectorRow.Tone, palette p: ThemePalette) -> Color {
        switch tone {
        case .success: return Color(rgb: p.success)
        case .warning: return Color(rgb: p.warning)
        case .neutral: return Color(rgb: p.textSecondary)
        }
    }

    private func perform(_ action: ConnectorRow.Action, on row: ConnectorRow) {
        switch action {
        case .connect, .reconnect, .tryAgain:
            store.connectConnector(id: row.id)
        case .cancel:
            store.cancelConnectorAuth()
        case .edit:
            store.configuringConnectorID = row.id
        }
    }

    @ViewBuilder
    private func menuButton(_ item: ConnectorRow.MenuItem, on row: ConnectorRow) -> some View {
        switch item {
        case .useAccount(let account, _, let isDefault):
            Button {
                store.setDefaultConnectorAccount(handleID: account)
            } label: {
                if isDefault {
                    Label(item.title, systemImage: "checkmark")
                } else {
                    Text(item.title)
                }
            }
        case .openWebsite:
            Button(item.title) { store.openConnectorPortal(id: row.id) }
        case .edit:
            Button(item.title) { store.configuringConnectorID = row.id }
        case .signOut(let account, _):
            Button(item.title, role: .destructive) {
                store.disconnectConnectorAccount(handleID: account, providerID: row.id)
            }
        case .signOutAll, .removeOldSignIn:
            Button(item.title, role: .destructive) { store.disconnectConnector(id: row.id) }
        case .removeService:
            Button(item.title, role: .destructive) { store.removeCustomConnectorService(id: row.id) }
        }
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

// MARK: - Storage Providers (only the ones the app has code for, and the retry queue)

struct StorageManagerView: View {
    @Bindable var store: StudioStore
    @State private var configuringProvider: StorageProviderRecord? = nil

    /// The settings a person can change for a provider. None means the row has no Configure button.
    private func settings(of provider: StorageProviderRecord) -> [StorageProviderSetting] {
        StorageProviderCatalog.kind(id: provider.id)
            .map { StorageProviderCatalog.settings(for: $0, config: store.storageConfigs[provider.id]) } ?? []
    }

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

                if store.activeDesignSystem == nil {
                    // The reason every Sync button on this screen is disabled.
                    Text("Choose a design system to sync.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(rgb: p.textMuted))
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
                            // A folder path keeps both ends: the start says which drive, the end says which folder.
                            Text("\(sp.protocolLabel) · \(sp.platformNote)")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(sp.platformNote)
                            HStack(spacing: 8) {
                                if !settings(of: sp).isEmpty {
                                    FerroSecondaryButton(title: "Configure", palette: p) {
                                        configuringProvider = sp
                                    }
                                }
                                // The status tag above says why a provider that is not ready cannot sync.
                                FerroSecondaryButton(
                                    title: "Sync", palette: p,
                                    isDisabled: store.activeDesignSystem == nil || !sp.isConnected
                                ) {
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
            StorageConfigSheet(store: store, provider: provider, settings: settings(of: provider))
        }
    }
}

/// The settings of one storage provider. It shows only the fields that the provider's sync reads.
private struct StorageConfigSheet: View {
    @Bindable var store: StudioStore
    let provider: StorageProviderRecord
    let settings: [StorageProviderSetting]
    @Environment(\.dismiss) private var dismiss
    @State private var endpointURL = ""
    @State private var localFolder = ""

    /// What the folder does for this provider, in one or two sentences.
    private var folderExplanation: String {
        let kind = StorageProviderCatalog.kind(id: provider.id)
        if kind?.id == StorageProviderCatalog.folderID {
            return "The design system is copied into this folder. A folder that a sync app keeps, such as a Dropbox folder, also works."
        }
        if kind?.reach == .folderOnly {
            return "Ferro Designer cannot sign in to \(provider.name). It copies the design system into this folder. Clear the folder to take \(provider.name) off the list."
        }
        return "While a folder is set, the design system is copied there and is not sent to \(provider.name)."
    }

    /// Set when the typed folder is not a folder on this Mac. Saving stays possible: the drive may be unplugged.
    private var folderProblem: String? {
        let path = localFolder.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return nil }
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
        return exists ? nil : "This folder is not on this Mac right now. Sync stays off until it is."
    }

    var body: some View {
        let p = store.activePalette
        VStack(alignment: .leading, spacing: 14) {
            Text("Configure \(provider.name)")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Color(rgb: p.textPrimary))

            if settings.contains(.endpoint) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("HTTPS Endpoint URL")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    TextField("https://storage.example.com/designs", text: $endpointURL)
                        .textFieldStyle(.roundedBorder)
                }
            }
            if settings.contains(.folder) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Folder")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                    HStack {
                        TextField("/Users/you/Design", text: $localFolder)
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
                    Text(folderProblem ?? folderExplanation)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(rgb: folderProblem == nil ? p.textMuted : p.warning))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Spacer()
                FerroSecondaryButton(title: "Cancel", palette: p) { dismiss() }
                FerroPrimaryButton(title: "Save", palette: p) {
                    // Only the fields on this sheet change. Anything else that is saved stays as it is.
                    var config = store.storageConfigs[provider.id] ?? StorageProviderConfig()
                    if settings.contains(.endpoint) {
                        config.endpointURL = endpointURL.isEmpty ? nil : endpointURL
                    }
                    if settings.contains(.folder) {
                        let folder = localFolder.trimmingCharacters(in: .whitespacesAndNewlines)
                        config.localFolderPath = folder.isEmpty ? nil : folder
                    }
                    store.configureStorageProvider(id: provider.id, config: config)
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
            localFolder = existing?.localFolderPath ?? ""
        }
    }
}

// MARK: - CLI / MCP & Audit (Truthful Protected Locks + Persisted Policy + Filterable JSONL)

struct CliMcpAuditView: View {
    @Bindable var store: StudioStore
    @State private var selectedCategory: String = "all"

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

                // First on the screen: other screens send a person here to turn one of these on,
                // and the tool catalog below is long.
                policySection(palette: p)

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
                                .foregroundStyle(Color(rgb: p.accentText))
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

    /// What the app may do beyond this Mac: the read-only default and the three switches that relax it.
    private func policySection(palette p: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("PROCESS SAFETY POLICY")
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(Color(rgb: p.textMuted))

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Read-Only by Default")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text(store.policy.readOnlyDefault
                        ? "Nothing syncs to remote storage, signs in to a service or runs local AI tools until you turn on a switch below."
                        : "One or more of the switches below are on.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                StatusTag(
                    store.policy.readOnlyDefault ? "On · Protected" : "Off",
                    tone: store.policy.readOnlyDefault ? Color(rgb: p.success) : Color(rgb: p.warning),
                    cornerRadius: p.radiusSm
                )
            }
            .padding(10)
            .background(Color(rgb: p.bgSurface))
            .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))

            ForEach(StudioToolPolicyGate.switches, id: \.self) { gate in
                policySwitch(gate, palette: p)
            }
        }
    }

    /// One of the three switches: its plain name, what it allows, and the argument that allows a single call.
    private func policySwitch(_ gate: StudioToolPolicyGate, palette p: ThemePalette) -> some View {
        let isOn = Binding(
            get: { store.policy.allows(gate) },
            set: { on in
                switch gate {
                case .storageSync: store.setPolicyFlag(storageSync: on)
                case .connectorNetwork: store.setPolicyFlag(connectorNetwork: on)
                case .localAssetGeneration: store.setPolicyFlag(local3dTools: on)
                case .none: break
                }
            }
        )
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(gate.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                Text(gate.summary)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(rgb: p.textSecondary))
                    .fixedSize(horizontal: false, vertical: true)
                if let flag = gate.commandLineFlag {
                    Text("For one command: \(flag)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color(rgb: p.textMuted))
                        .textSelection(.enabled)
                }
            }
            Spacer(minLength: 12)
            Toggle(gate.title, isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(rgb: p.bgSurface))
        .overlay(RoundedRectangle(cornerRadius: p.radiusSm + 2).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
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
