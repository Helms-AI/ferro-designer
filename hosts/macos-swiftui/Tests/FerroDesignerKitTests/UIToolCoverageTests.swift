import XCTest
@testable import FerroDesignerKit

/// Finds what the views do to the store: calls, calls on its services, and direct writes.
/// Keys look like `undo()`, `urlOpener.open()` and `executionMode =`.
enum UIActionScanner {
    private static let services = "persistence|secretStore|githubService|urlOpener|coreBridge|connectorService|storageSyncService|webConnectorRegistry|mobbinBridge|conversationStore|auditLogger|mcpTrafficStore"
    private static let receiver = #"\b(?:store|capturedStore)\??\s*\."#
    private static let mutators = "append|insert|remove|removeAll|removeFirst|removeLast|removeValue|toggle|formUnion|subtract|sort|swapAt"

    static func actions(in source: String) -> Set<String> {
        let code = source.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
            // App Designer state is a nested object, so report each of its members separately.
            .replacingOccurrences(of: #"Bindable\(store\.appDesigner\)\.(\w+)"#, with: "\\$store.appDesigner.$1", options: .regularExpression)
            .replacingOccurrences(of: "store.appDesigner.", with: "store.appDesigner§")
        var found = Set(captures("\(receiver)([\\w§]+)\\(", in: code).map { "\($0[0])()" })
        found.formUnion(captures("\(receiver)(\(services))\\.([\\w§]+)\\(", in: code).map { "\($0[0]).\($0[1])()" })
        found.formUnion(captures("\(receiver)([\\w§]+)(?:\\??\\.\\w+|\\[[^\\]\\n]*\\])*\\s*(?:=(?!=)|\\+=|-=|\\*=|/=)", in: code).map { "\($0[0]) =" })
        found.formUnion(captures("\(receiver)([\\w§]+)(?:\\??\\.\\w+|\\[[^\\]\\n]*\\])*\\.(?:\(mutators))\\(", in: code).map { "\($0[0]) =" })
        found.formUnion(captures("\\$store\\.([\\w§]+)", in: code).map { "\($0[0]) =" })
        return Set(found.map { $0.replacingOccurrences(of: "§", with: ".") })
    }

    private static func captures(_ pattern: String, in text: String) -> [[String]] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            (1..<match.numberOfRanges).compactMap { Range(match.range(at: $0), in: text).map { String(text[$0]) } }
        }
    }
}

enum UIActionCoverage {
    case tool(StudioCapabilityID)
    case excluded(String)
}

struct UICoverageGaps: Equatable {
    /// UI actions with neither a tool nor a stated reason.
    var unmapped: [String] = []
    /// Entries for actions the UI no longer has.
    var stale: [String] = []
    /// Entries whose tool isn't registered.
    var unregistered: [String] = []

    init(actions: Set<String>, coverage: [String: UIActionCoverage], isRegistered: (StudioCapabilityID) -> Bool) {
        unmapped = actions.subtracting(coverage.keys).sorted()
        stale = Set(coverage.keys).subtracting(actions).sorted()
        unregistered = coverage.compactMap { action, entry in
            if case .tool(let id) = entry, !isRegistered(id) { return "\(action) -> \(id.rawValue)" }
            return nil
        }.sorted()
    }
}

final class UIToolCoverageTests: XCTestCase {
    func testEveryUIActionHasAToolOrAReason() throws {
        let views = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FerroDesigner", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(at: views, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
        XCTAssertGreaterThan(files.count, 5)
        let actions = try files.reduce(into: Set<String>()) { $0.formUnion(UIActionScanner.actions(in: try String(contentsOf: $1, encoding: .utf8))) }
        let gaps = UICoverageGaps(actions: actions, coverage: Self.coverage) { StudioCapabilityCatalog.descriptor(for: $0) != nil }
        XCTAssertEqual(gaps.unmapped, [], "Give each action a tool, or add an exclusion with a reason")
        XCTAssertEqual(gaps.stale, [], "Remove entries for actions the UI no longer has")
        XCTAssertEqual(gaps.unregistered, [], "Register these tools")
        for case .excluded(let reason) in Self.coverage.values { XCTAssertGreaterThan(reason.count, 15) }
    }

    func testDocsListExactlyTheRegisteredTools() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let text = try String(contentsOf: root.appendingPathComponent("docs/AI_AND_MCP.md"), encoding: .utf8)
        let rows = text.split(separator: "\n").filter { $0.hasPrefix("| **") }.joined()
        let listed = rows.matches(of: /`([a-z0-9_]+)`/).map { String($0.1) }
        XCTAssertEqual(listed.sorted(), StudioCapabilityCatalog.allDescriptors.map(\.mcpToolName).sorted())
    }

    func testScannerFindsCallsWritesAndBindings() {
        let sample = """
        // store.commentedOut()
        Button("Go") { store.launch(id: 1) }
        capturedStore?.halt()
        _ = store.urlOpener.open(url)
        store.layout.width = 3
        store.items[0].name = "x"
        store.patches.removeAll()
        store.isOpen.toggle()
        store.count += 1
        store.appDesigner.pins.toggle()
        store.appDesigner.show(.critique)
        Picker("V", selection: Bindable(store.appDesigner).viewport)
        store
            .chained(1)
        Toggle("On", isOn: $store.flag)
        if store.mode == .fast, store.size <= 3 { print(store.title.count) }
        """
        XCTAssertEqual(UIActionScanner.actions(in: sample), [
            "launch()", "halt()", "urlOpener.open()", "layout =", "items =", "patches =", "isOpen =", "count =", "appDesigner.pins =", "appDesigner.show()", "appDesigner.viewport =", "chained()", "flag ="
        ])
    }

    func testGapsAreReported() {
        let actions = UIActionScanner.actions(in: "store.undo(); store.brandNewAction(); store.redo()")
        let gaps = UICoverageGaps(
            actions: actions,
            coverage: ["undo()": .tool(.studioUndo), "redo()": .tool(.studioRedo), "gone()": .excluded("no longer in the UI")],
            isRegistered: { $0 != .studioRedo }
        )
        XCTAssertEqual(gaps.unmapped, ["brandNewAction()"])
        XCTAssertEqual(gaps.stale, ["gone()"])
        XCTAssertEqual(gaps.unregistered, ["redo() -> studio_redo"])
    }

    // MARK: - Coverage map

    private static let personOnly = "Only a person may do this: a tool must not loosen its own limits"
    private static let lifecycle = "App start and quit, not something a person does"
    private static let presentation = "Shows or hides part of the window and saves nothing"
    private static let readHelper = "Read-only lookup that fills in the view"
    private static let opensBrowser = "Opens a web page for the person; tools return the link"

    static let coverage: [String: UIActionCoverage] = [
        // Navigation and undo
        "navigate()": .tool(.studioNavigate),
        "jumpToMcpTarget()": .tool(.studioNavigate),
        "designSystemSection =": .tool(.studioNavigate),
        "undo()": .tool(.studioUndo),
        "undoProposal()": .tool(.studioUndo),
        "redo()": .tool(.studioRedo),
        "setPalette()": .tool(.studioSetPalette),
        "sharedPalette =": .excluded("Local projection of the installed appearance when the app becomes active."),
        "followSharedAppearance()": .excluded("Only a person at the editor can opt back into the shared appearance."),
        "workspaceLayout =": .tool(.layoutPanelSet),
        "resetWorkspaceLayout()": .tool(.layoutPanelSet),
        "setAssistantDockEdge()": .tool(.layoutPanelSet),
        "toggleAssistantPinned()": .tool(.layoutPanelSet),
        "toggleMcpStreamPinned()": .tool(.layoutPanelSet),

        // Models and routing
        "chooseModelMenuEntry()": .tool(.modelSelect),
        "letRouterPickModel()": .tool(.modelSelect),
        "setModelEffort()": .tool(.modelSelect),
        "setRouteOverride()": .tool(.routerSetOverride),
        "setExecutionMode()": .tool(.routerSetMode),
        "refreshHarnesses()": .tool(.routerGet),
        "resolvedDispatchTarget()": .excluded(readHelper),

        // Assistant
        "submitAssistantPrompt()": .tool(.assistantAsk),
        "createAssistantThread()": .tool(.assistantThreadCreate),
        "selectAssistantThread()": .tool(.assistantThreadSelect),
        "clearAssistantThread()": .tool(.assistantThreadClear),
        "deleteAssistantThread()": .tool(.assistantThreadDelete),
        "setAssistantScopePreference()": .tool(.assistantScopeSet),
        "postDesignerFeedback()": .excluded("A person's feedback on a revision is distinct from a terminal's update."),
        "controlDesignerJob()": .tool(.designerControl),
        "keepDesignerDraft()": .excluded("Choosing a reviewed version records the person's feedback in Designer."),
        "decideDesignerJob()": .excluded("Only a person in Designer may approve a model request."),
        "exploreDirections()": .tool(.designerExplore),
        "directionHTML()": .tool(.designerBoard),
        "directionBoard()": .tool(.designerBoard),
        "designerEvidence()": .excluded("Local browsing of existing screenshots and drafts in the active brief."),
        "verifyDesignerHandoff()": .tool(.designerHandoff),
        "chooseDirection()": .excluded("Only a person in Designer can keep or reject a design choice."),
        "setDirectionMemory()": .excluded("Only a person in Designer can promote or revoke a brand decision."),
        "forgetDirection()": .excluded("Forgetting the history of a regional choice is a native user decision."),
        "updateAssistantConfig()": .tool(.assistantConfigSet),
        "applyProposal()": .excluded("Accepts the assistant's own suggestion; each change has its own tool"),
        "resolveToolApproval()": .excluded(personOnly),
        "cancelAssistant()": .excluded("The person's stop button for the assistant itself"),
        "aiInput =": .excluded("The person's unsent message"),
        "setAssistantMessageFeedback()": .excluded("Saves local thumbs-up or thumbs-down display feedback on a chat message"),
        "regenerateAssistantMessage()": .tool(.assistantAsk),
        "handleAssistantSlashCommand()": .tool(.assistantAsk),
        "startDesignPageRun()": .tool(.assistantAsk),
        "exportActiveAssistantThreadMarkdown()": .excluded("Formats the active transcript as Markdown for the local save dialog"),

        // Projects and repositories
        "selectProject()": .tool(.projectSelect),
        "createProject()": .tool(.projectCreate),
        "deleteProject()": .tool(.projectDelete),
        "bindDesignSystem()": .tool(.projectBindDesignSystem),
        "scanAllProjectReposAdherence()": .tool(.projectAudit),
        "scanRepoAdherence()": .tool(.auditRepo),
        "healAllProjectDrift()": .tool(.projectHealDrift),
        "healRepoDrift()": .tool(.projectHealDrift),
        "previewDriftPatch()": .tool(.repoHealDrift),
        "openBatchSyncPRs()": .tool(.projectSyncDesign),
        "syncRepo()": .tool(.projectSyncDesign),
        "previewDiff()": .tool(.repoDiffPreview),
        "tokenFileSync()": .tool(.repoDiffPreview),
        "pendingSyncDiffs()": .tool(.repoStatus),
        "linkGitHubRepo()": .tool(.projectLinkRepos),
        "quickAddRecommendedRepos()": .tool(.projectLinkRepos),
        "cloneAndLinkRepo()": .tool(.repoClone),
        "attachOrCloneExistingLinkedRepo()": .tool(.repoClone),
        "updateLinkedRepo()": .tool(.repoUpdate),
        "redetectLinkedRepoStack()": .tool(.repoRedetectStack),
        "unlinkGitHubRepo()": .tool(.repoUnlink),
        "refreshRepoRecommendations()": .tool(.repoRecommendationsList),
        "dismissRecommendedRepo()": .tool(.repoRecommendationDismiss),
        "clearDismissedRecommendations()": .tool(.repoRecommendationDismiss),
        "adoptExtractedDesignSystem()": .tool(.dsAdoptFromRepo),
        "extractDesignSystemFromRepo()": .tool(.designExtractRepo),
        "refreshGitHub()": .tool(.githubAuthStatus),
        "switchGitHubAccount()": .tool(.githubAccountSwitch),
        "loadRepos()": .tool(.githubReposList),
        "createAndLinkGitHubRepo()": .tool(.githubRepoCreate),
        "lastSyncMessage =": .excluded(presentation),
        "githubService.detectLocalCheckout()": .excluded(readHelper),
        "githubService.detectRepoStack()": .excluded(readHelper),
        "urlOpener.open()": .excluded(opensBrowser),

        "applyStagedPatch()": .tool(.repoPatchApply),
        "dismissStagedPatch()": .tool(.repoPatchDismiss),
        "dismissAllStagedPatches()": .tool(.repoPatchDismiss),
        "openPatchPR()": .tool(.repoPatchOpenPR),

        // Design system
        "deleteToken()": .tool(.dsTokenDelete),
        "deleteComponent()": .tool(.dsComponentDelete),
        "upsertTypeStyle()": .tool(.dsTypeStyleUpsert),
        "deleteTypeStyle()": .tool(.dsTypeStyleDelete),
        "specimenRenderer =": .excluded(lifecycle),
        "selectDesignSystem()": .tool(.dsSelect),
        "createBlankDesignSystem()": .tool(.dsCreate),
        "createDesignSystemFromTemplate()": .tool(.dsCreate),
        "refreshDiscoveredClaudeSystems()": .tool(.dsImportSources),
        "importDiscoveredClaudeSystem()": .tool(.dsImport),
        "importClaudeHandoffURL()": .tool(.dsImport),
        "importPastedClaudeHandoff()": .tool(.dsImport),
        "importLocalDesignBundle()": .tool(.dsImport),
        "exportActiveDesignSystem()": .tool(.exportBundle),
        "saveActiveDesignSystemToDisk()": .excluded("Every tool saves its own change, so there is nothing left to save"),
        "bundleFiles()": .tool(.dsFilesList),
        "applyOklchTonalRamp()": .tool(.dsTonalRampApply),
        "applyDerivedThemeTwins()": .tool(.dsThemeTwinsDerive),
        "autoFixContrastMatrix()": .tool(.dsContrastAutofix),
        "commitLiveTokenOverride()": .tool(.dsUpdateToken),
        "setDensityProfile()": .tool(.dsDensitySet),
        "updateLayoutGrid()": .tool(.dsLayoutGridSet),
        "updateZIndexLayers()": .tool(.dsZLayersSet),
        "updateInteractionStates()": .tool(.dsInteractionStatesSet),
        "updateGuardrails()": .tool(.dsGuardrailsSet),
        "updateMotionSpec()": .tool(.dsMotionSet),
        "updateMicrocopyRules()": .tool(.dsMicrocopyRulesSet),
        "lintMicrocopy()": .tool(.designSuggestCopy),
        "updateIconography()": .tool(.dsIconographySet),
        "regenerateDataVizPalettes()": .tool(.dsDatavizRegenerate),
        "refreshComponentParity()": .tool(.componentParity),
        "previewComponentScaffold()": .tool(.componentScaffold),
        "writeComponentScaffold()": .tool(.componentScaffold),
        "previewPagePatternScaffold()": .tool(.designScaffoldPattern),
        "writePagePatternScaffold()": .tool(.patternWrite),
        "addAssetToActiveDesignSystem()": .tool(.dsAssetAdd),
        "attachReference()": .tool(.dsReferenceAttach),
        "attachMobbinReference()": .tool(.dsReferenceAttach),
        "removeReference()": .tool(.dsReferenceRemove),
        "extractReferenceDNA()": .tool(.designExtractReferenceDNA),
        "exploreArtDirections()": .tool(.dsDirectionsExplore),
        "applyArtDirection()": .tool(.dsDirectionsApply),
        "checkUpstreamDrift()": .tool(.dsUpstreamCheck),
        "applyUpstreamDriftResolutions()": .tool(.dsUpstreamApply),
        "previewRelease()": .tool(.releasePreview),
        "cutRelease()": .tool(.releaseCut),
        "evaluateVisualRegression()": .tool(.dsVisualRegression),
        "saveReleaseVisualBaseline()": .tool(.dsVisualRegression),
        "claudeImportError =": .excluded(presentation),
        "persistence.bundleDirectoryURL()": .excluded(readHelper),

        // App Designer
        "stopAppPreview()": .tool(.appPreviewStop),
        "selectAppPreviewSource()": .tool(.appSourceSelect),
        "runAppPreviewCritique()": .tool(.appCritiqueRun),
        "setLiveInspectMode()": .tool(.appInspectorSet),
        "recordInspectedElement()": .tool(.appInspectElement),
        "editOverrideValue()": .tool(.appCssOverride),
        "appDesigner.viewport =": .tool(.appViewportSet),
        "appDesigner.isInspectorOpen =": .tool(.appInspectorSet),
        "appDesigner.inspectorTab =": .tool(.appInspectorSet),
        "appDesigner.bringInspectorForward()": .tool(.appInspectorSet),
        "selectDockPanel()": .tool(.appInspectorSet),
        "collapseSideDock()": .excluded(presentation),
        "appDesigner.critiqueError =": .excluded("Shows why a critique the person started did not run; the tool returns the same error"),
        "appDesigner.overrideDraft =": .excluded("Fields of the live override form; the page and the token change through their own entries"),
        "appDesigner.showsCritiquePins =": .tool(.appInspectorSet),
        "appDesigner.selectedAnnotationID =": .tool(.appInspectorSet),
        "appDesigner.surface =": .excluded("Connects the web view to the store when it appears"),
        "startLiveRepoPreview()": .tool(.appPreviewStart),
        "saveRunSetting()": .tool(.appRunSettingSet),
        "resetRunSetting()": .tool(.appRunSettingSet),
        "runPlan()": .tool(.appPreviewStatus),
        "runCandidates()": .tool(.appPreviewStatus),
        "activePreviewTarget =": .tool(.appPreviewOptionsSet),
        "designSystemPreviewLightMode =": .tool(.appPreviewOptionsSet),
        "designSystemPreviewVariant =": .tool(.appPreviewOptionsSet),
        "buildCritiqueFixPatch()": .tool(.appCritiqueFix),
        "isLiveInspectMode =": .tool(.appInspectElement),
        "showDesignPreviewSide()": .tool(.appDesignPreviewSet),
        "placeComponentAtPickedElement()": .tool(.appComponentPlace),
        "makeComponentFromPickedElement()": .tool(.appComponentFromElement),
        "makeComponent()": .tool(.appComponentFromElement),
        "refreshSiteComponents()": .tool(.appSiteComponents),
        "storybookSite()": .excluded(readHelper),
        "removeComponentPlacements()": .tool(.appComponentRemove),
        "componentSourcePlan()": .tool(.projectComponentSource),
        "openComponentSourcePR()": .tool(.projectSyncComponents),
        "syncDesignPreview()": .excluded("Puts the chosen side back on the page after it loads or the design system changes"),

        // Asset Forge
        "generateForgeAsset()": .tool(.forgeObject3d),
        "cancelForge()": .tool(.forgeCancel),
        "selectForgeHistoryItem()": .tool(.forgeAssetSelect),
        "forgeViewport =": .tool(.forgeViewportSet),
        "chooseForgeCamera()": .tool(.forgeViewportSet),
        "tuneForgeScene()": .tool(.forgeTuningSet),
        "beginForgeTuningSlide()": .tool(.forgeTuningSet),
        "saveForgeTuning()": .tool(.forgeTuningSet),
        "resetForgeTuning()": .tool(.forgeTuningSet),
        "refreshAssetForgeRefinements()": .tool(.forgeRefinementsList),
        "promoteCurrentForgeAssetToDesignSystem()": .tool(.forgeAssetAttach),
        "forgeImageURL()": .tool(.forgeAssetGet),
        "brand()": .tool(.brandGet),
        "saveBrandMark()": .tool(.brandMarkSave),
        "brandBoardHTML()": .tool(.brandBoard),
        "exportBrand()": .tool(.brandExport),
        "brandFocus =": .tool(.studioNavigate),
        "knowledgeFocus =": .tool(.studioNavigate),
        "findLessons()": .tool(.knowledgeSearch),
        "exportCurrentForgeAsset()": .tool(.forgeAssetExport),
        "exportCurrentForgeAssetToLinkedRepo()": .tool(.forgeAssetExportRepo),
        "detectRepoAssetDirectory()": .excluded(readHelper),
        "forgeError =": .excluded(presentation),

        // Wizard
        "startWizard()": .tool(.wizardStart),
        "advanceWizard()": .tool(.wizardStep),
        "wizardGoBack()": .tool(.wizardBack),
        "updateWizardControl()": .tool(.wizardControlSet),
        "applyActiveWizard()": .tool(.wizardApply),
        "dismissWizard()": .excluded(presentation),
        "activeWizardSession =": .excluded(presentation),

        // Connectors
        "refreshConnectorsAndStorageAsync()": .tool(.connectorList),
        "connectorRows()": .tool(.connectorList),
        "connectConnector()": .tool(.connectorConnect),
        "cancelConnectorAuth()": .tool(.connectorConnect),
        "configureConnector()": .tool(.connectorConfigure),
        "disconnectConnector()": .tool(.connectorDisconnect),
        "disconnectConnectorAccount()": .tool(.connectorDisconnect),
        "setDefaultConnectorAccount()": .tool(.connectorAccountSetDefault),
        "addCustomConnectorService()": .tool(.connectorAddCustom),
        "removeCustomConnectorService()": .tool(.connectorRemoveCustom),
        "discoverOAuthService()": .tool(.connectorDiscoverOAuth),
        "searchMobbinReferences()": .tool(.mobbinSearch),
        "openConnectorPortal()": .excluded(opensBrowser),
        "configuringConnectorID =": .excluded(presentation),

        // Storage
        "syncStorageProvider()": .tool(.storageSync),
        "syncAllStorageProviders()": .tool(.storageSync),
        "configureStorageProvider()": .tool(.storageConfigure),
        "retryDeadLettersAsync()": .tool(.storageDlqRetry),

        // Policy, checks and logs
        "runCoreTCK()": .tool(.designerTck),
        "setPolicyFlag()": .excluded(personOnly),
        "toggleMcpReadOnlyPause()": .excluded(personOnly),
        "clearMcpTrafficEvents()": .excluded("Erases the record of what tools did, so only a person may do it"),
        "toggleMcpStreamDrawer()": .excluded(presentation),

        // Sheets and app lifecycle
        "aiDrawerOpen =": .excluded(presentation),
        "showNewProjectSheet =": .excluded(presentation),
        "showLinkRepoSheet =": .excluded(presentation),
        "showClaudeImportSheet =": .excluded(presentation),
        "bootstrap()": .excluded(lifecycle),
        "stopToolBridge()": .excluded(lifecycle),
        "stopWorkspaceWatcher()": .excluded(lifecycle),
        "stopLiveRepoPreviewSync()": .excluded(lifecycle),
        "persistSettings()": .excluded("Saves the change made just before it, which has its own entry")
    ]
}
