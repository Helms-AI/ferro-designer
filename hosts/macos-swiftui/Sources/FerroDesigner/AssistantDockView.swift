import SwiftUI
import AppKit
import UniformTypeIdentifiers
import FerroDesignerKit
import FerroUIKit
import FerroUIAssistant

// MARK: - Dockable, Pinnable & Resizable AI Assistant Dock (Powered by Helms-AI/ferro-ui)

struct AssistantDockView: View {
    @Bindable var store: StudioStore
    let dockEdge: AssistantDockEdge
    let panelHeight: Double
    let panelWidth: Double

    @State private var showStagedPatchesSheet: Bool = false
    @State private var showingDesignBrief = false
    @State private var previewPatch: StagedRepoPatch? = nil
    @State private var selectedStagedPatchID: String? = nil
    @State private var drawerFilter: Int = 0 // 0 = All, 1 = Assistant, 2 = MCP

    private var isSideDocked: Bool { dockEdge != .bottom }

    private var hasDrawerContent: Bool {
        !store.messages.isEmpty || !store.stagedRepoPatches.isEmpty || !store.mcpTrafficClusters.isEmpty
    }

    private var isExpanded: Bool {
        if isSideDocked { return store.aiDrawerOpen }
        return store.aiDrawerOpen && hasDrawerContent
    }

    private var activeThreadTitle: String {
        store.activeAssistantThread?.title ?? "New conversation"
    }

    private var scopeShortLabel: String {
        if let projID = store.effectiveConversationScope.projectID,
           let proj = store.projects.first(where: { $0.id == projID }) {
            return proj.name
        }
        return "Global"
    }

    private var starterPromptsForScreen: [String] {
        switch store.screen {
        case .designSystem:
            return [
                "Audit active design system contrast and guardrails",
                "Explain any off-token drift across linked repos",
                "Show available slash commands with /help"
            ]
        case .appDesigner:
            return [
                StudioStore.designPageStarter,
                "Inspect the active repo preview for token drift",
                "Suggest a patch to align buttons with the design system"
            ]
        case .assetForge:
            return [
                "Minimal dark-mode geometric brand emblem SVG",
                "Explain how to promote a generated asset"
            ]
        default:
            return [
                "Audit the active design system contrast",
                "Summarize linked repository adherence",
                "Show available assistant tools"
            ]
        }
    }

    var body: some View {
        let p = store.activePalette
        let tokens = p.ferroThemeTokens

        Group {
            if dockEdge == .bottom && !isExpanded {
                collapsedBottomBar(palette: p, tokens: tokens)
            } else if store.inspectorSharesAssistantDock, let repo = store.appPreviewRepo {
                tabbedDock(repo: repo, palette: p, tokens: tokens)
            } else {
                sharedDock(palette: p, tokens: tokens)
            }
        }
        .sheet(isPresented: $showingDesignBrief) {
            DesignerBriefView(store: store)
        }
        .sheet(isPresented: $showStagedPatchesSheet) {
            StagedRepoPatchSheet(
                store: store,
                previewPatch: previewPatch,
                initialPatchID: selectedStagedPatchID
            )
        }
    }

    // MARK: - Collapsed Bottom Quick Composer (Shared FerroPromptComposer)

    private func collapsedBottomBar(palette p: ThemePalette, tokens: FerroThemeTokens) -> some View {
        FerroPromptComposer(
            draft: $store.aiInput,
            placeholder: store.screen == .assetForge ? "Describe an object to generate…" : "Ask anything…",
            isBusy: store.isBusy,
            isExpanded: false,
            hasDrawerContent: hasDrawerContent,
            isCompact: false,
            slashCommands: store.designerSlashCommands,
            modelOptions: store.composerModelOptions,
            effortOptions: store.composerEffortOptions,
            modeOptions: store.screen == .assetForge ? [] : store.composerModeOptions,
            tokens: tokens,
            onSend: { store.submitAssistantPrompt() },
            onStop: { store.cancelAssistant() },
            onSelectSlashCommand: { handleSlashCommand($0) },
            onSelectModel: { selectModelOption($0) },
            onSelectEffort: { store.setModelEffort($0.id) },
            onSelectMode: { selectModeOption($0) },
            leadingSlot: {
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        store.aiDrawerOpen = true
                    }
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(rgb: hasDrawerContent ? p.textSecondary : p.textMuted).opacity(hasDrawerContent ? 1.0 : 0.45))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .disabled(!hasDrawerContent)
                .help(hasDrawerContent ? "Expand conversation" : "No messages yet")
                .accessibilityLabel("Expand conversation")
            },
            trailingSlot: {
                HStack(spacing: 6) {
                    if !store.stagedRepoPatches.isEmpty {
                        stagedPatchesButton(palette: p)
                    }
                    FerroExecutionAccessBadge(level: store.assistantConfig.accessMode.ferroAccessLevel, tokens: tokens) {
                        store.navigate(to: .cliMcp)
                    }
                    FerroActionMenu(
                        title: "",
                        systemImage: dockIconName(for: dockEdge),
                        accessibilityLabel: "Dock position",
                        tokens: tokens,
                        isCompact: true
                    ) {
                        ForEach(AssistantDockEdge.allCases) { edge in
                            Button("Dock \(edge.label)") {
                                store.setAssistantDockEdge(edge)
                            }
                        }
                    }
                    .help("Dock assistant Left, Right, or Bottom")
                }
            }
        )
    }

    // MARK: - Expanded / Side-Docked Shared FerroAssistantDock

    private func sharedDock(palette p: ThemePalette, tokens: FerroThemeTokens) -> some View {
        let dockEdgeBinding = Binding<FerroDockEdge>(
            get: { dockEdge.ferroDockEdge },
            set: { store.setAssistantDockEdge($0.designerDockEdge) }
        )
        let pinnedBinding = Binding<Bool>(
            get: { store.workspaceLayout.assistantPinned },
            set: { newValue in
                if newValue != store.workspaceLayout.assistantPinned {
                    store.toggleAssistantPinned()
                }
            }
        )
        let collapsedBinding = Binding<Bool>(
            get: { !store.aiDrawerOpen },
            set: { store.aiDrawerOpen = !$0 }
        )

        let proposals = proposalsByMessageID

        return FerroAssistantDock(
            title: store.activeDesignerBrief == nil ? "Assistant" : "Designer",
            dockEdge: dockEdgeBinding,
            pinned: pinnedBinding,
            collapsed: collapsedBinding,
            size: sizeBinding,
            sizeRange: isSideDocked ? WorkspaceLayoutState.sideWidthRange : WorkspaceLayoutState.bottomHeightRange,
            defaultSize: isSideDocked ? Self.defaultSideWidth : 260,
            accessLevel: store.assistantConfig.accessMode.ferroAccessLevel,
            messages: displayedMessages,
            pendingApprovals: approvalItems,
            draft: $store.aiInput,
            placeholder: composerPlaceholder,
            isBusy: store.isBusy,
            emptyTitle: emptyTitle,
            emptySubtitle: emptySubtitle,
            starterPrompts: drawerFilter == 2 ? [] : starterPromptsForScreen,
            slashCommands: store.designerSlashCommands,
            modelOptions: store.composerModelOptions,
            effortOptions: store.composerEffortOptions,
            modeOptions: store.screen == .assetForge ? [] : store.composerModeOptions,
            tokens: tokens,
            onCommitSize: { _ in store.persistSettings() },
            onAccessSettings: { store.navigate(to: .cliMcp) },
            onApproveTools: { store.resolveToolApproval(approved: true) },
            onDeclineTools: { store.resolveToolApproval(approved: false) },
            onSend: { send() },
            onStop: { store.cancelAssistant() },
            onSelectStarterPrompt: { selectStarterPrompt($0) },
            // The file is made from the saved conversation, so it keeps each message's full time
            // and is the same file as `/export` writes. The list on screen shows a short time.
            onExportMarkdown: { _ in saveMarkdownExport(store.exportActiveAssistantThreadMarkdown()) },
            onClear: { store.clearAssistantThread() },
            onCopyMessage: { copy($0) },
            onRegenerate: { store.regenerateAssistantMessage(messageID: $0.id) },
            onFeedback: { giveFeedback($1, on: $0) },
            onSelectSlashCommand: { handleSlashCommand($0) },
            onSelectModel: { selectModelOption($0) },
            onSelectEffort: { store.setModelEffort($0.id) },
            onSelectMode: { selectModeOption($0) },
            scopeSlot: {
                scopeAndThreadMenu(palette: p, tokens: tokens)
            },
            filterSlot: {
                filterStrip(palette: p)
            },
            scopeTrailingSlot: {
                designBriefButton
                if !store.stagedRepoPatches.isEmpty {
                    stagedPatchesButton(palette: p)
                }
            },
            messageAttachment: { proposalCard(for: $0, in: proposals, palette: p) },
            trailingFeed: { mcpFeed(palette: p) },
            composerLeadingSlot: { EmptyView() },
            composerTrailingSlot: { EmptyView() }
        )
    }

    // MARK: - Side Dock Shared With App Designer's Inspector

    /// The dock at the window's side while App Designer shows a repository: the Assistant and
    /// the inspector are tabs of one dock, so the page keeps the room of a second pane.
    private func tabbedDock(repo: LinkedRepo, palette p: ThemePalette, tokens: FerroThemeTokens) -> some View {
        let panel = store.appDesigner.dockPanel
        let width = min(max(panelWidth, WorkspaceLayoutState.sideWidthRange.lowerBound), WorkspaceLayoutState.sideWidthRange.upperBound)
        let splitter = FerroSplitter(
            orientation: .vertical,
            inverted: dockEdge == .right,
            value: sizeBinding,
            range: WorkspaceLayoutState.sideWidthRange,
            defaultValue: Self.defaultSideWidth,
            tokens: tokens,
            accessibilityLabel: "Resize dock width",
            onCommit: { _ in store.persistSettings() }
        )
        return HStack(spacing: 0) {
            if dockEdge == .right { splitter }
            VStack(spacing: 0) {
                DockTabBar(
                    panels: DockPanel.allCases,
                    selection: panel,
                    dockEdge: dockEdge,
                    isPinned: store.workspaceLayout.assistantPinned,
                    palette: p,
                    onSelect: { store.selectDockPanel($0) },
                    onSelectDockEdge: { store.setAssistantDockEdge($0) },
                    onTogglePin: { store.toggleAssistantPinned() },
                    onCollapse: { store.collapseSideDock() }
                ) {
                    if panel == .assistant {
                        accessIndicator(palette: p, tokens: tokens)
                    }
                }
                switch panel {
                case .assistant:
                    assistantPanel(palette: p, tokens: tokens)
                case .inspector:
                    AppInspectorPanel(store: store, repo: repo)
                }
            }
            .frame(width: CGFloat(width))
            .background(tokens.bgCanvasColor)
            if dockEdge == .left { splitter }
        }
    }

    @ViewBuilder
    private var designBriefButton: some View {
        if store.activeDesignerBrief != nil {
            Button { showingDesignBrief = true } label: {
                Label("Brief", systemImage: "doc.text")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(rgb: store.activePalette.textPrimary))
                    .fixedSize()
                    .padding(.horizontal, 5)
                    .frame(minHeight: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Review the design brief and share feedback")
            .accessibilityLabel("Design brief")
        }
    }

    /// The Assistant as one panel of the tabbed dock: its conversation bar, the thread, a
    /// pending approval and the composer. The dock's own controls are in the tab bar.
    private func assistantPanel(palette p: ThemePalette, tokens: FerroThemeTokens) -> some View {
        let proposals = proposalsByMessageID
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                scopeAndThreadMenu(palette: p, tokens: tokens)
                Spacer(minLength: 4)
                filterStrip(palette: p)
                designBriefButton
                if !store.stagedRepoPatches.isEmpty {
                    stagedPatchesButton(palette: p)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(tokens.bgSurfaceColor)
            .overlay(alignment: .bottom) {
                Rectangle().fill(tokens.borderSubtleColor).frame(height: 1)
            }

            FerroChatThread(
                messages: displayedMessages,
                emptyTitle: emptyTitle,
                emptySubtitle: emptySubtitle,
                starterPrompts: drawerFilter == 2 ? [] : starterPromptsForScreen,
                exportTitle: "Assistant",
                tokens: tokens,
                onSelectStarterPrompt: { selectStarterPrompt($0) },
                // As above: the file comes from the saved conversation, not from the list on screen.
                onExportMarkdown: { _ in saveMarkdownExport(store.exportActiveAssistantThreadMarkdown()) },
                onClear: { store.clearAssistantThread() },
                onCopyMessage: { copy($0) },
                onRegenerate: { store.regenerateAssistantMessage(messageID: $0.id) },
                onFeedback: { giveFeedback($1, on: $0) },
                messageAttachment: { proposalCard(for: $0, in: proposals, palette: p) },
                trailingFeed: { mcpFeed(palette: p) }
            )

            if !approvalItems.isEmpty {
                FerroToolApprovalCard(
                    items: approvalItems,
                    tokens: tokens,
                    onApprove: { store.resolveToolApproval(approved: true) },
                    onDecline: { store.resolveToolApproval(approved: false) }
                )
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(tokens.bgCanvasColor)
            }

            FerroPromptComposer(
                draft: $store.aiInput,
                placeholder: composerPlaceholder,
                isBusy: store.isBusy,
                isExpanded: false,
                hasDrawerContent: !approvalItems.isEmpty,
                isCompact: true,
                slashCommands: store.designerSlashCommands,
                modelOptions: store.composerModelOptions,
                effortOptions: store.composerEffortOptions,
                modeOptions: store.composerModeOptions,
                tokens: tokens,
                onSend: { send() },
                onStop: { store.cancelAssistant() },
                onSelectSlashCommand: { handleSlashCommand($0) },
                onSelectModel: { selectModelOption($0) },
                onSelectEffort: { store.setModelEffort($0.id) },
                onSelectMode: { selectModeOption($0) },
                leadingSlot: { EmptyView() },
                trailingSlot: { EmptyView() }
            )
        }
    }

    /// The Assistant's access level in the tab bar, in the fullest form the bar has room for:
    /// the badge with its settings button, the badge alone, the level as quiet text, or its
    /// color alone. The narrower forms open the access settings themselves.
    private func accessIndicator(palette p: ThemePalette, tokens: FerroThemeTokens) -> some View {
        let level = store.assistantConfig.accessMode.ferroAccessLevel
        return ViewThatFits(in: .horizontal) {
            FerroExecutionAccessBadge(level: level, tokens: tokens) {
                store.navigate(to: .cliMcp)
            }
            FerroExecutionAccessBadge(level: level, tokens: tokens)
            accessSettingsButton(level: level, showsLabel: true, palette: p)
            accessSettingsButton(level: level, showsLabel: false, palette: p)
        }
    }

    private func accessSettingsButton(level: FerroExecutionAccessLevel, showsLabel: Bool, palette p: ThemePalette) -> some View {
        Button {
            store.navigate(to: .cliMcp)
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(Color(rgb: Self.color(for: level, palette: p)))
                    .frame(width: 7, height: 7)
                if showsLabel {
                    Text(level.label)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .lineLimit(1)
                }
            }
            .frame(minWidth: 22, minHeight: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help("Execution access: \(level.label). \(level.shortDescription)")
        .accessibilityLabel("Execution access: \(level.label). Configure execution access")
    }

    private static func color(for level: FerroExecutionAccessLevel, palette p: ThemePalette) -> PaletteRGB {
        switch level {
        case .readOnly: return p.success
        case .workspace: return p.warning
        case .unrestricted: return p.danger
        }
    }

    // MARK: - What Both Docks Show

    private static var defaultSideWidth: Double { 360 }

    private var sizeBinding: Binding<Double> {
        Binding(
            get: { isSideDocked ? panelWidth : panelHeight },
            set: { newSize in
                if isSideDocked {
                    store.workspaceLayout.assistantSideWidth = newSize
                } else {
                    store.workspaceLayout.assistantBottomHeight = newSize
                }
            }
        )
    }

    private var displayedMessages: [FerroChatMessage] {
        drawerFilter == 2 ? [] : store.messages.map { $0.toFerroChatMessage() }
    }

    /// Looked up once for each redraw, so a long conversation stays quick to draw.
    private var proposalsByMessageID: [String: DesignProposal] {
        Dictionary(store.messages.compactMap { message in message.proposal.map { (message.id, $0) } }, uniquingKeysWith: { first, _ in first })
    }

    private var approvalItems: [FerroToolApprovalItem] {
        store.pendingToolApproval?.toFerroApprovalItems() ?? []
    }

    private var composerPlaceholder: String {
        store.screen == .assetForge ? "Describe an object…" : "Ask anything…"
    }

    private var emptyTitle: String {
        drawerFilter == 2 ? "MCP Stream" : store.effectiveConversationScopeLabel
    }

    private var emptySubtitle: String {
        drawerFilter == 2
            ? "Showing live MCP traffic only."
            : "Conversations in this scope save automatically to disk."
    }

    private func send() {
        let trimmed = store.aiInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "/export" {
            store.aiInput = ""
            saveMarkdownExport(store.exportActiveAssistantThreadMarkdown())
        } else if trimmed.hasPrefix("/"),
                  store.designerSlashCommands.contains(where: { $0.command == trimmed.lowercased() }) {
            store.handleAssistantSlashCommand(trimmed)
        } else {
            store.submitAssistantPrompt()
        }
    }

    private func selectStarterPrompt(_ prompt: String) {
        if prompt == StudioStore.designPageStarter {
            // The same run as /design-page, with its check that a page is on show.
            store.startDesignPageRun()
        } else if prompt.hasPrefix("/") {
            store.handleAssistantSlashCommand(prompt)
        } else {
            store.aiInput = prompt
            store.submitAssistantPrompt()
        }
    }

    private func copy(_ message: FerroChatMessage) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(message.bodyMarkdown, forType: .string)
    }

    private func giveFeedback(_ feedback: FerroMessageFeedback, on message: FerroChatMessage) {
        let slug: String?
        switch feedback {
        case .up: slug = "up"
        case .down: slug = "down"
        case .none: slug = nil
        }
        store.setAssistantMessageFeedback(messageID: message.id, feedback: slug)
    }

    /// The proposal a reply carries, shown under that reply.
    @ViewBuilder
    private func proposalCard(for message: FerroChatMessage, in proposals: [String: DesignProposal], palette p: ThemePalette) -> some View {
        if let proposal = proposals[message.id] {
            ProposalCardView(
                store: store,
                proposal: proposal,
                palette: p,
                onInspectPatch: { patch, isPersisted in
                    previewPatch = isPersisted ? nil : patch
                    selectedStagedPatchID = patch.id
                    showStagedPatchesSheet = true
                }
            )
        }
    }

    /// The latest MCP traffic, shown after the conversation.
    @ViewBuilder
    private func mcpFeed(palette p: ThemePalette) -> some View {
        if drawerFilter != 1 && !store.mcpTrafficClusters.isEmpty {
            ForEach(store.mcpTrafficClusters.suffix(8)) { cluster in
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(cluster.clientName)\(cluster.clientName == McpTrafficNarrator.assistantClientName ? "" : " · MCP") · \(cluster.totalDurationMs)ms")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color(rgb: p.textMuted))
                        HStack(spacing: 8) {
                            Text(cluster.summary)
                                .font(.system(size: 12))
                                .foregroundStyle(Color(rgb: p.textPrimary))
                                .textSelection(.enabled)
                            if let jump = cluster.jumpTarget {
                                Button(jump.label) {
                                    store.jumpToMcpTarget(jump)
                                }
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(Color(rgb: p.accentText))
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(9)
                        .background(Color(rgb: p.bgCanvas))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    Spacer(minLength: isSideDocked ? 16 : 80)
                }
            }
        }
    }

    // MARK: - Scope & Thread Picker

    private func scopeAndThreadMenu(palette p: ThemePalette, tokens: FerroThemeTokens) -> some View {
        let label = isSideDocked ? activeThreadTitle : "\(scopeShortLabel) · \(activeThreadTitle)"
        return FerroActionMenu(
            title: label,
            systemImage: store.effectiveConversationScope.isGlobal ? "globe" : "folder",
            accessibilityLabel: "Conversation scope and thread",
            tokens: tokens,
            isCompact: true
        ) {
            Section("Conversation Scope") {
                if let proj = store.activeProject {
                    Button {
                        store.setAssistantScopePreference(.activeProject)
                    } label: {
                        if store.assistantScopePreference == .activeProject {
                            Label("Project · \(proj.name)", systemImage: "checkmark")
                        } else {
                            Text("Project · \(proj.name)")
                        }
                    }
                }
                Button {
                    store.setAssistantScopePreference(.global)
                } label: {
                    if store.effectiveConversationScope.isGlobal {
                        Label("Global (No Project)", systemImage: "checkmark")
                    } else {
                        Text("Global (No Project)")
                    }
                }
            }
            Divider()
            Section("Threads") {
                Button("New Conversation") {
                    _ = store.createAssistantThread()
                }
                ForEach(store.assistantThreads) { thread in
                    Button {
                        store.selectAssistantThread(id: thread.id)
                    } label: {
                        if thread.id == store.activeAssistantThreadID {
                            Label(thread.title, systemImage: "checkmark")
                        } else {
                            Text(thread.title)
                        }
                    }
                }
            }
            if let activeID = store.activeAssistantThread?.id {
                Divider()
                Button("Clear Thread") {
                    store.clearAssistantThread()
                }
                if store.assistantThreads.count > 1 {
                    Button("Delete Thread", role: .destructive) {
                        store.deleteAssistantThread(id: activeID)
                    }
                }
            }
        }
        .frame(maxWidth: isSideDocked ? 160 : 240, alignment: .leading)
    }

    private func filterStrip(palette p: ThemePalette) -> some View {
        HStack(spacing: 2) {
            ForEach([(0, "All"), (1, "Assistant"), (2, "MCP")], id: \.0) { tag, label in
                Button(label) {
                    drawerFilter = tag
                }
                .font(.system(size: 10, weight: drawerFilter == tag ? .semibold : .medium))
                .foregroundStyle(Color(rgb: drawerFilter == tag ? p.textPrimary : p.textMuted))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(drawerFilter == tag ? Color(rgb: p.bgElevated) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                .buttonStyle(.plain)
            }
        }
        .fixedSize()
    }

    private func stagedPatchesButton(palette p: ThemePalette) -> some View {
        HStack(spacing: 5) {
            Button {
                previewPatch = nil
                selectedStagedPatchID = store.stagedRepoPatches.first?.id
                showStagedPatchesSheet = true
            } label: {
                Text("Staged (\(store.stagedRepoPatches.count))")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color(rgb: p.accentText))
            }
            .buttonStyle(.plain)
            .help("Inspect staged repository patches")
            Button {
                store.dismissAllStagedPatches()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color(rgb: p.textMuted))
            }
            .buttonStyle(.plain)
            .help("Dismiss all staged patches")
        }
        .fixedSize()
    }

    // MARK: - Helpers

    private func handleSlashCommand(_ cmd: FerroSlashCommand) {
        if cmd.command == "/export" {
            store.aiInput = ""
            saveMarkdownExport(store.exportActiveAssistantThreadMarkdown())
        } else {
            store.handleAssistantSlashCommand(cmd.command)
        }
    }

    private func selectModelOption(_ opt: FerroComposerOption) {
        store.chooseModelMenuEntry(id: opt.id)
    }

    private func selectModeOption(_ opt: FerroComposerOption) {
        if let mode = ExecutionMode(rawValue: opt.id) {
            store.setExecutionMode(mode)
        }
    }

    private func saveMarkdownExport(_ markdown: String) {
        let panel = NSSavePanel()
        panel.title = "Export Conversation Transcript"
        panel.allowedContentTypes = [UTType.plainText]
        panel.nameFieldStringValue = "assistant-transcript.md"
        if panel.runModal() == .OK, let url = panel.url {
            try? markdown.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func dockIconName(for edge: AssistantDockEdge) -> String {
        switch edge {
        case .bottom: return "rectangle.bottomthird.inset.filled"
        case .left: return "rectangle.leadingthird.inset.filled"
        case .right: return "rectangle.trailingthird.inset.filled"
        }
    }
}
