import SwiftUI
import AppKit
import FerroDesignerKit

// MARK: - Dockable, Pinnable & Resizable AI Assistant Dock
// Mirrors Helms-AI/ferro-ui AssistantDock (DockablePanelContainer + ConversationScopeBar + SplitterHandle + ChatThread).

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

    var body: some View {
        let p = store.activePalette
        Group {
            if isSideDocked {
                if store.aiDrawerOpen {
                    VStack(spacing: 0) {
                        headerBar(palette: p, compact: true)
                        transcriptBody(palette: p)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        composerBar(palette: p, compact: true)
                    }
                    .frame(width: panelWidth)
                    .frame(maxHeight: .infinity)
                    .background(Color(rgb: p.bgSurface))
                } else {
                    FerroEdgeTabHandle(
                        title: "Assistant",
                        count: store.messages.count,
                        vertical: true,
                        palette: p
                    ) {
                        withAnimation(.easeOut(duration: 0.16)) {
                            store.aiDrawerOpen = true
                        }
                    }
                    .padding(.vertical, 6)
                    .background(Color(rgb: p.bgCanvas))
                }
            } else {
                VStack(spacing: 0) {
                    if isExpanded {
                        headerBar(palette: p, compact: false)
                        transcriptBody(palette: p)
                            .frame(height: panelHeight)
                    }
                    composerBar(palette: p, compact: false)
                }
                .background(Color(rgb: p.bgSurface))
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

    // MARK: - Scope, Thread, Dock & Pin Header

    @ViewBuilder
    private func headerBar(palette p: ThemePalette, compact: Bool) -> some View {
        VStack(spacing: compact ? 6 : 0) {
            HStack(spacing: 8) {
                // Scope & Persisted Thread Picker
                Menu {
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

                    Section("Threads in \(scopeShortLabel)") {
                        ForEach(store.assistantThreads) { thread in
                            Button {
                                store.selectAssistantThread(id: thread.id)
                            } label: {
                                let countSuffix = thread.messages.isEmpty ? "" : " (\(thread.messages.count))"
                                if thread.id == store.activeAssistantThreadID {
                                    Label("\(thread.title)\(countSuffix)", systemImage: "checkmark")
                                } else {
                                    Text("\(thread.title)\(countSuffix)")
                                }
                            }
                        }
                    }

                    Divider()
                    Button("New Thread") {
                        _ = store.createAssistantThread()
                    }
                    if !store.messages.isEmpty {
                        Button("Clear Thread") {
                            store.clearAssistantThread()
                        }
                    }
                    if store.assistantThreads.count > 1, let activeID = store.activeAssistantThread?.id {
                        Button("Delete Thread", role: .destructive) {
                            store.deleteAssistantThread(id: activeID)
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: store.effectiveConversationScope.isGlobal ? "globe" : "folder")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color(rgb: p.textMuted))
                        Text(compact ? activeThreadTitle : "\(scopeShortLabel) · \(activeThreadTitle)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color(rgb: p.textPrimary))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: compact ? 150 : 240, alignment: .leading)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(Color(rgb: p.textMuted))
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color(rgb: p.bgElevated))
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                }
                .menuStyle(.borderlessButton)
                .frame(minWidth: 64, maxWidth: compact ? 150 : 240, alignment: .leading)
                .layoutPriority(0)

                if !compact {
                    filterStrip(palette: p)
                }

                Spacer(minLength: 4)

                if !compact && !store.stagedRepoPatches.isEmpty {
                    stagedPatchesButton(palette: p)
                }

                FerroExecutionAccessBadge(mode: store.assistantConfig.accessMode, palette: p) {
                    store.navigate(to: .cliMcp)
                }
                .fixedSize()
                .layoutPriority(1)

                // Dock Edge Menu
                Menu {
                    ForEach(AssistantDockEdge.allCases) { edge in
                        Button {
                            store.setAssistantDockEdge(edge)
                        } label: {
                            if edge == dockEdge {
                                Label("Dock \(edge.label)", systemImage: "checkmark")
                            } else {
                                Text("Dock \(edge.label)")
                            }
                        }
                    }
                } label: {
                    Image(systemName: dockIconName(for: dockEdge))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .frame(width: 22, height: 22)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Move assistant dock position (Bottom, Left, Right)")

                // Pin / Unpin Toggle
                Button {
                    store.toggleAssistantPinned()
                } label: {
                    Image(systemName: store.workspaceLayout.assistantPinned ? "pin.fill" : "pin")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color(rgb: store.workspaceLayout.assistantPinned ? p.accent : p.textSecondary))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help(store.workspaceLayout.assistantPinned ? "Unpin assistant (collapses when switching tabs)" : "Pin assistant open across all tabs")

                // Collapse Button
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        store.aiDrawerOpen = false
                    }
                } label: {
                    Image(systemName: dockEdge == .left ? "chevron.left" : (dockEdge == .right ? "chevron.right" : "chevron.down"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.textSecondary))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("Collapse assistant")
            }

            if compact {
                HStack(spacing: 8) {
                    filterStrip(palette: p)
                    Spacer()
                    if !store.stagedRepoPatches.isEmpty {
                        stagedPatchesButton(palette: p)
                    }
                    Button {
                        _ = store.createAssistantThread()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    }
                    .buttonStyle(.plain)
                    .help("New conversation thread")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(rgb: p.bgSurface))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
        }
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
    }

    // MARK: - Conversation Transcript

    private func transcriptBody(palette p: ThemePalette) -> some View {
        Group {
            if store.messages.isEmpty && (drawerFilter == 1 || store.mcpTrafficClusters.isEmpty) {
                VStack(spacing: 6) {
                    Text(store.effectiveConversationScopeLabel)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(rgb: p.textPrimary))
                    Text("Conversations in this scope save automatically to disk.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(rgb: p.textMuted))
                        .multilineTextAlignment(.center)
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(rgb: p.bgSurface))
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            if drawerFilter != 2 {
                                ForEach(store.messages) { msg in
                                    HStack {
                                        if msg.isUser { Spacer(minLength: isSideDocked ? 20 : 80) }
                                        VStack(alignment: msg.isUser ? .trailing : .leading, spacing: 5) {
                                            Text(messageHeaderText(msg))
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(Color(rgb: p.textMuted))
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                            Text(msg.text)
                                                .font(.system(size: 12.5))
                                                .foregroundStyle(Color(rgb: p.textPrimary))
                                                .textSelection(.enabled)
                                                .padding(10)
                                                .background(msg.isUser ? Color(rgb: p.bgElevated) : Color(rgb: p.bgCanvas))
                                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                                                .clipShape(RoundedRectangle(cornerRadius: 8))

                                            if let prop = msg.proposal {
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
                                        }
                                        if !msg.isUser { Spacer(minLength: isSideDocked ? 20 : 80) }
                                    }
                                    .id(msg.id)
                                }
                            }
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
                                    .id("mcp-\(cluster.id)")
                                }
                            }
                        }
                        .padding(12)
                    }
                    .onChange(of: store.pendingToolApproval?.id) { _, id in
                        // The card takes room from the list, so bring the request back into view.
                        if id != nil, let lastID = store.messages.last?.id {
                            DispatchQueue.main.async { proxy.scrollTo(lastID, anchor: .bottom) }
                        }
                    }
                    .onChange(of: store.messages.count) { _, _ in
                        if let lastID = store.messages.last?.id {
                            withAnimation(.easeOut(duration: 0.15)) {
                                proxy.scrollTo(lastID, anchor: .bottom)
                            }
                        }
                    }
                }
                .background(Color(rgb: p.bgSurface))

                if let approval = store.pendingToolApproval {
                    ToolApprovalCard(store: store, approval: approval, palette: p)
                        .padding(12)
                        .fixedSize(horizontal: false, vertical: true)
                        .background(Color(rgb: p.bgSurface))
                }
            }
        }
    }

    // MARK: - Responsive Composer Bar (Wide Bottom vs Narrow Side Rail)

    @ViewBuilder
    private func composerBar(palette p: ThemePalette, compact: Bool) -> some View {
        Group {
            if compact {
                VStack(spacing: 8) {
                    TextField(
                        "",
                        text: $store.aiInput,
                        prompt: Text(store.screen == .assetForge ? "Describe an object…" : "Ask anything…")
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color(rgb: p.bgCanvas))
                    .overlay(RoundedRectangle(cornerRadius: p.radiusSm).stroke(Color(rgb: p.borderSubtle), lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
                    .onSubmit { store.submitAssistantPrompt() }

                    HStack(spacing: 6) {
                        modelPicker(palette: p)
                        if store.screen != .assetForge {
                            executionModePicker(palette: p)
                        }
                        Spacer()
                        sendOrStopButton(palette: p)
                    }
                }
            } else {
                HStack(spacing: 10) {
                    Button {
                        withAnimation(.easeOut(duration: 0.18)) {
                            store.aiDrawerOpen.toggle()
                        }
                    } label: {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.up")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color(rgb: hasDrawerContent ? p.textSecondary : p.textMuted).opacity(hasDrawerContent ? 1.0 : 0.45))
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .disabled(!hasDrawerContent)
                    .help(hasDrawerContent ? (isExpanded ? "Collapse conversation" : "Expand conversation") : "No messages yet")

                    TextField(
                        "",
                        text: $store.aiInput,
                        prompt: Text(store.screen == .assetForge ? "Describe an object to generate…" : "Ask anything…")
                            .foregroundStyle(Color(rgb: p.textSecondary))
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color(rgb: p.textPrimary))
                    .onSubmit { store.submitAssistantPrompt() }

                    if !store.stagedRepoPatches.isEmpty && !store.aiDrawerOpen {
                        stagedPatchesButton(palette: p)
                    }

                    if !isExpanded {
                        FerroExecutionAccessBadge(mode: store.assistantConfig.accessMode, palette: p) {
                            store.navigate(to: .cliMcp)
                        }
                        Menu {
                            ForEach(AssistantDockEdge.allCases) { edge in
                                Button("Dock \(edge.label)") {
                                    store.setAssistantDockEdge(edge)
                                }
                            }
                        } label: {
                            Image(systemName: dockIconName(for: dockEdge))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                                .frame(width: 22, height: 22)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help("Dock assistant Left, Right, or Bottom")
                    }

                    modelPicker(palette: p)

                    if !store.selectedModelEffortOptions.isEmpty {
                        Menu {
                            ForEach(store.selectedModelEffortOptions, id: \.self) { eff in
                                Button(eff.capitalized) {
                                    store.setModelEffort(eff)
                                }
                            }
                        } label: {
                            Text("\(store.aiEffort.isEmpty ? "Effort" : store.aiEffort.capitalized)")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(Color(rgb: p.textSecondary))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 4)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }

                    if store.screen != .assetForge {
                        executionModePicker(palette: p)
                    }

                    sendOrStopButton(palette: p)
                }
            }
        }
        .padding(.horizontal, compact ? 10 : 14)
        .padding(.vertical, compact ? 10 : 9)
        .background(Color(rgb: p.bgSurface))
        .overlay(alignment: .top) {
            Rectangle().fill(Color(rgb: p.borderSubtle)).frame(height: 1)
        }
    }

    private func modelPicker(palette p: ThemePalette) -> some View {
        Menu {
            if store.providerGroups.isEmpty {
                Text("No harnesses detected")
            } else {
                ForEach(store.providerGroups) { group in
                    Section(group.provider) {
                        ForEach(group.models) { model in
                            Button {
                                store.selectModel(model)
                            } label: {
                                let suffix = model.tag.isEmpty ? "" : " · \(model.tag)"
                                Text("\(model.label)\(suffix)")
                            }
                        }
                    }
                }
            }
            Divider()
            Button("Refresh Harnesses") {
                Task { await store.refreshHarnesses() }
            }
        } label: {
            Text("\(store.selectedModelDisplay)")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color(rgb: p.textSecondary))
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color(rgb: p.bgElevated))
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    private func executionModePicker(palette p: ThemePalette) -> some View {
        Menu {
            ForEach(ExecutionMode.allCases) { md in
                Button {
                    store.setExecutionMode(md)
                } label: {
                    if md == store.executionMode {
                        Label(md.label, systemImage: "checkmark")
                    } else {
                        Text(md.label)
                    }
                }
            }
        } label: {
            Text(store.executionMode.label)
                .font(.system(size: 11.5, weight: store.executionMode == .director ? .semibold : .medium))
                .foregroundStyle(Color(rgb: store.executionMode == .director ? p.textPrimary : p.textSecondary))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(store.executionMode == .director ? Color(rgb: p.bgElevated) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: p.radiusSm))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    @ViewBuilder
    private func sendOrStopButton(palette p: ThemePalette) -> some View {
        if store.isBusy {
            Button {
                store.cancelAssistant()
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color(rgb: p.accentFg))
                    .frame(width: 26, height: 26)
                    .background(Color(rgb: p.accent))
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
            }
            .buttonStyle(.plain)
            .help("Stop generation")
        } else {
            Button {
                store.submitAssistantPrompt()
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color(rgb: p.accentFg))
                    .frame(width: 26, height: 26)
                    .background(Color(rgb: p.accent).opacity(store.aiInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1.0))
                    .clipShape(RoundedRectangle(cornerRadius: p.radiusSm + 2))
            }
            .buttonStyle(.plain)
            .disabled(store.aiInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func dockIconName(for edge: AssistantDockEdge) -> String {
        switch edge {
        case .bottom: return "rectangle.bottomthird.inset.filled"
        case .left: return "rectangle.leadingthird.inset.filled"
        case .right: return "rectangle.trailingthird.inset.filled"
        }
    }

    private func messageHeaderText(_ msg: AssistantMessage) -> String {
        if msg.modelLabel.isEmpty { return msg.author }
        if msg.author.isEmpty || msg.modelLabel.hasPrefix(msg.author) {
            return msg.modelLabel
        }
        return "\(msg.author) · \(msg.modelLabel)"
    }
}
