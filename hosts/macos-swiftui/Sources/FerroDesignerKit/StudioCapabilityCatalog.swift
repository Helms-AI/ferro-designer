import Foundation

// MARK: - Canonical Assistant <-> CLI <-> MCP Capability Catalog

public enum StudioCapabilityID: String, CaseIterable, Codable, Equatable, Sendable {
    // Core & Inspection (15 existing MCP tools)
    case designerStatus = "designer_status"
    case designerTck = "designer_tck"
    case designerContext = "designer_context"
    case designerTools = "designer_tools"
    case designerReadiness = "designer_readiness"
    case designerHandoff = "designer_handoff"
    case designerProduct = "designer_product"
    case dsGet = "ds_get"
    case exportBundle = "export_bundle"
    case routerGet = "router_get"
    case gateAuditWcag = "gate_audit_wcag"
    case projectList = "project_list"
    case storageSync = "storage_sync"
    case connectorConnect = "connector_connect"
    case forgeObject3d = "forge_object_3d"
    case widgetCatalogExport = "widget_catalog_export"
    case repoDesignContext = "repo_design_context"
    case auditRepo = "audit_repo"
    case componentParity = "component_parity"
    case dsAssets = "ds_assets"

    // ProposalAction mutations
    case studioSetPalette = "studio_set_palette"
    case dsUpdateToken = "ds_update_token"
    case dsUpsertComponent = "ds_upsert_component"
    case dsStorybook = "ds_storybook"
    case repoStagePatch = "repo_stage_patch"
    case projectLinkRepos = "project_link_repos"

    // Background Design Ops
    case designCritiqueDiff = "design_critique_diff"
    case designGuardrails = "design_guardrails"
    case designSuggestCopy = "design_suggest_copy"
    case designScaffoldPattern = "design_scaffold_pattern"
    case designExtractRepo = "design_extract_repo"

    // Full Studio Control & Dogfooding Parity
    case dsCreate = "ds_create"
    case dsSelect = "ds_select"
    case projectCreate = "project_create"
    case assistantAsk = "assistant_ask"
    case designerBrief = "designer_brief"
    case designerConsult = "designer_consult"
    case designerConverse = "designer_converse"
    case designerProgress = "designer_progress"
    case designerDelegate = "designer_delegate"
    case designerControl = "designer_control"
    case designerRollout = "designer_rollout"
    case designerRolloutSet = "designer_rollout_set"
    case designerRolloutRecord = "designer_rollout_record"
    case designExtractReferenceDNA = "design_extract_reference_dna"
    case releaseCut = "release_cut"
    case repoHealDrift = "repo_heal_drift"
    case wizardStart = "wizard_start"
    case wizardStep = "wizard_step"
    case wizardApply = "wizard_apply"
    case mcpEvents = "mcp_events"

    // Enhanced Assistant Persistence, Autonomy & Dockable Layout
    case assistantThreads = "assistant_threads"
    case assistantThreadCreate = "assistant_thread_create"
    case assistantThreadSelect = "assistant_thread_select"
    case assistantThreadClear = "assistant_thread_clear"
    case assistantConfigSet = "assistant_config_set"
    case layoutPanelSet = "layout_panel_set"

    // Multi-App Connector Registry & Mobbin Reference Browser
    case connectorList = "connector_list"
    case connectorAddCustom = "connector_add_custom"
    case connectorDiscoverOAuth = "connector_discover_oauth"
    case mobbinSearch = "mobbin_search"

    // Projects
    case projectSelect = "project_select"
    case projectBindDesignSystem = "project_bind_design_system"
    case projectDelete = "project_delete"
    case projectAudit = "project_audit"
    case projectHealDrift = "project_heal_drift"
    case projectSyncDesign = "project_sync_design"
    case projectComponentSource = "project_component_source"
    case projectSyncComponents = "project_sync_components"
    case projectSiteComponents = "project_site_components"
    case repoStatus = "repo_status"
    case repoDiffPreview = "repo_diff_preview"
    case repoClone = "repo_clone"
    case repoUpdate = "repo_update"
    case repoRedetectStack = "repo_redetect_stack"
    case repoUnlink = "repo_unlink"
    case repoRecommendationsList = "repo_recommendations_list"
    case repoRecommendationDismiss = "repo_recommendation_dismiss"
    case dsAdoptFromRepo = "ds_adopt_from_repo"
    case githubAuthStatus = "github_auth_status"
    case githubAccountSwitch = "github_account_switch"
    case githubReposList = "github_repos_list"
    case githubRepoCreate = "github_repo_create"

    // Design System
    case dsList = "ds_list"
    case dsFilesList = "ds_files_list"
    case dsPrinciplesUpdate = "ds_principles_update"
    case dsImportSources = "ds_import_sources"
    case dsImport = "ds_import"
    case dsTokenDelete = "ds_token_delete"
    case dsTonalRampApply = "ds_tonal_ramp_apply"
    case dsThemeTwinsDerive = "ds_theme_twins_derive"
    case dsContrastAudit = "ds_contrast_audit"
    case dsContrastAutofix = "ds_contrast_autofix"
    case dsTypeStyleUpsert = "ds_type_style_upsert"
    case dsTypeStyleDelete = "ds_type_style_delete"
    case dsDensitySet = "ds_density_set"
    case dsLayoutGridSet = "ds_layout_grid_set"
    case dsZLayersSet = "ds_z_layers_set"
    case dsInteractionStatesSet = "ds_interaction_states_set"
    case dsGuardrailsSet = "ds_guardrails_set"
    case dsMotionSet = "ds_motion_set"
    case dsMicrocopyRulesSet = "ds_microcopy_rules_set"
    case dsIconographySet = "ds_iconography_set"
    case dsDatavizSet = "ds_dataviz_set"
    case dsDatavizRegenerate = "ds_dataviz_regenerate"
    case dsComponentDelete = "ds_component_delete"
    case componentScaffold = "component_scaffold"
    case patternList = "pattern_list"
    case patternWrite = "pattern_write"
    case dsAssetAdd = "ds_asset_add"
    case dsReferenceAttach = "ds_reference_attach"
    case dsReferenceRemove = "ds_reference_remove"
    case dsDirectionsExplore = "ds_directions_explore"
    case dsDirectionsApply = "ds_directions_apply"
    case designMdLibrary = "design_md_library"
    case designMdPlan = "design_md_plan"
    case designMdApply = "design_md_apply"
    case dsUpstreamCheck = "ds_upstream_check"
    case dsUpstreamApply = "ds_upstream_apply"
    case releasePreview = "release_preview"
    case releaseHistory = "release_history"
    case dsVisualRegression = "ds_visual_regression"

    // App Designer
    case appSourceSelect = "app_source_select"
    case appPreviewStart = "app_preview_start"
    case appPreviewStop = "app_preview_stop"
    case appPreviewStatus = "app_preview_status"
    case appRunSettingSet = "app_run_setting_set"
    case appViewportSet = "app_viewport_set"
    case appPreviewOptionsSet = "app_preview_options_set"
    case appSnapshot = "app_snapshot"
    case appDomProbe = "app_dom_probe"
    case appCritiqueRun = "app_critique_run"
    case appCritiqueFix = "app_critique_fix"
    case appInspectElement = "app_inspect_element"
    case appCssOverride = "app_css_override"
    case appInspectorSet = "app_inspector_set"
    case appDesignPreviewSet = "app_design_preview_set"
    case appComponentPlace = "app_component_place"
    case appComponentRemove = "app_component_remove"
    case appComponentPlacements = "app_component_placements"
    case appComponentFromElement = "app_component_from_element"
    case appSiteComponents = "app_site_components"
    case designerReview = "designer_review"
    case appCapture = "app_capture"
    case appInteract = "app_interact"
    case appDiagnostics = "app_diagnostics"
    case appAccessibility = "app_accessibility"
    case repoBrief = "repo_brief"
    case siteCreate = "site_create"

    // Asset Forge
    case forgeAssetList = "forge_asset_list"
    case forgeAssetGet = "forge_asset_get"
    case forgeAssetSelect = "forge_asset_select"
    case forgeViewportSet = "forge_viewport_set"
    case forgeTuningSet = "forge_tuning_set"
    case forgeAssetRefine = "forge_asset_refine"
    case forgeRefinementsList = "forge_refinements_list"
    case forgeStatus = "forge_status"
    case forgeCancel = "forge_cancel"
    case forgeAssetAttach = "forge_asset_attach"
    case forgeAssetExportRepo = "forge_asset_export_repo"
    case forgeAssetExport = "forge_asset_export"
    case forgeAssetCompare = "forge_asset_compare"
    case forgeImageGenerate = "forge_image_generate"
    case forgeImageModels = "forge_image_models"
    case brandGet = "brand_get"
    case designerExplore = "designer_explore"
    case designerBoard = "designer_board"
    case brandUpdate = "brand_update"
    case brandMarkSave = "brand_mark_save"
    case brandMarkDelete = "brand_mark_delete"
    case brandCharacterSave = "brand_character_save"
    case brandCharacterDelete = "brand_character_delete"
    case brandBoard = "brand_board"
    case brandExport = "brand_export"
    case knowledgeSearch = "knowledge_search"
    case knowledgeSave = "knowledge_save"
    case knowledgeDelete = "knowledge_delete"
    case trialSuggest = "trial_suggest"
    case trialSave = "trial_save"
    case trialList = "trial_list"
    case trialDelete = "trial_delete"

    // Rest of the studio
    case studioStateGet = "studio_state_get"
    case studioNavigate = "studio_navigate"
    case studioUndo = "studio_undo"
    case studioRedo = "studio_redo"
    case modelSelect = "model_select"
    case routerSetOverride = "router_set_override"
    case routerSetMode = "router_set_mode"
    case assistantThreadDelete = "assistant_thread_delete"
    case assistantScopeSet = "assistant_scope_set"
    case wizardGet = "wizard_get"
    case wizardBack = "wizard_back"
    case wizardControlSet = "wizard_control_set"
    case repoPatchList = "repo_patch_list"
    case repoPatchDismiss = "repo_patch_dismiss"
    case repoPatchApply = "repo_patch_apply"
    case repoPatchOpenPR = "repo_patch_open_pr"
    case connectorConfigure = "connector_configure"
    case connectorDisconnect = "connector_disconnect"
    case connectorRemoveCustom = "connector_remove_custom"
    case connectorAccountSetDefault = "connector_account_set_default"
    case storageListProviders = "storage_list_providers"
    case storageConfigure = "storage_configure"
    case storageDlqRetry = "storage_dlq_retry"
}

public extension ProposalAction {
    /// Exhaustive mapping with zero `default:` so new ProposalAction cases require CLI/MCP parity at compile time.
    var capabilityID: StudioCapabilityID {
        switch self {
        case .setPalette: return .studioSetPalette
        case .updateToken: return .dsUpdateToken
        case .upsertComponent: return .dsUpsertComponent
        case .triggerAssetForge: return .forgeObject3d
        case .runAdherenceScan: return .auditRepo
        case .stageRepoPatch: return .repoStagePatch
        case .linkRecommendedRepos: return .projectLinkRepos
        }
    }
}

public struct StudioCapabilityDescriptor: Identifiable, Codable, Equatable, Sendable {
    public let id: StudioCapabilityID
    public let cliVerb: String
    public let cliSubverb: String?
    public let mcpToolName: String
    public let category: String
    public let summary: String
    public let mutatesDisk: Bool
    public let inputProperties: [String: [String: String]]
    public let requiredInputs: [String]
    /// Destructive or outward-facing: a person must agree before it runs.
    public let requiresConfirmation: Bool
    /// True-or-false inputs that make one call destructive, such as `all` on a tool that removes
    /// one item or every item. A call that sets one of them needs the person's agreement too.
    public let confirmedFlags: [String]
    /// Works on state that exists only inside the open app.
    public let requiresRunningApp: Bool
    public let policyGate: StudioToolPolicyGate

    public init(
        id: StudioCapabilityID,
        cliVerb: String,
        cliSubverb: String? = nil,
        mcpToolName: String? = nil,
        category: String,
        summary: String,
        mutatesDisk: Bool,
        inputProperties: [String: [String: String]] = [:],
        requiredInputs: [String] = [],
        requiresConfirmation: Bool = false,
        confirmedFlags: [String] = [],
        requiresRunningApp: Bool = false,
        policyGate: StudioToolPolicyGate = .none
    ) {
        self.id = id
        self.cliVerb = cliVerb
        self.cliSubverb = cliSubverb
        self.mcpToolName = mcpToolName ?? id.rawValue
        self.category = category
        self.summary = summary
        self.mutatesDisk = mutatesDisk
        self.inputProperties = inputProperties
        self.requiredInputs = requiredInputs
        self.requiresConfirmation = requiresConfirmation
        self.confirmedFlags = confirmedFlags
        self.requiresRunningApp = requiresRunningApp
        self.policyGate = policyGate
    }

    /// True when a call with these arguments needs a confirmation: every call of a tool that
    /// requires one, and a call that sets one of `confirmedFlags`.
    public func needsConfirmation(for arguments: StudioToolArguments) -> Bool {
        requiresConfirmation || confirmedFlags.contains { (try? arguments.bool($0)) == true }
    }

    /// True when some call of this tool can need a confirmation, so callers are offered `confirm`.
    public var canNeedConfirmation: Bool {
        requiresConfirmation || !confirmedFlags.isEmpty
    }

    /// True for a step the assistant never takes on its own, whatever its access mode: one that
    /// needs a confirmation (a deletion, a pull request, a new repository, a release), or one
    /// that sends data to connected storage.
    public func waitsForThePerson(with arguments: StudioToolArguments) -> Bool {
        needsConfirmation(for: arguments) || policyGate == .storageSync
    }
}

/// JSON Schema fragments for tool inputs.
public enum ToolInput {
    public static func text(_ description: String) -> [String: String] { ["type": "string", "description": description] }
    public static func number(_ description: String) -> [String: String] { ["type": "number", "description": description] }
    public static func integer(_ description: String) -> [String: String] { ["type": "integer", "description": description] }
    public static func flag(_ description: String) -> [String: String] { ["type": "boolean", "description": description] }
    public static func object(_ description: String) -> [String: String] { ["type": "object", "description": description] }
    /// `items` is the JSON Schema type of each element: "string" or "object".
    public static func list(_ description: String, items: String = "string") -> [String: String] {
        ["type": "array", "items": items, "description": description]
    }
    public static let system = text("Design system ID (default: the active system)")
    public static let project = text("Project ID (default: the active project)")
    public static let repo = text("Linked repository as owner/name")
}

public enum StudioCapabilityCatalog {
    /// Every tool. A store-backed tool replaces the disk-only entry with the same ID.
    public static let allDescriptors: [StudioCapabilityDescriptor] = {
        let storeBacked = StudioToolRegistry.tools.map(\.descriptor)
        let replaced = Set(storeBacked.map(\.id))
        return diskDescriptors.filter { !replaced.contains($0.id) } + storeBacked
    }()

    private static let diskDescriptors: [StudioCapabilityDescriptor] = [
        // Existing 15 MCP tools
        StudioCapabilityDescriptor(id: .designerStatus, cliVerb: "status", category: "core", summary: "Emit runtime version, 7 contracts, execution modes, and targets", mutatesDisk: false),
        StudioCapabilityDescriptor(id: .designerTck, cliVerb: "tck", category: "core", summary: "Run all 7 zero-vtable contract TCK suites", mutatesDisk: false),
        StudioCapabilityDescriptor(id: .dsGet, cliVerb: "ds-inspect", category: "design_system", summary: "Inspect a persisted design system bundle and SHA-256 lock", mutatesDisk: false, inputProperties: [
            "system": prop("Design system slug ID"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .exportBundle, cliVerb: "ds-export", category: "export", summary: "Compile a design system to ferro-theme (private portable JSON, with an optional style file in style_content), ferro-ui, dtcg-json, dtcg-2025, web-css, llms-txt, design-agent-md, tailwind-v4, react-ts, swiftui, three-3d, html-pdf, or widget-catalog", mutatesDisk: false, inputProperties: [
            "system": prop("Design system slug ID"),
            "target": prop("Export format target"),
            "variant": prop("dark, light, high-contrast, or all for ferro-theme"),
            "base": prop("Matching built-in base for one portable variant"),
            "theme_id": prop("Public theme slug for ferro-theme"),
            "theme_name": prop("Public display name for ferro-theme"),
            "version": prop("Public theme version for ferro-theme"),
            "template": prop("Optional template name (ferro-core)"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .routerGet, cliVerb: "router", category: "router", summary: "List actually detected local AI harnesses alphabetically", mutatesDisk: false),
        StudioCapabilityDescriptor(id: .gateAuditWcag, cliVerb: "gate-audit", category: "audit", summary: "Audit a saved system or the seven built-in palettes for contrast", mutatesDisk: false, inputProperties: [
            "system": prop("Saved design system slug ID"),
            "variant": prop("dark, light or high-contrast"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .projectList, cliVerb: "projects", category: "projects", summary: "List persisted GitHub Projects from projects.json", mutatesDisk: false, inputProperties: [
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .storageSync, cliVerb: "storage-sync", category: "storage", summary: "Sync design system bundle to configured storage provider (requires --allow-storage-sync)", mutatesDisk: false, inputProperties: [
            "system": prop("Design system slug ID"),
            "provider": prop("Storage provider ID (default: local-vault)")
        ]),
        StudioCapabilityDescriptor(id: .connectorConnect, cliVerb: "connector-connect", category: "connectors", summary: "Start PKCE OAuth flow for a connector (requires --allow-connector-network)", mutatesDisk: false, inputProperties: [
            "connector": prop("claude-design, figma, or mobbin")
        ]),
        StudioCapabilityDescriptor(id: .forgeObject3d, cliVerb: "forge", category: "asset_forge", summary: "Generate a live 2D/3D asset using an installed local harness (requires --allow-local-3d-tools)", mutatesDisk: false, inputProperties: [
            "prompt": prop("Object description"),
            "model_id": prop("Optional model ID from router_get")
        ]),
        StudioCapabilityDescriptor(id: .widgetCatalogExport, cliVerb: "widget-catalog", category: "export", summary: "Export constrained token-bound adaptive widget catalog", mutatesDisk: false, inputProperties: [
            "system": prop("Design system slug ID"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .repoDesignContext, cliVerb: "repo", cliSubverb: "context", category: "repos", summary: "Return live bound Design System tokens, component contracts, assets, and adherence violations for a repo", mutatesDisk: false, inputProperties: [
            "repo_path": prop("Local repository checkout path"),
            "repo": prop("GitHub owner/repo full name"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .auditRepo, cliVerb: "audit", category: "audit", summary: "Scan repository against active Design System adherence, guardrail, and microcopy rules", mutatesDisk: false, inputProperties: [
            "repo_path": prop("Local repository checkout path"),
            "system": prop("Design system slug ID"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .componentParity, cliVerb: "repo", cliSubverb: "parity", category: "repos", summary: "Return cross-repo component implementation parity matrix for a project", mutatesDisk: false, inputProperties: [
            "project": prop("Project slug ID"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .dsAssets, cliVerb: "ds", cliSubverb: "assets", category: "design_system", summary: "List bundled assets with absolute paths and categories for a design system", mutatesDisk: false, inputProperties: [
            "system": prop("Design system slug ID"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),

        // ProposalAction mutations
        StudioCapabilityDescriptor(id: .studioSetPalette, cliVerb: "studio", cliSubverb: "palette", category: "studio", summary: "Set the active Studio theme palette and persist settings.json", mutatesDisk: true, inputProperties: [
            "palette": prop("Theme palette ID (ferro, ferro-light, obsidian, paper, cobalt, cobalt-light, high-contrast)"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .dsUpdateToken, cliVerb: "ds", cliSubverb: "set-token", category: "design_system", summary: "Update or create a design system token (dark and/or light override) and persist bundle", mutatesDisk: true, inputProperties: [
            "system": prop("Design system slug ID"),
            "name": prop("Token name (e.g. color.accent)"),
            "dark_value": prop("Dark mode token value"),
            "light_value": prop("Light mode override value"),
            "type": prop("Optional DTCG token type"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .dsUpsertComponent, cliVerb: "ds", cliSubverb: "upsert-component", category: "design_system", summary: "Create or update a component contract inside a design system bundle", mutatesDisk: true, inputProperties: [
            "system": prop("Design system slug ID"),
            "name": prop("Component name"),
            "tier": prop("Component tier (atom, molecule, organism, template, page)"),
            "role": prop("Accessibility role contract"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .repoStagePatch, cliVerb: "repo", cliSubverb: "stage-patch", category: "repos", summary: "Persist a previewable design sync patch to staged-patches.json", mutatesDisk: true, inputProperties: [
            "repo": prop("GitHub owner/repo full name"),
            "relative_path": prop("Repo-relative file path"),
            "summary": prop("Human-readable patch summary"),
            "patch_content": prop("Patch diff or file content"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .projectLinkRepos, cliVerb: "project", cliSubverb: "link-repos", category: "projects", summary: "Link one or more repositories to a persisted project in projects.json", mutatesDisk: true, inputProperties: [
            "project": prop("Project slug ID"),
            "repos": prop("Repository full name(s): JSON array or comma-separated owner/repo list"),
            "local_path": prop("Optional local checkout path when linking an already-cloned repository"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),

        // Background Design Ops
        StudioCapabilityDescriptor(id: .designCritiqueDiff, cliVerb: "design", cliSubverb: "critique-diff", category: "design_ops", summary: "Audit a repo path against active design system, guardrails, and microcopy rules returning summary critique", mutatesDisk: false, inputProperties: [
            "repo_path": prop("Local repository checkout path"),
            "system": prop("Design system slug ID"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .designGuardrails, cliVerb: "design", cliSubverb: "guardrails", category: "design_ops", summary: "Inspect active design system guardrails policy", mutatesDisk: false, inputProperties: [
            "system": prop("Design system slug ID"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .designSuggestCopy, cliVerb: "design", cliSubverb: "lint-copy", category: "design_ops", summary: "Lint UI microcopy text against active design system voice rules", mutatesDisk: false, inputProperties: [
            "text": prop("UI copy string to evaluate"),
            "system": prop("Design system slug ID"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .designScaffoldPattern, cliVerb: "design", cliSubverb: "scaffold-pattern", category: "design_ops", summary: "Preview a stack-aware token-bound page pattern scaffold", mutatesDisk: false, inputProperties: [
            "pattern": prop("Built-in pattern ID"),
            "repo_path": prop("Local repository checkout path"),
            "system": prop("Design system slug ID"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .designExtractRepo, cliVerb: "design", cliSubverb: "extract-repo", category: "design_ops", summary: "Mine OKLCH color clusters, scales, fonts, and components from a local repo", mutatesDisk: false, inputProperties: [
            "repo_path": prop("Local repository checkout path"),
            "repo": prop("Optional repo full name"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),

        // Full Studio Control & Dogfooding Parity
        StudioCapabilityDescriptor(id: .dsCreate, cliVerb: "ds", cliSubverb: "create", category: "design_system", summary: "Create and persist a new .ferro-ds bundle (optionally selecting it)", mutatesDisk: true, inputProperties: [
            "name": prop("Design system name"),
            "template": prop("Optional starter template (blank or ferro-core)"),
            "select": prop("Set true to activate in settings.json"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .dsSelect, cliVerb: "ds", cliSubverb: "select", category: "design_system", summary: "Select the active design system in settings.json for live Studio sync", mutatesDisk: true, inputProperties: [
            "system": prop("Design system slug ID"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .projectCreate, cliVerb: "project", cliSubverb: "create", category: "projects", summary: "Create and persist a new project bound to a design system", mutatesDisk: true, inputProperties: [
            "name": prop("Project name"),
            "system": prop("Bound design system slug ID"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .assistantAsk, cliVerb: "assistant", cliSubverb: "ask", category: "assistant", summary: "Query the routed design assistant with active system context", mutatesDisk: false, inputProperties: [
            "prompt": prop("Design question or instruction"),
            "system": prop("Optional design system slug ID"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .designExtractReferenceDNA, cliVerb: "design", cliSubverb: "extract-dna", category: "design_ops", summary: "Sample real dominant OKLCH palette DNA from a local image file", mutatesDisk: false, inputProperties: [
            "image_path": prop("Path to local PNG/JPEG/WebP image"),
            "system": prop("Optional design system slug ID"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .releaseCut, cliVerb: "release", cliSubverb: "cut", category: "release", summary: "Cut a SemVer release writing lock SHA-256, DTCG 2025.10, llms.txt, and DESIGN_AGENT.md", mutatesDisk: true, inputProperties: [
            "system": prop("Design system slug ID"),
            "bump": prop("SemVer bump: patch, minor, or major"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .repoHealDrift, cliVerb: "repo", cliSubverb: "heal-drift", category: "repos", summary: "Build a targeted adherence/drift fix patch for a linked repo checkout", mutatesDisk: false, inputProperties: [
            "repo_path": prop("Local repository checkout path"),
            "system": prop("Design system slug ID"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .wizardStart, cliVerb: "wizard", cliSubverb: "start", category: "wizard", summary: "Start an adaptive iterative wizard session and persist wizard-sessions.json", mutatesDisk: true, inputProperties: [
            "flow": prop("WizardFlowKind raw value"),
            "goal": prop("Initial goal statement"),
            "domain_tag": prop("Optional domain tag"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .wizardStep, cliVerb: "wizard", cliSubverb: "step", category: "wizard", summary: "Advance an adaptive wizard session by one step and persist wizard-sessions.json", mutatesDisk: true, inputProperties: [
            "session_id": prop("Wizard session ID"),
            "option_id": prop("Optional selected option ID"),
            "freeform_text": prop("Optional freeform steering instruction"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .wizardApply, cliVerb: "wizard", cliSubverb: "apply", category: "wizard", summary: "Commit an adaptive wizard session's accumulated draft to disk", mutatesDisk: true, inputProperties: [
            "session_id": prop("Wizard session ID"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .mcpEvents, cliVerb: "mcp-events", category: "audit", summary: "Read recent live conversational MCP and CLI traffic events", mutatesDisk: false, inputProperties: [
            "limit": prop("Maximum recent events to return (default: 60)"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .assistantThreads, cliVerb: "assistant-threads", category: "assistant", summary: "List persisted assistant conversation threads for a project or global scope", mutatesDisk: false, inputProperties: [
            "scope": prop("Optional scope: global or project (defaults to active project or global)"),
            "project": prop("Optional project ID when scope is project"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .assistantThreadCreate, cliVerb: "assistant-thread-create", category: "assistant", summary: "Create and activate a new persisted assistant conversation thread", mutatesDisk: true, inputProperties: [
            "title": prop("Optional thread title"),
            "scope": prop("Optional scope: global or project"),
            "project": prop("Optional project ID when scope is project"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .assistantThreadSelect, cliVerb: "assistant-thread-select", category: "assistant", summary: "Select an existing persisted assistant thread by ID", mutatesDisk: true, inputProperties: [
            "thread_id": prop("Thread ID to activate"),
            "scope": prop("Optional scope: global or project"),
            "project": prop("Optional project ID when scope is project"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .assistantThreadClear, cliVerb: "assistant-thread-clear", category: "assistant", summary: "Delete every message of the active or specified assistant conversation", mutatesDisk: true, inputProperties: [
            "thread_id": prop("Optional thread ID (defaults to active thread)"),
            "scope": prop("Optional scope: global or project"),
            "project": prop("Optional project ID when scope is project"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ], requiresConfirmation: true),
        StudioCapabilityDescriptor(id: .assistantConfigSet, cliVerb: "assistant-config-set", category: "assistant", summary: "Update assistant execution access mode (unrestricted, workspace, read_only) and runtime settings", mutatesDisk: true, inputProperties: [
            "access_mode": prop("unrestricted, workspace, or read_only"),
            "auto_apply": prop("true or false"),
            "inherit_cwd": prop("true or false"),
            "timeout_seconds": prop("Harness timeout in seconds (30..600)"),
            "max_history_turns": prop("Recent turns passed to harnesses (0..40)"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .layoutPanelSet, cliVerb: "layout-panel-set", category: "layout", summary: "Configure assistant dock edge, pin state, and persisted splitter panel sizes", mutatesDisk: true, inputProperties: [
            "assistant_dock_edge": prop("bottom, left, or right"),
            "assistant_pinned": prop("true or false"),
            "assistant_bottom_height": prop("Bottom dock height in px (150..560)"),
            "assistant_side_width": prop("Left/right dock width in px (280..620)"),
            "mcp_stream_pinned": prop("true or false"),
            "mcp_stream_width": prop("MCP stream rail width in px (260..560)"),
            "ds_sidebar_width": prop("Design System sidebar width in px (180..360)"),
            "app_inspector_width": prop("App Designer inspector width in px (240..520)"),
            "asset_inspector_width": prop("Asset Forge inspector width in px (220..440)"),
            "reset": prop("Set true to restore default layout sizes and dock"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .connectorAddCustom, cliVerb: "connector", cliSubverb: "add-custom", category: "connectors", summary: "Register a custom OAuth or MCP service in the shared connector registry", mutatesDisk: true, inputProperties: [
            "id": prop("Service slug ID (e.g. my-api)"),
            "display_name": prop("Human-readable service name"),
            "issuer_url": prop("HTTPS issuer or MCP URL"),
            "authorize_url": prop("Optional OAuth authorize endpoint URL"),
            "token_url": prop("Optional OAuth token endpoint URL"),
            "scopes": prop("Optional space-separated OAuth scopes"),
            "account_label": prop("Optional initial account label (e.g. work)"),
            "connectors_dir": prop("Optional connector registry directory override"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ]),
        StudioCapabilityDescriptor(id: .connectorDiscoverOAuth, cliVerb: "connector", cliSubverb: "discover-oauth", category: "connectors", summary: "Discover RFC 9728 / RFC 8414 OAuth endpoints for an issuer or MCP URL (requires --allow-connector-network)", mutatesDisk: false, inputProperties: [
            "url": prop("HTTPS issuer or MCP resource URL"),
            "connectors_dir": prop("Optional connector registry directory override"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ], policyGate: .connectorNetwork),
        StudioCapabilityDescriptor(id: .mobbinSearch, cliVerb: "mobbin", cliSubverb: "search", category: "connectors", summary: "Search Mobbin reference screens as the connected Mobbin account", mutatesDisk: false, inputProperties: [
            "query": prop("Search keywords (e.g. onboarding)"),
            "platform": prop("web or ios (default: web)"),
            "limit": prop("Maximum screens to return (1..50)"),
            "connectors_dir": prop("Optional connector registry directory override"),
            "data_dir": prop("Optional Ferro Designer data directory")
        ], policyGate: .connectorNetwork)
    ]

    public static func descriptor(for id: StudioCapabilityID) -> StudioCapabilityDescriptor? {
        allDescriptors.first { $0.id == id }
    }

    public static func descriptor(mcpToolName: String) -> StudioCapabilityDescriptor? {
        allDescriptors.first { $0.mcpToolName == mcpToolName }
    }

    public static func descriptor(cliVerb: String, subverb: String?) -> StudioCapabilityDescriptor? {
        allDescriptors.first { $0.cliVerb == cliVerb && $0.cliSubverb == subverb }
    }

    public static func mcpToolDefinitions() -> [[String: Any]] {
        allDescriptors.map { d in
            var properties: [String: [String: Any]] = d.inputProperties.mapValues { schema in
                var out: [String: Any] = schema
                if let items = schema["items"] { out["items"] = ["type": items] }
                return out
            }
            if properties["data_dir"] == nil {
                properties["data_dir"] = prop("Optional Ferro Designer data directory")
            }
            if d.requiresConfirmation {
                properties["confirm"] = ToolInput.flag("Set true only after the person has agreed")
            } else if d.canNeedConfirmation {
                let flags = d.confirmedFlags.joined(separator: ", ")
                properties["confirm"] = ToolInput.flag("Needed with \(flags). Set true only after the person has agreed")
            }
            return [
                "name": d.mcpToolName,
                "description": d.summary,
                "inputSchema": ["type": "object", "properties": properties, "required": d.requiredInputs]
            ]
        }
    }

    /// Compact catalog for the in-app assistant prompt. `*` marks a required input.
    public static func assistantToolCatalog(where isIncluded: (StudioCapabilityDescriptor) -> Bool = { _ in true }) -> String {
        allDescriptors.filter { $0.category != "assistant" && isIncluded($0) }.map { d in
            let inputs = d.inputProperties.keys.filter { !["data_dir", "connectors_dir"].contains($0) }.sorted()
                .map { d.requiredInputs.contains($0) ? "\($0)*" : $0 }.joined(separator: ", ")
            return "- \(d.mcpToolName)(\(inputs)): \(d.summary)"
        }.joined(separator: "\n")
    }

    public static func parityMatrixJSON() -> String {
        let caps: [[String: Any]] = zip(allDescriptors, mcpToolDefinitions()).map { d, wire in
            var row: [String: Any] = [
                "id": d.id.rawValue,
                "cli_verb": d.cliVerb,
                "mcp_tool": d.mcpToolName,
                "category": d.category,
                "summary": d.summary,
                "mutates_disk": d.mutatesDisk,
                "effect": d.effectLabel,
                "requires_running_app": d.requiresRunningApp,
                "policy_gate": d.policyGate.rawValue,
                "requires_confirmation": d.requiresConfirmation,
                "confirmed_flags": d.confirmedFlags,
                "input_schema": wire["inputSchema"] ?? [:]
            ]
            if let sub = d.cliSubverb { row["cli_subverb"] = sub }
            return row
        }
        let allIDs = Set(StudioCapabilityID.allCases)
        let covered = Set(allDescriptors.map(\.id))
        let pct = allIDs.isEmpty ? 100 : Int((Double(allIDs.intersection(covered).count) / Double(allIDs.count) * 100.0).rounded())
        let payload: [String: Any] = [
            "schema_version": 1,
            "parity_percent": pct,
            "catalog_fingerprint": catalogFingerprint,
            "capability_count": allDescriptors.count,
            "capabilities": caps
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else {
            return #"{"schema_version":1,"parity_percent":0,"capabilities":[]}"#
        }
        return String(decoding: data, as: UTF8.self) + "\n"
    }

    private static func prop(_ description: String) -> [String: String] {
        ["type": "string", "description": description]
    }
}
