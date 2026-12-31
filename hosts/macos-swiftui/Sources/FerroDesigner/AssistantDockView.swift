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
            } else {
                sharedDock(palette: p, tokens: tokens)
            }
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
        let messagesByID = Dictionary(uniqueKeysWithValues: store.messages.map { ($0.id, $0) })
        let displayedMessages: [FerroChatMessage] = drawerFilter == 2
            ? []
            : store.messages.map { $0.toFerroChatMessage() }
        let approvalItems: [FerroToolApprovalItem] = store.pendingToolApproval?.toFerroApprovalItems() ?? []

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
        let sizeBinding = Binding<Double>(
            get: { isSideDocked ? panelWidth : panelHeight },
            set: { newSize in
                if isSideDocked {
                    store.workspaceLayout.assistantSideWidth = newSize
                } else {
                    store.workspaceLayout.assistantBottomHeight = newSize
                }
            }
        )

        return FerroAssistantDock(
            title: "Assistant",
            dockEdge: dockEdgeBinding,
            pinned: pinnedBinding,
            collapsed: collapsedBinding,
            size: sizeBinding,
            sizeRange: isSideDocked ? WorkspaceLayoutState.sideWidthRange : WorkspaceLayoutState.bottomHeightRange,
            defaultSize: isSideDocked ? 360 : 260,
            accessLevel: store.assistantConfig.accessMode.ferroAccessLevel,
            messages: displayedMessages,
            pendingApprovals: approvalItems,
            draft: $store.aiInput,
            placeholder: store.screen == .assetForge ? "Describe an object…" : "Ask anything…",
            isBusy: store.isBusy,
            emptyTitle: drawerFilter == 2 ? "MCP Stream" : store.effectiveConversationScopeLabel,
            emptySubtitle: drawerFilter == 2
                ? "Showing live MCP traffic only."
                : "Conversations in this scope save automatically to disk.",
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
            onSend: {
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
            },
            onStop: { store.cancelAssistant() },
            onSelectStarterPrompt: { prompt in
                if prompt.hasPrefix("/") {
                    store.handleAssistantSlashCommand(prompt)
                } else {
                    store.aiInput = prompt
                    store.submitAssistantPrompt()
                }
            },
            onExportMarkdown: { markdown in
                saveMarkdownExport(markdown)
            },
            onClear: { store.clearAssistantThread() },
            onCopyMessage: { msg in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(msg.bodyMarkdown, forType: .string)
            },
            onRegenerate: { msg in
                store.regenerateAssistantMessage(messageID: msg.id)
            },
            onFeedback: { msg, fb in
                let slug: String?
                switch fb {
                case .up: slug = "up"
                case .down: slug = "down"
                case .none: slug = nil
                }
                store.setAssistantMessageFeedback(messageID: msg.id, feedback: slug)
            },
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
                if !store.stagedRepoPatches.isEmpty {
                    stagedPatchesButton(palette: p)
                }
            },
            messageAttachment: { ferroMsg in
                if let orig = messagesByID[ferroMsg.id], let prop = orig.proposal {
                    ProposalCardView(
                        store: store,
                        proposal: prop,
                        palette: p,
                        onInspectPatch: { patch, isPersisted in
                            if isPersisted {
                                previewPatch = nil
                                selectedStagedPatchID = patch.id
                            } else {
                                previewPatch = patch
                                selectedStagedPatchID = patch.id
                            }
                            showStagedPatchesSheet = true
                        }
                    )
                }
            },
            trailingFeed: {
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
                                        .foregroundStyle(Color(rgb: p.accent))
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
            },
            composerLeadingSlot: { EmptyView() },
            composerTrailingSlot: { EmptyView() }
        )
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
                    .foregroundStyle(Color(rgb: p.accent))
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
        for group in store.providerGroups {
            if let model = group.models.first(where: { $0.id == opt.id }) {
                store.selectModel(model)
                return
            }
        }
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
