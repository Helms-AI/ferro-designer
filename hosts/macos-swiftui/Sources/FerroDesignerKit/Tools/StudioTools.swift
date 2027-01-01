import Foundation
import FerroWebConnectorsKit

/// Navigation, undo, model routing, conversations, connectors and storage.
public enum StudioTools: StudioToolModule {
    public static let tools: [StudioTool] = navigation + routing + conversations + connectors + storage
}

// MARK: - Navigation and undo

private extension StudioTools {
    static let navigation: [StudioTool] = [
        StudioTool(StudioCapabilityDescriptor(
            id: .studioStateGet, cliVerb: "studio", cliSubverb: "state", category: "studio",
            summary: "Read what the open app shows: screen, section, active project and system, model, mode and undo state",
            mutatesDisk: false, requiresRunningApp: true
        )) { context in
            let store = context.store
            return [
                "screen": .string(store.screen.rawValue),
                "section": store.screen == .designSystem
                    ? .string(DesignSystemSection(navigationID: store.designSystemSection).slug) : .null,
                "palette": .string(store.paletteID.rawValue),
                "preview_light_mode": .bool(store.designSystemPreviewLightMode),
                "preview_variant": .string(store.designSystemPreviewVariant.rawValue),
                "project": .text(store.activeProject?.id),
                "system": .text(store.activeDesignSystem?.id),
                "preview_repo": .text(store.selectedPreviewRepoFullName),
                "forge_asset": .text(store.currentForgeAsset?.id),
                "model": .text(store.assistantModelMenu.first { $0.isChosen }?.id ?? (store.routerPicksModel ? nil : store.selectedModelID)),
                "effort": .text(store.aiEffort.isEmpty ? nil : store.aiEffort),
                "execution_mode": .string(store.executionMode.rawValue),
                "assistant_access_mode": .string(store.assistantConfig.accessMode.rawValue),
                "conversation_scope": .string(store.assistantScopePreference.rawValue),
                "conversation_thread": .string(store.activeAssistantThreadID),
                "staged_patch_count": .int(store.stagedRepoPatches.count),
                "connector_sign_in": .text(store.authenticatingConnectorID),
                "connector_status": .string(ToolLogRedactor.redact(text: store.lastConnectorStatus)),
                "can_undo": .bool(store.canUndo),
                "can_redo": .bool(store.canRedo)
            ]
        },
        StudioTool(StudioCapabilityDescriptor(
            id: .studioNavigate, cliVerb: "studio", cliSubverb: "navigate", category: "studio",
            summary: "Open a screen, a Design System section, or one asset, mark, lesson or page",
            mutatesDisk: false,
            inputProperties: [
                "screen": ToolInput.text("Screen: \(StudioScreen.allCases.map(\.rawValue).joined(separator: ", "))"),
                "section": ToolInput.text("Design System section: \(DesignSystemSection.allCases.map(\.slug).joined(separator: ", "))"),
                "item": ToolInput.text("What to show there: an asset ID (assetForge), mark ID (brand), or lesson or trial ID (knowledge)")
            ],
            requiresRunningApp: true
        )) { context in
            let store = context.store
            // "app_designer" and "app-designer" mean appDesigner.
            var arguments = context.arguments
            if let name = arguments.text("screen") { arguments["screen"] = .string(name.filter(\.isLetter)) }
            let requested = try arguments.choice("screen", StudioScreen.self)
            let section = try context.arguments.text("section").map { slug in
                guard let found = DesignSystemSection.allCases.first(where: { $0.slug == slug.lowercased() }) else {
                    throw StudioToolError.invalidArgument(name: "section", reason: "'\(slug)' is not a Design System section")
                }
                return found
            }
            guard let screen = requested ?? (section == nil ? nil : .designSystem) else {
                throw StudioToolError.missingArgument("screen or section")
            }
            guard section == nil || screen == .designSystem else {
                throw StudioToolError.invalidArgument(name: "section", reason: "only the designSystem screen has sections")
            }
            if let item = arguments.text("item") {
                switch screen {
                case .assetForge:
                    guard let asset = store.forgeHistory.first(where: { $0.id == item.lowercased() }) else { throw StudioToolError.notFound(kind: "asset", id: item) }
                    store.selectForgeHistoryItem(asset)
                case .brand:
                    guard store.brand(for: store.activeDesignSystemID).marks.contains(where: { $0.id == item }) else { throw StudioToolError.notFound(kind: "mark", id: item) }
                    store.brandFocus = item
                case .knowledge:
                    guard store.designLessons.contains(where: { $0.id == item }) || store.designTrials.contains(where: { $0.id == item }) else {
                        throw StudioToolError.notFound(kind: "lesson or trial", id: item)
                    }
                    store.knowledgeFocus = item
                default: throw StudioToolError.invalidArgument(name: "item", reason: "\(screen.rawValue) has no items to open")
                }
            } else if screen == .brand { store.brandFocus = nil }
            let changed = store.screen != screen || section.map { $0.rawValue != store.designSystemSection } ?? false
            if let section { store.designSystemSection = section.rawValue }
            store.navigate(to: screen)
            return ["screen": .string(screen.rawValue), "section": .text(section?.slug), "changed": .bool(changed)]
        },
        StudioTool(StudioCapabilityDescriptor(
            id: .studioUndo, cliVerb: "studio", cliSubverb: "undo", category: "studio",
            summary: "Undo the last change in the open app", mutatesDisk: true, requiresRunningApp: true
        )) { context in
            guard context.store.canUndo else { throw StudioToolError.failed("there is nothing to undo") }
            context.store.undo()
            return historyState(context.store)
        },
        StudioTool(StudioCapabilityDescriptor(
            id: .studioRedo, cliVerb: "studio", cliSubverb: "redo", category: "studio",
            summary: "Redo the last undone change in the open app", mutatesDisk: true, requiresRunningApp: true
        )) { context in
            guard context.store.canRedo else { throw StudioToolError.failed("there is nothing to redo") }
            context.store.redo()
            return historyState(context.store)
        }
    ]

    @MainActor
    static func historyState(_ store: StudioStore) -> StudioToolOutput {
        [
            "screen": .string(store.screen.rawValue), "palette": .string(store.paletteID.rawValue),
            "system": .text(store.activeDesignSystem?.id),
            "can_undo": .bool(store.canUndo), "can_redo": .bool(store.canRedo)
        ]
    }

    /// `persistSettings` swallows write errors, so check the file before reporting success.
    @MainActor
    static func requireSaved<Value: Equatable>(_ store: StudioStore, _ path: KeyPath<AppSettings, Value>, _ expected: Value) throws {
        guard store.persistence.loadSettings()[keyPath: path] == expected else {
            throw StudioToolError.failed("the change could not be saved to settings.json")
        }
    }
}

// MARK: - Models and routing

private extension StudioTools {
    static let routing: [StudioTool] = [
        StudioTool(StudioCapabilityDescriptor(
            id: .modelSelect, cliVerb: "model", cliSubverb: "select", category: "router",
            summary: "Choose the model that answers every prompt, or auto to let the Router pick; set the chosen model's effort",
            mutatesDisk: true,
            inputProperties: [
                "model": ToolInput.text("Model ID from router_get, or auto (default: the current choice)"),
                "effort": ToolInput.text("Effort level the chosen model supports. Auto has none.")
            ]
        )) { context in
            let store = context.store
            await context.ensureHarnesses()
            let requested = context.arguments.text("model")
            let effort = context.arguments.text("effort")
            guard requested != nil || effort != nil else { throw StudioToolError.missingArgument("model or effort") }
            if requested == AssistantModelMenu.autoID || (requested == nil && store.routerPicksModel) {
                guard effort == nil else {
                    throw StudioToolError.invalidArgument(name: "effort", reason: "Auto has no effort level: choose a model to set one")
                }
                store.letRouterPickModel()
                try requireSaved(store, \.selectedModelID, nil)
                return ["model": .string(AssistantModelMenu.autoID), "label": .string(AssistantModelMenu.autoLabel), "effort": .null]
            }
            let modelID = requested ?? store.selectedModelID
            guard let model = store.providerGroups.model(named: modelID) else {
                throw StudioToolError.notFound(kind: "model", id: modelID)
            }
            if let effort, !model.effortValues.contains(effort) {
                let valid = model.effortValues.isEmpty ? "none" : model.effortValues.joined(separator: ", ")
                throw StudioToolError.invalidArgument(name: "effort", reason: "\(model.id) supports: \(valid)")
            }
            if requested != nil { store.selectModel(model) }
            if let effort { store.setModelEffort(effort) }
            try requireSaved(store, \.selectedModelID, model.id)
            return ["model": .string(model.id), "label": .string(model.label), "effort": .text(store.aiEffort.isEmpty ? nil : store.aiEffort)]
        },
        StudioTool(StudioCapabilityDescriptor(
            id: .routerSetOverride, cliVerb: "router", cliSubverb: "set-override", category: "router",
            summary: "Choose which provider handles a specialty", mutatesDisk: true,
            inputProperties: [
                "specialty": ToolInput.text("Specialty: \(CapabilitySpecialty.allCases.map(\.rawValue).joined(separator: ", "))"),
                "provider": ToolInput.text("Provider: \(StudioStore.routableProviderIDs.joined(separator: ", "))")
            ],
            requiredInputs: ["specialty", "provider"]
        )) { context in
            let store = context.store
            guard let specialty = try context.arguments.choice("specialty", CapabilitySpecialty.self) else {
                throw StudioToolError.missingArgument("specialty")
            }
            let provider = try context.arguments.requiredText("provider").lowercased()
            guard StudioStore.routableProviderIDs.contains(provider) else {
                throw StudioToolError.invalidArgument(name: "provider", reason: "expected one of \(StudioStore.routableProviderIDs.joined(separator: ", "))")
            }
            await context.ensureHarnesses()
            store.setRouteOverride(specialty: specialty.rawValue, providerId: provider)
            try requireSaved(store, \.routeOverrides, store.routeOverrides)
            let route = store.routes.first { $0.specialty == specialty.rawValue }
            return ["specialty": .string(specialty.rawValue), "provider": .string(provider), "availability": .text(route?.availability)]
        },
        StudioTool(StudioCapabilityDescriptor(
            id: .routerSetMode, cliVerb: "router", cliSubverb: "set-mode", category: "router",
            summary: "Switch between Auto-Parallel and Director mode", mutatesDisk: true,
            inputProperties: ["mode": ToolInput.text("auto_parallel or director")],
            requiredInputs: ["mode"]
        )) { context in
            guard let mode = try context.arguments.choice("mode", ExecutionMode.self) else {
                throw StudioToolError.missingArgument("mode")
            }
            context.store.setExecutionMode(mode)
            try requireSaved(context.store, \.executionMode, mode)
            return ["mode": .string(mode.rawValue)]
        }
    ]
}

// MARK: - Conversations

private extension StudioTools {
    static let conversations: [StudioTool] = [
        StudioTool(StudioCapabilityDescriptor(
            id: .assistantThreadDelete, cliVerb: "assistant-thread-delete", category: "conversations",
            summary: "Delete a saved assistant conversation", mutatesDisk: true,
            inputProperties: [
                "thread_id": ToolInput.text("Thread ID from assistant_threads"),
                "scope": ToolInput.text("global or project (default: the current scope)"),
                "project": ToolInput.text("Project ID when the thread belongs to another project")
            ],
            requiredInputs: ["thread_id"], requiresConfirmation: true
        )) { context in
            let store = context.store
            let threadID = try context.arguments.requiredText("thread_id")
            let scope = try conversationScope(context)
            let archive = store.conversationStore.loadArchive(for: scope)
            let isCurrentScope = scope == store.effectiveConversationScope
            guard archive.threads.contains(where: { $0.id == threadID })
                || (isCurrentScope && store.assistantThreads.contains(where: { $0.id == threadID })) else {
                throw StudioToolError.notFound(kind: "conversation", id: threadID)
            }
            if isCurrentScope, threadID == store.activeAssistantThreadID, store.isAssisting {
                store.performWhenAssistantIsIdle { $0.deleteAssistantThread(id: threadID) }
                return ["thread_id": .string(threadID), "applies": "after_this_reply"]
            }
            if isCurrentScope {
                store.deleteAssistantThread(id: threadID)
            } else {
                try store.conversationStore.updateArchive(for: scope) { current in
                    let index = try current.index(of: threadID)
                    current.retireThread(at: index, delete: true)
                }
            }
            guard !store.conversationStore.loadArchive(for: scope).threads.contains(where: { $0.id == threadID }) else {
                throw StudioToolError.failed("the conversation could not be deleted from disk")
            }
            return ["thread_id": .string(threadID), "applies": "now"]
        },
        StudioTool(StudioCapabilityDescriptor(
            id: .assistantScopeSet, cliVerb: "assistant-scope-set", category: "conversations",
            summary: "Choose whether conversations belong to the active project or are global", mutatesDisk: true,
            inputProperties: ["scope": ToolInput.text("active_project or global")],
            requiredInputs: ["scope"]
        )) { context in
            let store = context.store
            guard let scope = try context.arguments.choice("scope", AssistantScopePreference.self) else {
                throw StudioToolError.missingArgument("scope")
            }
            guard scope != store.assistantScopePreference else {
                return ["scope": .string(scope.rawValue), "changed": false]
            }
            let deferred = store.performWhenAssistantIsIdle { $0.setAssistantScopePreference(scope) }
            if !deferred { try requireSaved(store, \.assistantScopePreference, scope) }
            return ["scope": .string(scope.rawValue), "changed": true, "applies": deferred ? "after_this_reply" : "now"]
        },
        // Replaces the disk version, which let a tool raise its own access mode.
        StudioTool(StudioCapabilityDescriptor(
            id: .assistantConfigSet, cliVerb: "assistant-config-set", category: "assistant",
            summary: "Change assistant timeout, history length and working folder; access mode and auto-apply are set only in the app",
            mutatesDisk: true,
            inputProperties: [
                "inherit_cwd": ToolInput.flag("Run harnesses in the active repo folder"),
                "timeout_seconds": ToolInput.integer("Harness timeout in seconds (30 to 600)"),
                "max_history_turns": ToolInput.integer("Recent turns sent to harnesses (0 to 40)")
            ]
        )) { context in
            let arguments = context.arguments
            for name in ["access_mode", "auto_apply"] where arguments[name] != nil {
                throw StudioToolError.invalidArgument(name: name, reason: "only a person can change this, in Ferro Designer settings")
            }
            var config = context.store.assistantConfig
            let inherit = try arguments.bool("inherit_cwd")
            let timeout = try arguments.int("timeout_seconds", in: 30...600)
            let turns = try arguments.int("max_history_turns", in: 0...40)
            guard inherit != nil || timeout != nil || turns != nil else {
                throw StudioToolError.missingArgument("inherit_cwd, timeout_seconds or max_history_turns")
            }
            config.inheritActiveRepoCwd = inherit ?? config.inheritActiveRepoCwd
            config.timeoutSeconds = timeout ?? config.timeoutSeconds
            config.maxHistoryTurns = turns ?? config.maxHistoryTurns
            context.store.updateAssistantConfig(config)
            try requireSaved(context.store, \.assistantConfig, config)
            return [
                "access_mode": .string(config.accessMode.rawValue), "auto_apply": .bool(config.autoApplyProposals),
                "inherit_cwd": .bool(config.inheritActiveRepoCwd), "timeout_seconds": .int(config.timeoutSeconds),
                "max_history_turns": .int(config.maxHistoryTurns)
            ]
        }
    ]

}

extension StudioTools {
    @MainActor
    static func conversationScope(_ context: StudioToolContext) throws -> ConversationScope {
        switch context.arguments.text("scope")?.lowercased() {
        case "global": return .global
        case "project": return .project(try context.project().id)
        case nil:
            return context.arguments.text("project") == nil
                ? context.store.effectiveConversationScope : .project(try context.project().id)
        case .some(let other):
            throw StudioToolError.invalidArgument(name: "scope", reason: "'\(other)' is not one of global, project")
        }
    }
}

// MARK: - Connectors

private extension StudioTools {
    static let connectorInput = ToolInput.text("Connector ID from connector_list")

    static let connectors: [StudioTool] = [
        // Replaces the disk version, which could not see a sign-in that is open in the app.
        StudioTool(StudioCapabilityDescriptor(
            id: .connectorList, cliVerb: "connector", cliSubverb: "list", category: "connectors",
            summary: "List every service with its state (not_connected, connecting, connected, needs_sign_in, unavailable or locked), how it signs in (one_click, access_key, command_line or not_offered), the reason when there is one, and its accounts; never a token",
            mutatesDisk: false,
            inputProperties: ["connectors_dir": ToolInput.text("Optional connector registry directory override")]
        )) { context in
            let store = context.store
            let own = store.webConnectorRegistry.configDirectory
            if let other = context.arguments.text("connectors_dir").map({ URL(fileURLWithPath: $0, isDirectory: true) }),
               other.standardizedFileURL != own.standardizedFileURL {
                // A registry the app does not run on: only what is saved there is known.
                let saved = WebConnectorRegistryBridge(configDirectory: other)
                    .buildConnectorRecords(secretStore: store.secretStore, configuredMcpServers: [], claudeAuth: nil)
                return try output(ConnectorListResult(
                    connectorsDir: other.path, providers: saved.map { ConnectorListEntry(record: $0) }
                ))
            }
            // The GitHub service follows `gh`. When nobody asked it yet, ask now, the way
            // `github_auth_status` does, so the two tools cannot disagree.
            if store.githubSignIn == .checking, !store.isRefreshingGitHub {
                _ = await store.refreshGitHubIdentity()
            }
            // Only the open app asks the Claude command line tool whether it is signed in.
            if context.isLiveApp {
                await store.refreshConnectorsAndStorageAsync()
            } else {
                store.refreshConnectorsAndStorage()
            }
            return try output(ConnectorListResult(connectorsDir: own.path, providers: store.connectorListEntries()))
        },
        StudioTool(StudioCapabilityDescriptor(
            id: .connectorConnect, cliVerb: "connector-connect", category: "connectors",
            summary: "Start browser sign-in for a connector in the open app, or cancel one; the person finishes it in the browser. status is waiting_for_person, connected, failed (with a failure code) or cancelled",
            mutatesDisk: true,
            inputProperties: ["connector": connectorInput, "cancel": ToolInput.flag("Cancel the open sign-in for this connector")],
            requiredInputs: ["connector"], requiresRunningApp: true, policyGate: .connectorNetwork
        )) { context in
            let store = context.store
            let connector = try connector(context)
            if try context.arguments.bool("cancel") == true {
                guard store.authenticatingConnectorID == connector.id else {
                    throw StudioToolError.failed("no sign-in is open for \(connector.id)")
                }
                store.cancelConnectorAuth()
                return try output(ConnectorConnectResult(
                    connector: connector.id, status: .cancelled, message: "Cancelled the sign-in for \(connector.name)."
                ))
            }
            guard !connector.blockedByPolicy else {
                return try output(ConnectorConnectResult(connector: connector.id, failure: .lockedByOrganization))
            }
            if let open = store.authenticatingConnectorID {
                throw StudioToolError.failed("a sign-in for \(open) is already open; finish or cancel it first")
            }
            // A service the person added cannot start until it has a client ID. Say so without opening anything.
            guard !store.connectorNeedsOwnClientID(connector.id) else {
                return try output(ConnectorConnectResult(connector: connector.id, failure: ConnectorSignInFailure(
                    code: needsClientID,
                    message: "\(connector.id) needs your own OAuth client ID; set client_id with connector_configure first"
                )))
            }
            store.connectConnector(id: connector.id, policy: context.effectivePolicy)
            // Setup errors arrive at once; after that the person is in the browser.
            for _ in 0..<20 where store.authenticatingConnectorID == connector.id {
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            switch store.lastConnectorAuthResult {
            case .success(let outcome):
                return try output(ConnectorConnectResult(
                    connector: connector.id, status: .connected, message: ToolLogRedactor.redact(text: outcome.summary)
                ))
            case .failure(let error):
                return try output(ConnectorConnectResult(
                    connector: connector.id, failure: signInFailure(error, connector: connector.id)
                ))
            case nil:
                guard store.authenticatingConnectorID == connector.id else { throw StudioToolError.failed("the sign-in was cancelled") }
                return try output(ConnectorConnectResult(
                    connector: connector.id, status: .waitingForPerson,
                    message: "The sign-in page is open. The person finishes there. Check connector_list for the result."
                ))
            }
        },
        StudioTool(StudioCapabilityDescriptor(
            id: .connectorConfigure, cliVerb: "connector", cliSubverb: "configure", category: "connectors",
            summary: "Save the public OAuth settings of a service the person added; a built-in service has none. Omitted fields keep their value and an empty value clears one",
            mutatesDisk: true,
            inputProperties: [
                "connector": ToolInput.text("ID of a service the person added, from connector_list"),
                "client_id": ToolInput.text("Public OAuth client ID, never a secret"),
                "authorize_url": ToolInput.text("HTTPS authorize endpoint"),
                "token_url": ToolInput.text("HTTPS token endpoint"),
                "scopes": ToolInput.text("Space-separated scopes")
            ],
            requiredInputs: ["connector"]
        )) { context in
            let store = context.store
            let arguments = context.arguments
            let connector = try connector(context)
            let fields = ["client_id", "authorize_url", "token_url", "scopes"]
            if arguments["client_secret"] != nil {
                throw StudioToolError.invalidArgument(name: "client_secret", reason: "secrets are not accepted; sign-in uses PKCE")
            }
            if let refusal = builtInRefusal(connector) { throw StudioToolError.failed(refusal) }
            guard fields.contains(where: { arguments[$0] != nil }) else {
                throw StudioToolError.missingArgument(fields.joined(separator: ", "))
            }
            for name in fields {
                guard let value = arguments.text(name) else { continue }
                if FerroWebConnectorsKit.SecretRedactor.looksLikeSecret(value) {
                    throw StudioToolError.invalidArgument(name: name, reason: "this looks like a secret, which can't be saved here")
                }
                if name.hasSuffix("_url") { try requireCleanURL(name, value, schemes: ["https"]) }
            }
            func merged(_ name: String, _ current: String?) -> String? {
                arguments[name] == nil ? current : arguments.text(name)
            }
            let current = store.connectorConfigs[connector.id]
            let config = ConnectorOAuthConfig(
                clientId: merged("client_id", current?.clientId),
                authorizeURL: merged("authorize_url", current?.authorizeURL),
                tokenURL: merged("token_url", current?.tokenURL),
                scopes: merged("scopes", current?.scopes)
            )
            store.configureConnector(id: connector.id, config: config)
            try requireSaved(store, \.connectorConfigs, store.connectorConfigs)
            return [
                "connector": .string(connector.id), "has_client_id": .bool(config.clientId != nil),
                "authorize_url": .text(config.authorizeURL.map { ToolLogRedactor.redact(text: $0) }),
                "token_url": .text(config.tokenURL.map { ToolLogRedactor.redact(text: $0) }), "scopes": .text(config.scopes)
            ]
        },
        StudioTool(StudioCapabilityDescriptor(
            id: .connectorDisconnect, cliVerb: "connector", cliSubverb: "disconnect", category: "connectors",
            summary: "Sign out of a connector, or of one of its accounts: delete the saved sign-in on this Mac and ask the service to end the session. Each account's outcome says whether the service was told",
            mutatesDisk: true,
            inputProperties: [
                "connector": connectorInput,
                "account": ToolInput.text("One account from connector_list (default: all accounts)")
            ],
            requiredInputs: ["connector"], requiresConfirmation: true
        )) { context in
            let store = context.store
            let connector = try connector(context)
            let linked = store.webConnectorRegistry.loadAccounts().filter { $0.providerID == connector.id }
            let secretAccount = "connector.\(connector.id)"
            let signOuts: [ConnectorSignOut]
            if let account = context.arguments.text("account") {
                guard linked.contains(where: { $0.accountHandleID == account }) else {
                    throw StudioToolError.notFound(kind: "account", id: account)
                }
                signOuts = [await store.signOut(ofAccount: account, providerID: connector.id)]
            } else {
                guard !linked.isEmpty || store.secretStore.hasSecret(account: secretAccount) else {
                    throw StudioToolError.failed("Ferro Designer holds no sign-in for \(connector.id)")
                }
                signOuts = await store.signOut(ofConnector: connector.id)
                guard !store.secretStore.hasSecret(account: secretAccount) else {
                    throw StudioToolError.failed("the saved token for \(connector.id) could not be deleted")
                }
            }
            let left = Set(store.webConnectorRegistry.loadAccounts().map(\.accountHandleID))
            guard left.isDisjoint(with: signOuts.map(\.account)),
                  !signOuts.contains(where: { $0.outcome == .accountRecordNotRemoved }) else {
                throw StudioToolError.failed("\(connector.id) could not be disconnected")
            }
            return try output(ConnectorDisconnectResult(connector: connector.id, name: connector.name, accounts: signOuts))
        },
        StudioTool(StudioCapabilityDescriptor(
            id: .connectorRemoveCustom, cliVerb: "connector", cliSubverb: "remove-custom", category: "connectors",
            summary: "Remove a custom connector with its accounts and saved tokens", mutatesDisk: true,
            inputProperties: ["connector": connectorInput],
            requiredInputs: ["connector"], requiresConfirmation: true
        )) { context in
            let store = context.store
            let connector = try connector(context)
            guard connector.sourceLayer == "user_custom" else {
                throw StudioToolError.failed("\(connector.id) is built in; only custom connectors can be removed")
            }
            store.removeCustomConnectorService(id: connector.id)
            guard store.webConnectorRegistry.providerSpec(for: connector.id)?.sourceLayer != .userCustom else {
                throw StudioToolError.failed("\(connector.id) could not be removed: \(store.lastConnectorStatus)")
            }
            return ["connector": .string(connector.id), "removed": true]
        },
        StudioTool(StudioCapabilityDescriptor(
            id: .connectorAccountSetDefault, cliVerb: "connector", cliSubverb: "set-default-account", category: "connectors",
            summary: "Choose the default account of a connector", mutatesDisk: true,
            inputProperties: ["account": ToolInput.text("Account from connector_list")],
            requiredInputs: ["account"]
        )) { context in
            let store = context.store
            let handle = try context.arguments.requiredText("account")
            guard store.webConnectorRegistry.loadAccounts().contains(where: { $0.accountHandleID == handle }) else {
                throw StudioToolError.notFound(kind: "account", id: handle)
            }
            store.setDefaultConnectorAccount(handleID: handle)
            guard let account = store.webConnectorRegistry.loadAccounts().first(where: { $0.accountHandleID == handle }), account.isDefault else {
                throw StudioToolError.failed("the default account could not be changed: \(store.lastConnectorStatus)")
            }
            return ["connector": .string(account.providerID), "account": .string(handle), "label": .string(account.label)]
        }
    ]

    @MainActor
    static func connector(_ context: StudioToolContext) throws -> ConnectorRecord {
        let id = try context.arguments.requiredText("connector")
        let store = context.store
        if !store.connectors.contains(where: { $0.id == id }) { store.refreshConnectorsAndStorage() }
        guard let found = store.connectors.first(where: { $0.id == id }) else {
            throw StudioToolError.notFound(kind: "connector", id: id)
        }
        return found
    }

    /// The failure code of a service the person added that has no OAuth client ID yet.
    static let needsClientID = "needs_client_id"

    /// A named result as tool output. A failed sign-in is an error for the caller, and keeps its fields.
    static func output<Result: Encodable>(_ result: Result) throws -> StudioToolOutput {
        guard case .object(var fields) = try ToolValue(encoding: result) else {
            throw StudioToolError.failed("the result could not be written")
        }
        if let connect = result as? ConnectorConnectResult, connect.status == .failed {
            fields["ok"] = false
            fields["error"] = .string(connect.message)
        }
        return StudioToolOutput(fields)
    }

    /// Why a sign-in did not finish, in the tool's words. It never names a client ID for a built-in service.
    static func signInFailure(_ error: ConnectorError, connector: String) -> ConnectorSignInFailure {
        switch error {
        case .signInFailed(let code, let message):
            return ConnectorSignInFailure(code: code, message: ToolLogRedactor.redact(text: message))
        case .missingClientConfiguration:
            return ConnectorSignInFailure(
                code: needsClientID,
                message: "\(connector) needs its OAuth client ID and HTTPS endpoints; set them with connector_configure first"
            )
        case .policyDenied(let message):
            return ConnectorSignInFailure(code: "connector_network_off", message: message)
        case .authFailed(let message), .pkceFailed(let message), .importFailed(let message):
            return ConnectorSignInFailure(code: "sign_in_failed", message: ToolLogRedactor.redact(text: message))
        }
    }

    /// Why `connector` takes no OAuth settings, or nil for a service the person added.
    static func builtInRefusal(_ connector: ConnectorRecord) -> String? {
        guard !["user_custom", "project_override"].contains(connector.sourceLayer) else { return nil }
        if connector.blockedByPolicy { return "\(connector.id) is locked by your organization" }
        switch connector.signIn {
        case .oneClick: return "\(connector.id) signs in with one click; use connector_connect"
        case .accessKey: return "\(connector.id) uses access keys; it has no OAuth settings"
        case .commandLine: return "\(connector.id) signs in through its command line tool; it has no OAuth settings"
        case .notOffered: return "\(connector.id) has no sign-in from Ferro Designer, so it has no OAuth settings"
        }
    }

    /// Settings are plain text on disk, so a URL that carries credentials is refused.
    static func requireCleanURL(_ name: String, _ value: String, schemes: Set<String>) throws {
        guard let parts = URLComponents(string: value), let scheme = parts.scheme?.lowercased(), schemes.contains(scheme),
              parts.host?.isEmpty == false else {
            throw StudioToolError.invalidArgument(name: name, reason: "expected a full \(schemes.sorted().joined(separator: " or ")) URL")
        }
        guard parts.user == nil, parts.password == nil, parts.query == nil else {
            throw StudioToolError.invalidArgument(name: name, reason: "leave out user names, passwords and query strings")
        }
    }
}

// MARK: - Storage

private extension StudioTools {
    static let providerInput = ToolInput.text("Storage provider ID from storage_list_providers")

    static let storage: [StudioTool] = [
        StudioTool(StudioCapabilityDescriptor(
            id: .storageListProviders, cliVerb: "storage", cliSubverb: "list", category: "storage",
            summary: "List storage providers, their settings and the syncs waiting for a retry", mutatesDisk: false
        )) { context in
            let store = context.store
            store.refreshConnectorsAndStorage()
            return [
                "providers": .array(store.storageProviders.map { provider in
                    let config = store.storageConfigs[provider.id]
                    return [
                        "id": .string(provider.id), "name": .string(provider.name), "status": .string(provider.status),
                        "is_ready": .bool(provider.isConnected), "requires_network": .bool(provider.requiresNetwork),
                        "endpoint_url": .text(config?.endpointURL.map { ToolLogRedactor.redact(text: $0) }),
                        "folder": .text(config?.localFolderPath)
                    ]
                }),
                "queued_retries": queue(store.deadLetterQueue),
                "sync_allowed": .bool(context.allowances.storageSync)
            ]
        },
        StudioTool(StudioCapabilityDescriptor(
            id: .storageConfigure, cliVerb: "storage", cliSubverb: "configure", category: "storage",
            summary: "Set where a storage provider syncs; omitted fields keep their value and an empty value clears one",
            mutatesDisk: true,
            inputProperties: [
                "provider": providerInput,
                "folder": ToolInput.text("Absolute path of an existing folder, for the folder provider"),
                "endpoint_url": ToolInput.text("Endpoint for nextcloud-webdav or s3-compatible, without credentials")
            ],
            requiredInputs: ["provider"]
        )) { context in
            let store = context.store
            let arguments = context.arguments
            let provider = try storageProvider(context, id: arguments.requiredText("provider"))
            var config = store.storageConfigs[provider.id] ?? StorageProviderConfig()
            // Only the settings that the provider's sync reads can be set.
            let offered = StorageProviderCatalog.kind(id: provider.id)
                .map { StorageProviderCatalog.settings(for: $0, config: config) } ?? []
            guard !offered.isEmpty else { throw StudioToolError.failed("\(provider.id) needs no settings") }
            let given = StorageProviderSetting.allCases.filter { arguments[$0.rawValue] != nil }
            guard !given.isEmpty else {
                throw StudioToolError.missingArgument(offered.map(\.rawValue).joined(separator: " or "))
            }
            for setting in given where !offered.contains(setting) {
                throw StudioToolError.invalidArgument(name: setting.rawValue, reason: "\(provider.id) does not use it")
            }
            if given.contains(.folder) {
                let path = arguments.text("folder").map { NSString(string: $0).expandingTildeInPath }
                var isDirectory: ObjCBool = false
                if let path, !path.hasPrefix("/") || !FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) || !isDirectory.boolValue {
                    throw StudioToolError.invalidArgument(name: "folder", reason: "expected the absolute path of an existing folder")
                }
                config.localFolderPath = path
            }
            if given.contains(.endpoint) {
                let endpoint = arguments.text("endpoint_url")
                if let endpoint { try requireCleanURL("endpoint_url", endpoint, schemes: ["https", "http"]) }
                config.endpointURL = endpoint
            }
            store.configureStorageProvider(id: provider.id, config: config)
            try requireSaved(store, \.storageConfigs, store.storageConfigs)
            let status = store.storageProviders.first { $0.id == provider.id }?.status
            return ["provider": .string(provider.id), "status": .text(status)]
        },
        StudioTool(StudioCapabilityDescriptor(
            id: .storageSync, cliVerb: "storage-sync", category: "storage",
            summary: "Copy a design system to a storage provider", mutatesDisk: true,
            inputProperties: [
                "system": ToolInput.system,
                "provider": ToolInput.text("Provider ID from storage_list_providers, or all for every ready one (default: local-vault)")
            ],
            policyGate: .storageSync
        )) { context in
            let store = context.store
            let system = try context.designSystem()
            let requested = context.arguments.text("provider") ?? "local-vault"
            store.refreshConnectorsAndStorage()
            let targets: [StorageProviderRecord]
            if requested == "all" {
                targets = store.storageProviders.filter(\.isConnected)
            } else {
                let provider = try storageProvider(context, id: requested)
                guard provider.isConnected else {
                    throw StudioToolError.failed("\(provider.id) is not set up; use storage_configure first")
                }
                targets = [provider]
            }
            if targets.contains(where: { $0.id != "local-vault" }), !context.allowances.storageSync {
                throw StudioToolError.failed("storage sync is off; the person can turn it on in Settings > CLI/MCP")
            }
            var outcomes: [StorageSyncOutcome] = []
            for target in targets {
                outcomes.append(await store.syncStorage(system: system, providerID: target.id, policy: context.effectivePolicy))
            }
            let failed = outcomes.filter { !$0.succeeded }
            var output: StudioToolOutput = [
                "ok": .bool(failed.isEmpty),
                "system": .string(system.id),
                "results": .array(outcomes.map {
                    ["provider": .string($0.providerID), "synced": .bool($0.succeeded), "message": .string(ToolLogRedactor.redact(text: $0.message))]
                })
            ]
            if !failed.isEmpty {
                output.fields["error"] = .string("sync failed for \(failed.map(\.providerID).joined(separator: ", ")); queued for storage_dlq_retry")
            }
            return output
        },
        StudioTool(StudioCapabilityDescriptor(
            id: .storageDlqRetry, cliVerb: "storage", cliSubverb: "retry", category: "storage",
            summary: "Retry the storage syncs that failed", mutatesDisk: true, policyGate: .storageSync
        )) { context in
            let store = context.store
            guard !store.deadLetterQueue.isEmpty else { throw StudioToolError.failed("no failed syncs are waiting") }
            guard context.allowances.storageSync || store.deadLetterQueue.allSatisfy({ $0.providerId == "local-vault" }) else {
                throw StudioToolError.failed("storage sync is off; the person can turn it on in Settings > CLI/MCP")
            }
            let succeeded = await store.retryDeadLettersAsync(policy: context.effectivePolicy)
            var output: StudioToolOutput = [
                "ok": .bool(succeeded > 0), "succeeded": .int(succeeded), "remaining": queue(store.deadLetterQueue)
            ]
            if succeeded == 0 { output.fields["error"] = "every retry failed again" }
            return output
        }
    ]

    @MainActor
    static func storageProvider(_ context: StudioToolContext, id: String) throws -> StorageProviderRecord {
        guard let found = context.store.storageProviders.first(where: { $0.id == id }) else {
            throw StudioToolError.notFound(kind: "storage provider", id: id)
        }
        return found
    }

    static func queue(_ items: [DeadLetterRecord]) -> ToolValue {
        .array(items.map {
            [
                "provider": .string($0.providerId), "system": .text($0.designSystemId), "attempts": .int($0.attemptCount),
                "error": .string(ToolLogRedactor.redact(text: $0.lastError ?? $0.reason))
            ]
        })
    }
}
