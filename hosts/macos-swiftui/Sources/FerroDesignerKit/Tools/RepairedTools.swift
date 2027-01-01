import Foundation

/// Store-backed replacements for tools whose disk-only version was incomplete,
/// plus the wizard and staged-patch tools that go with them.
public enum RepairedTools: StudioToolModule {
    public static let tools: [StudioTool] = [
        getDesignSystem, upsertComponent, cutRelease, generateAsset, askAssistant,
        startWizard, getWizard, stepWizard, setWizardControl, goBackInWizard, applyWizard,
        listPatches, dismissPatch, applyPatch, openPatchPR
    ]

    // MARK: Design system

    private static let getDesignSystem = StudioTool(StudioCapabilityDescriptor(
        id: .dsGet, cliVerb: "ds-inspect", category: "design_system",
        summary: "Read a design system: tokens, type styles, components, guardrails and other rules, with counts and lock. Pass sections to keep the result small",
        mutatesDisk: false,
        inputProperties: [
            "system": ToolInput.system,
            "project": ToolInput.text("Resolve this project's bound system. An explicit system must agree."),
            "sections": ToolInput.list("Only these fields: \(DesignSystemField.names)")
        ]
    )) { context in
        let system = try context.arguments.text("project") == nil
            ? context.designSystem() : context.boundSystem(for: context.project())
        let fields = try (context.arguments.textList("sections") ?? DesignSystemField.allCases.map(\.rawValue)).map { name in
            guard let field = DesignSystemField(rawValue: name) else {
                throw StudioToolError.invalidArgument(name: "sections", reason: "'\(name)' is not one of \(DesignSystemField.names)")
            }
            return field
        }
        let encoded = try ToolValue(encoding: system)
        var content: [String: ToolValue] = [:]
        for field in fields { content[field.rawValue] = encoded[field.rawValue] ?? .null }
        return [
            "id": .string(system.id),
            "name": .string(system.name),
            "version": .string(system.version),
            "default_theme": .string(system.defaultTheme),
            "lock_sha256": .string(system.computeLockSha256()),
            "principles_count": .int(system.principles.count),
            "tokens_count": .int(system.tokens.count),
            "light_overrides_count": .int(system.lightTokenOverrides.count),
            "type_scale_count": .int(system.typeScale.count),
            "components_count": .int(system.components.count),
            "component_names": .strings(system.components.map(\.name)),
            "assets_count": .int(system.assets.count),
            "design_system": .object(content)
        ]
    }

    private static let upsertComponent = StudioTool(StudioCapabilityDescriptor(
        id: .dsUpsertComponent, cliVerb: "ds", cliSubverb: "upsert-component", category: "design_system",
        summary: "Create a component, or change only the given fields of an existing one. With markup and styles the component can be shown and placed in a page", mutatesDisk: true,
        inputProperties: [
            "system": ToolInput.system,
            "name": ToolInput.text("Component name"),
            "tier": ToolInput.text("atom, molecule, organism, template or page"),
            "role": ToolInput.text("Accessibility role contract"),
            "states": ToolInput.list("Interaction states, for example default, hover, focus, disabled"),
            "group": ToolInput.text("Group shown in the component list"),
            "summary": ToolInput.text("What the component is for"),
            "collapse_px": ToolInput.integer("Width in px at which it collapses"),
            "ferro_ui_control_id": ToolInput.text("Matching Ferro UI control ID"),
            "markup": ToolInput.text("HTML with one root element whose class is fd-<name in kebab-case>, for example fd-pricing-card. Write {{name}} where a property goes. No scripts, event handlers or style attributes"),
            "styles": ToolInput.text("CSS. Every selector starts with the root class, for example .fd-pricing-card or .fd-pricing-card__title. Take every colour from the system's custom properties, for example var(--color-accent)"),
            "properties": ToolInput.list("The properties the markup uses, each as {\"name\": \"title\", \"example\": \"Team\"}", items: "object")
        ],
        requiredInputs: ["name"]
    )) { context in
        let store = context.store
        let arguments = context.arguments
        let name = try arguments.requiredText("name")
        var system = try context.designSystem()
        let index = system.components.firstIndex { $0.name.lowercased() == name.lowercased() }
        var spec = index.map { system.components[$0] } ?? ComponentSpec(
            name: name, tierLabel: "molecule", states: ["default", "hover", "focus", "disabled"], collapsePx: 320, roleContract: name.lowercased()
        )
        if let tier = try arguments.choice("tier", ComponentTier.self) { spec.tierLabel = tier.rawValue }
        if let role = arguments.text("role") { spec.roleContract = role }
        if let states = arguments.textList("states") { spec.states = states }
        if let group = arguments.text("group") { spec.group = group }
        if let summary = arguments.text("summary") { spec.summary = summary }
        if let width = try arguments.int("collapse_px", in: 0...10_000) { spec.collapsePx = width }
        if let control = arguments.text("ferro_ui_control_id") { spec.ferroUIControlId = control }

        let markup = arguments.text("markup")
        let styles = arguments.text("styles")
        let properties = try arguments.decode("properties", as: [ComponentProperty].self)
        if markup != nil || styles != nil || properties != nil {
            var definition = spec.definition ?? ComponentDefinition(markup: "")
            if let markup { definition.markup = markup }
            if let styles { definition.styles = styles }
            if let properties { definition.properties = properties }
            let problems = ComponentDefinitionCheck(rootClass: spec.rootClass, designSystem: system).problems(in: definition)
            guard problems.isEmpty else {
                throw StudioToolError.failed(
                    (["\(spec.name) was not saved. Fix these and call again:"] + problems.map { "- \($0.message)" }).joined(separator: "\n"))
            }
            spec.definition = definition
        }

        if let index { system.components[index] = spec } else { system.components.append(spec) }
        let lock = try store.persistence.saveDesignSystem(system)
        if let position = store.designSystems.firstIndex(where: { $0.id == system.id }) {
            store.designSystems[position] = system
        }
        store.scheduleMultiRepoRippleRecompute()
        store.log("design_system", "\(index == nil ? "Added" : "Updated") component '\(spec.name)' in \(system.name)")
        return [
            "design_system_id": .string(system.id), "component": .string(spec.name), "created": .bool(index == nil),
            "spec": try ToolValue(encoding: spec), "lock_sha256": .string(lock),
            "root_class": .string(spec.rootClass), "preview_html": ToolValue.text(ComponentRendering.html(of: spec))
        ]
    }

    private static let cutRelease = StudioTool(StudioCapabilityDescriptor(
        id: .releaseCut, cliVerb: "release", cliSubverb: "cut", category: "release",
        summary: "Cut a SemVer release: save the version, lock and agent files, sync connected storage and optionally open repository sync PRs",
        mutatesDisk: true,
        inputProperties: [
            "system": ToolInput.system,
            "bump": ToolInput.text("patch (default), minor or major"),
            "sync_repos": ToolInput.flag("Also open a sync PR in each repository of the active project (active system only)")
        ],
        requiresConfirmation: true
    )) { context in
        let store = context.store
        let system = try context.designSystem()
        let bump = try context.arguments.choice("bump", SemVerBump.self) ?? .patch
        let syncRepos = try context.arguments.bool("sync_repos") ?? false
        if store.storageProviders.isEmpty { await store.refreshConnectorsAndStorageAsync() }
        let release: DesignSystemRelease
        switch await store.cutRelease(bump: bump, syncRepos: syncRepos, systemID: system.id) {
        case .success(let cut): release = cut
        case .failure(let error): throw StudioToolError.failed(error.localizedDescription)
        }
        let requested = syncRepos ? (store.activeProject?.repos.map(\.fullName) ?? []) : []
        return [
            "design_system_id": .string(system.id),
            "version": .string(release.version),
            "previous_version": .text(release.previousVersion),
            "lock_sha256": .string(release.lockSha256),
            "changelog": .strings(release.changelogLines),
            "storage": .array(release.storageResults.map {
                ["provider": .string($0.providerId), "ok": .bool($0.succeeded), "message": .string($0.message)]
            }),
            "synced_repos": .strings(release.syncedRepos),
            "failed_repos": .strings(requested.filter { !release.syncedRepos.contains($0) })
        ]
    }

    // MARK: Asset Forge

    private static let generateAsset = StudioTool(StudioCapabilityDescriptor(
        id: .forgeObject3d, cliVerb: "forge", category: "asset_forge",
        summary: "Generate a 2D or 3D asset with a local AI harness, using the active design system and current asset, and save it to Asset Forge history",
        mutatesDisk: true,
        inputProperties: [
            "prompt": ToolInput.text("Object description"),
            "model_id": ToolInput.text("Model ID from router_get (default: the routed model)")
        ],
        requiredInputs: ["prompt"],
        policyGate: .localAssetGeneration
    )) { context in
        let store = context.store
        let prompt = try context.arguments.requiredText("prompt")
        await context.ensureHarnesses()
        let asset = try await store.performForgeAssetGeneration(
            prompt: prompt, recordUndoSnapshot: true, modelID: context.arguments.text("model_id")
        ).value.get()
        guard case .object(let fields) = try ToolValue(encoding: asset) else {
            throw StudioToolError.failed("the generated asset could not be encoded")
        }
        return StudioToolOutput(fields)
    }

    // MARK: Assistant

    private static let askAssistant = StudioTool(StudioCapabilityDescriptor(
        id: .assistantAsk, cliVerb: "assistant", cliSubverb: "ask", category: "assistant",
        summary: "Ask the design assistant: the chosen model answers, or the Router's pick while the choice is auto. It can read the studio but not change it; suggested changes come back as a proposal",
        mutatesDisk: false,
        inputProperties: [
            "prompt": ToolInput.text("Design question or instruction"),
            "system": ToolInput.system,
            "scope": ToolInput.text("Conversation to use: global or project"),
            "project": ToolInput.text("Project ID when scope is project")
        ],
        requiredInputs: ["prompt"]
    )) { context in
        guard context.origin.isExternal else {
            throw StudioToolError.failed("you are the assistant; answer directly")
        }
        let store = context.store
        let prompt = try context.arguments.requiredText("prompt")
        let system = context.arguments.text("system") == nil ? store.activeDesignSystem : try context.designSystem()
        let project = context.arguments.text("project") == nil ? store.activeProject : try context.project()
        let scope = StudioCommandExecutor.resolveConversationScope(
            arguments: context.arguments.flattened, settings: store.persistence.loadSettings()
        )
        await context.ensureHarnesses()
        let specialty = CapabilityDispatchResolver.classify(prompt: prompt, screen: .designSystem).first ?? .uiDesignEye
        let target = store.assistantTargets(for: [specialty]).first ?? store.resolvedDispatchTarget(for: specialty)

        var archive = store.conversationStore.loadArchive(for: scope)
        let threadID = ConversationPersistenceStore.ensureActiveThread(in: &archive, scope: scope).id
        let history = archive.threads.first { $0.id == threadID }?.messages ?? []
        let question = AssistantContext(
            screen: .designSystem,
            executionMode: store.executionMode,
            palette: store.activePalette,
            project: project,
            designSystem: system,
            routes: store.routes,
            routedSpecialty: specialty,
            accessMode: .readOnly,
            conversationHistory: Array(history.suffix(store.assistantConfig.maxHistoryTurns)),
            timeoutSeconds: TimeInterval(store.assistantConfig.timeoutSeconds)
        )
        let reply: AssistantReply
        switch await store.respondUsingTools(
            engine: store.assistantEngine, prompt: prompt, target: target, context: question,
            access: .readOnly(caller: context.origin, isLiveApp: context.isLiveApp)
        ) {
        case .success(let answer): reply = answer
        case .failure(let error): throw StudioToolError.failed(error.errorDescription ?? "the assistant did not answer")
        }

        try save(prompt: prompt, reply: reply, threadID: threadID, scope: scope, in: store)
        return [
            "design_system_id": .text(system?.id),
            "scope": .string(scope.storageKey),
            "thread_id": .string(threadID),
            "prompt": .string(prompt),
            "summary": .string(reply.text),
            "model": .string(reply.modelLabel),
            "proposal": try reply.proposal.map { try ToolValue(encoding: $0) } ?? .null
        ]
    }

    /// Reads the thread again, because it may have grown while the model was answering.
    @MainActor
    private static func save(prompt: String, reply: AssistantReply, threadID: String, scope: ConversationScope, in store: StudioStore) throws {
        var archive = store.conversationStore.loadArchive(for: scope)
        if !archive.threads.contains(where: { $0.id == threadID }) {
            let now = ConversationPersistenceStore.isoTimestamp()
            archive.threads.insert(AssistantThread(
                id: threadID, title: "New conversation", scope: scope, createdAt: now, updatedAt: now, messages: []
            ), at: 0)
            archive.activeThreadID = threadID
        }
        guard let index = archive.threads.firstIndex(where: { $0.id == threadID }) else { return }
        let now = ConversationPersistenceStore.isoTimestamp()
        if archive.threads[index].messages.isEmpty, archive.threads[index].title == "New conversation" {
            archive.threads[index].title = ConversationPersistenceStore.deriveThreadTitle(from: prompt)
        }
        archive.threads[index].messages += [
            AssistantMessage(id: UUID().uuidString, isUser: true, author: "CLI/MCP", modelLabel: "External", text: prompt, timestamp: now),
            AssistantMessage(id: UUID().uuidString, isUser: false, author: "Ferro Assistant", modelLabel: reply.modelLabel, text: reply.text, proposal: reply.proposal, timestamp: now)
        ]
        archive.threads[index].updatedAt = now
        try store.conversationStore.saveArchive(archive, for: scope)
        if scope == store.effectiveConversationScope { store.loadConversationsForEffectiveScope() }
    }

    // MARK: Wizard

    private static let sessionInput = ToolInput.text("Wizard session ID")
    private static let craftDomains = CraftDomain.allCases.map(\.rawValue).joined(separator: ", ")

    private static let startWizard = StudioTool(StudioCapabilityDescriptor(
        id: .wizardStart, cliVerb: "wizard", cliSubverb: "start", category: "wizard",
        summary: "Start a guided wizard and return its first question, options and controls", mutatesDisk: true,
        inputProperties: [
            "flow": ToolInput.text(WizardFlowKind.startable.map(\.rawValue).joined(separator: ", ") + " (default: creativeDirection)"),
            "goal": ToolInput.text("What the person wants"),
            "domain_tag": ToolInput.text("The domain refineCraftDomain changes: " + craftDomains)
        ]
    )) { context in
        let flow = try context.arguments.choice("flow", WizardFlowKind.self) ?? .creativeDirection
        guard WizardFlowKind.startable.contains(flow) else {
            throw StudioToolError.invalidArgument(
                name: "flow", reason: "healing drift has no wizard; use project_heal_drift to stage a repository's fixes"
            )
        }
        if flow == .refineCraftDomain, CraftDomain(tag: context.arguments.text("domain_tag")) == nil {
            throw StudioToolError.invalidArgument(name: "domain_tag", reason: "a refinement changes one domain; give one of \(craftDomains)")
        }
        await context.ensureHarnesses()
        // Not presented: the sheet would cover the approval card for the next step.
        let session = await context.store.startWizard(
            flow: flow, goal: context.arguments.text("goal") ?? flow.title,
            domainTag: context.arguments.text("domain_tag"), present: false
        )
        return describe(session)
    }

    private static let getWizard = StudioTool(StudioCapabilityDescriptor(
        id: .wizardGet, cliVerb: "wizard", cliSubverb: "get", category: "wizard",
        summary: "Read a wizard's current question, options, controls and draft, and list saved sessions", mutatesDisk: false,
        inputProperties: ["session_id": ToolInput.text("Wizard session ID (default: the open or latest session)")]
    )) { context in
        let store = context.store
        let session: WizardSession
        if context.arguments.text("session_id") != nil {
            session = try requestedSession(context)
        } else if let latest = store.activeWizardSession ?? store.wizardSessions.first {
            session = latest
        } else {
            throw StudioToolError.failed("no wizard session exists; start one with wizard_start")
        }
        var output = describe(session)
        output.fields["sessions"] = .array(store.wizardSessions.map {
            ["session_id": .string($0.id), "flow": .string($0.flow.rawValue), "goal": .string($0.initialGoal), "applied": .bool($0.applied), "updated_at": .string($0.updatedAt)]
        })
        return output
    }

    private static let stepWizard = StudioTool(StudioCapabilityDescriptor(
        id: .wizardStep, cliVerb: "wizard", cliSubverb: "step", category: "wizard",
        summary: "Answer the wizard's current question and return the next one", mutatesDisk: true,
        inputProperties: [
            "session_id": sessionInput,
            "option_id": ToolInput.text("Option ID from the current step; separate several with commas"),
            "controls": ToolInput.object("Control values by key, for example {\"radiusPx\":\"8\"}"),
            "freeform_text": ToolInput.text("Extra steering in plain words")
        ],
        requiredInputs: ["session_id"]
    )) { context in
        let session = try requestedSession(context)
        let options = context.arguments.textList("option_id") ?? []
        let offered = stepOptions(session)
        if let unknown = options.first(where: { id in !offered.contains { $0.id == id } }) {
            throw StudioToolError.invalidArgument(name: "option_id", reason: "'\(unknown)' is not one of \(offered.map(\.id).joined(separator: ", "))")
        }
        let controls = try context.arguments.decode("controls", as: [String: ToolValue].self) ?? [:]
        var overrides: [String: String] = [:]
        for (key, value) in controls { overrides[key] = try validated(value.textValue ?? "", for: key, in: session) }
        await context.ensureHarnesses()
        await context.store.advanceWizard(
            selection: WizardStepSelection(selectedOptionIds: options, controlOverrides: overrides, freeformText: context.arguments.text("freeform_text") ?? ""),
            sessionID: session.id
        )
        return describe(try requestedSession(context))
    }

    private static let setWizardControl = StudioTool(StudioCapabilityDescriptor(
        id: .wizardControlSet, cliVerb: "wizard", cliSubverb: "set-control", category: "wizard",
        summary: "Change one control of the wizard's current step and update the draft", mutatesDisk: true,
        inputProperties: [
            "session_id": sessionInput,
            "key": ToolInput.text("Control key from the current step"),
            "value": ToolInput.text("New value")
        ],
        requiredInputs: ["session_id", "key", "value"]
    )) { context in
        let session = try requestedSession(context)
        let key = try context.arguments.requiredText("key")
        let value = try validated(try context.arguments.requiredText("value"), for: key, in: session)
        context.store.updateWizardControl(key: key, value: value, sessionID: session.id)
        return describe(try requestedSession(context))
    }

    private static let goBackInWizard = StudioTool(StudioCapabilityDescriptor(
        id: .wizardBack, cliVerb: "wizard", cliSubverb: "back", category: "wizard",
        summary: "Undo the wizard's last answer and return to that question", mutatesDisk: true,
        inputProperties: ["session_id": sessionInput], requiredInputs: ["session_id"]
    )) { context in
        let session = try requestedSession(context)
        guard !session.decisions.isEmpty else { throw StudioToolError.failed("the wizard is already at its first step") }
        context.store.wizardGoBack(sessionID: session.id)
        return describe(try requestedSession(context))
    }

    private static let applyWizard = StudioTool(StudioCapabilityDescriptor(
        id: .wizardApply, cliVerb: "wizard", cliSubverb: "apply", category: "wizard",
        summary: "Write a wizard's draft to the active design system, with its emblem and new project if it has them", mutatesDisk: true,
        inputProperties: ["session_id": sessionInput], requiredInputs: ["session_id"]
    )) { context in
        try context.store.applyWizard(try requestedSession(context))
        var output = describe(try requestedSession(context))
        output.fields["design_system_id"] = .string(context.store.activeDesignSystemID)
        return output
    }

    @MainActor
    private static func requestedSession(_ context: StudioToolContext) throws -> WizardSession {
        let id = try context.arguments.requiredText("session_id")
        guard let session = context.store.wizardSession(id: id) else {
            throw StudioToolError.notFound(kind: "wizard session", id: id)
        }
        return session
    }

    private static func stepOptions(_ session: WizardSession) -> [WizardVisualOption] {
        (session.currentStep?.blocks ?? []).flatMap { block -> [WizardVisualOption] in
            if case .visualOptions(_, _, _, let options) = block { return options }
            return []
        }
    }

    private static func stepControls(_ session: WizardSession) -> [WizardControlSpec] {
        (session.currentStep?.blocks ?? []).flatMap { block -> [WizardControlSpec] in
            if case .adaptiveControls(_, let controls) = block { return controls }
            return []
        }
    }

    private static func validated(_ value: String, for key: String, in session: WizardSession) throws -> String {
        let controls = stepControls(session)
        guard let control = controls.first(where: { $0.key == key }) else {
            let keys = controls.isEmpty ? "no controls in this step" : controls.map(\.key).joined(separator: ", ")
            throw StudioToolError.invalidArgument(name: "key", reason: "'\(key)' is not one of \(keys)")
        }
        let arguments = StudioToolArguments([key: .string(value)])
        switch control.kind {
        case .slider:
            let low = control.minValue ?? -.greatestFiniteMagnitude
            _ = try arguments.double(key, in: low...max(low, control.maxValue ?? .greatestFiniteMagnitude))
        case .toggle:
            return try arguments.bool(key) == true ? "true" : "false"
        case .segmented:
            guard control.options.isEmpty || control.options.contains(value) else {
                throw StudioToolError.invalidArgument(name: key, reason: "'\(value)' is not one of \(control.options.joined(separator: ", "))")
            }
        case .colorSeed:
            guard value.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil else {
                throw StudioToolError.invalidArgument(name: key, reason: "expected a color like #22d3ee")
            }
        }
        return value
    }

    private static func describe(_ session: WizardSession) -> StudioToolOutput {
        let draft = session.accumulatedDraft
        var step: ToolValue = .null
        if let current = session.currentStep {
            step = [
                "title": .string(current.title),
                "question": .string(current.question),
                "rationale": .string(current.rationale),
                "can_advance": .bool(current.canAdvance),
                "can_apply": .bool(current.canApply),
                "primary_action": .string(current.primaryActionLabel),
                "multi_select": .bool(current.blocks.contains { if case .visualOptions(_, _, true, _) = $0 { return true }; return false }),
                "options": .array(stepOptions(session).map {
                    ["id": .string($0.id), "title": .string($0.title), "subtitle": .string($0.subtitle), "swatches": .strings($0.swatches), "metrics": .strings($0.metrics)]
                }),
                "controls": .array(stepControls(session).map {
                    [
                        "key": .string($0.key), "label": .string($0.label), "kind": .string($0.kind.rawValue),
                        "value": .string(draft.controlValues[$0.key] ?? $0.value), "options": .strings($0.options),
                        "min": $0.minValue.map(ToolValue.number) ?? .null, "max": $0.maxValue.map(ToolValue.number) ?? .null, "unit": .string($0.unit)
                    ]
                })
            ]
        }
        return [
            "session_id": .string(session.id),
            "flow": .string(session.flow.rawValue),
            "goal": .string(session.initialGoal),
            "step_index": .int(session.currentStepIndex),
            "applied": .bool(session.applied),
            "step": step,
            "draft": [
                "control_values": .object(draft.controlValues.mapValues(ToolValue.string)),
                "selected_option_ids": .strings(draft.selectedOptionIds),
                "summary_trail": .strings(draft.summaryTrail),
                "project_name": .text(draft.projectName),
                "repos": .strings(draft.repoFullNames),
                "release_version": .text(draft.releaseVersion),
                "has_emblem": .bool(draft.emblemSVG?.isEmpty == false)
            ]
        ]
    }

    // MARK: Staged patches

    private static let listPatches = StudioTool(StudioCapabilityDescriptor(
        id: .repoPatchList, cliVerb: "repo", cliSubverb: "patches", category: "repos",
        summary: "List staged repository patches with their content", mutatesDisk: false,
        inputProperties: ["repo": ToolInput.text("Only patches for this owner/name")]
    )) { context in
        let repo = context.arguments.text("repo")?.lowercased()
        let patches = context.store.stagedRepoPatches.filter { repo == nil || $0.repoFullName.lowercased() == repo }
        return ["count": .int(patches.count), "patches": try ToolValue(encoding: patches)]
    }

    private static let applyPatch = StudioTool(StudioCapabilityDescriptor(
        id: .repoPatchApply, cliVerb: "repo", cliSubverb: "apply-patch", category: "repos",
        summary: "Apply one staged patch to its file in the local clone. It doesn't commit or push", mutatesDisk: true,
        inputProperties: ["patch_id": ToolInput.text("Patch ID from repo_patch_list")],
        requiredInputs: ["patch_id"], requiresConfirmation: true
    )) { context in
        let id = try context.arguments.requiredText("patch_id")
        let url = try await context.store.applyStagedPatch(id: id).get()
        return ["patch_id": .string(id), "path": .string(url.path), "remaining": .int(context.store.stagedRepoPatches.count)]
    }

    private enum PatchSource: String, CaseIterable { case drift, critique }

    private static let openPatchPR = StudioTool(StudioCapabilityDescriptor(
        id: .repoPatchOpenPR, cliVerb: "repo", cliSubverb: "open-patch-pr", category: "repos",
        summary: "Commit the drift or critique fix for one repository to a branch and open a GitHub pull request", mutatesDisk: true,
        inputProperties: [
            "repo": ToolInput.text("Repository in the active project, as owner/name"),
            "source": ToolInput.text("Patch to send: drift (default) or critique")
        ],
        requiredInputs: ["repo"], requiresConfirmation: true, policyGate: .storageSync
    )) { context in
        let store = context.store
        let repo = try context.linkedRepo()
        let source = try context.arguments.choice("source", PatchSource.self) ?? .drift
        let patch = source == .drift ? store.previewDriftPatch(for: repo.fullName) : store.buildCritiqueFixPatch(for: repo.fullName)
        guard let patch, !patch.fileReplacements.isEmpty else {
            throw StudioToolError.failed("there is no \(source.rawValue) fix to send for \(repo.fullName)")
        }
        let pr = try await store.openPatchPR(patch).get()
        return [
            "repo": .string(repo.fullName), "pr_url": .string(pr.url), "pr_number": .int(pr.number),
            "files": .strings(patch.fileReplacements.keys.sorted())
        ]
    }

    private static let dismissPatch = StudioTool(StudioCapabilityDescriptor(
        id: .repoPatchDismiss, cliVerb: "repo", cliSubverb: "dismiss-patch", category: "repos",
        summary: "Dismiss one staged patch, or all of them", mutatesDisk: true,
        inputProperties: [
            "patch_id": ToolInput.text("Patch ID from repo_patch_list"),
            "all": ToolInput.flag("Dismiss every staged patch. The person must agree first")
        ],
        confirmedFlags: ["all"]
    )) { context in
        let store = context.store
        let before = store.stagedRepoPatches.count
        if let id = context.arguments.text("patch_id") {
            guard store.dismissStagedPatch(id: id) else { throw StudioToolError.notFound(kind: "staged patch", id: id) }
        } else if try context.arguments.bool("all") == true {
            store.dismissAllStagedPatches()
        } else {
            throw StudioToolError.missingArgument("patch_id")
        }
        return ["dismissed": .int(before - store.stagedRepoPatches.count), "remaining": .int(store.stagedRepoPatches.count)]
    }
}

/// Parts of a design system that `ds_get` can return. Raw values are the encoded field names.
private enum DesignSystemField: String, CaseIterable {
    case tagline, overview, atAGlance, themesNotes, voiceGuidelines, principles
    case tokens, lightTokenOverrides, darkTokenOverrides, lightShadowOverrides, highContrastTokenOverrides
    case fontFamilies, typeScale, components, assets, guidelineCards, references, origin
    case surfaceElevation, zIndexLayers, layoutGrid, densityProfile, interactionStates, guardrails
    case iconography, motionRules, motionEffects, motionStudio, dataViz, microcopyRules, exportTargets

    static let names = allCases.map(\.rawValue).joined(separator: ", ")
}
