import SwiftUI
import FerroDesignerKit
import FerroUIKit
import FerroUIAssistant

extension ThemePalette {
    var ferroThemeTokens: FerroThemeTokens {
        FerroThemeTokens(
            bgCanvas: bgCanvas.ferroRgb,
            bgSurface: bgSurface.ferroRgb,
            bgElevated: bgElevated.ferroRgb,
            borderSubtle: borderSubtle.ferroRgb,
            borderStrong: borderStrong.ferroRgb,
            textPrimary: textPrimary.ferroRgb,
            textSecondary: textSecondary.ferroRgb,
            textMuted: textMuted.ferroRgb,
            accent: accent.ferroRgb,
            accentFg: accentFg.ferroRgb,
            success: success.ferroRgb,
            warning: warning.ferroRgb,
            danger: danger.ferroRgb,
            radiusSm: Double(radiusSm),
            isDark: isDark,
            accentText: accentText.ferroRgb
        )
    }
}

extension PaletteRGB {
    var ferroRgb: FerroRgb {
        FerroRgb(r: UInt8(clamping: r), g: UInt8(clamping: g), b: UInt8(clamping: b))
    }
}

extension AssistantDockEdge {
    var ferroDockEdge: FerroDockEdge {
        switch self {
        case .bottom: return .bottom
        case .left: return .left
        case .right: return .right
        }
    }
}

extension FerroDockEdge {
    var designerDockEdge: AssistantDockEdge {
        switch self {
        case .bottom: return .bottom
        case .left: return .left
        case .right: return .right
        }
    }
}

extension AssistantAccessMode {
    var ferroAccessLevel: FerroExecutionAccessLevel {
        switch self {
        case .unrestricted: return .unrestricted
        case .workspace: return .workspace
        case .readOnly: return .readOnly
        }
    }
}

extension AssistantMessage {
    func toFerroChatMessage() -> FerroChatMessage {
        let header: String
        if modelLabel.isEmpty {
            header = author
        } else if author.isEmpty || modelLabel.hasPrefix(author) {
            header = modelLabel
        } else {
            header = "\(author) · \(modelLabel)"
        }

        let mappedTraces = toolTraces.map { trace in
            FerroChatToolTrace(
                id: trace.id,
                toolName: trace.toolName,
                status: FerroToolStatus.parse(trace.status),
                durationMs: UInt32(max(0, trace.durationMs)),
                inputJSON: trace.inputJSON,
                outputJSON: trace.outputJSON
            )
        }

        let mappedCitations = citations.map { citation in
            FerroCitationItem(
                id: citation.id,
                index: UInt32(max(0, citation.index)),
                label: citation.label,
                sourcePath: citation.sourcePath,
                excerpt: citation.excerpt,
                url: citation.url ?? ""
            )
        }

        let mappedFeedback: FerroMessageFeedback
        switch feedback?.lowercased() {
        case "up": mappedFeedback = .up
        case "down": mappedFeedback = .down
        default: mappedFeedback = .none
        }

        let mappedStreamState: FerroStreamState
        switch streamState {
        case "thinking": mappedStreamState = .thinking
        case "streaming": mappedStreamState = .streaming
        case "cancelled": mappedStreamState = .cancelled
        case "error": mappedStreamState = .error
        default: mappedStreamState = .complete
        }

        return FerroChatMessage(
            id: id,
            role: isUser ? .user : .assistant,
            author: header,
            // The saved time is UTC. The conversation shows it in the person's own time.
            timestamp: MessageTimeLabel().text(for: timestamp),
            bodyMarkdown: text,
            modelLabel: modelLabel,
            streamState: mappedStreamState,
            streaming: isStreaming,
            thinkingMarkdown: thinkingText ?? "",
            thinkingMs: UInt32(max(0, thinkingMs)),
            toolCalls: mappedTraces,
            citations: mappedCitations,
            latencyMs: UInt32(max(0, latencyMs ?? 0)),
            errorMessage: errorMessage ?? "",
            feedback: mappedFeedback
        )
    }
}

extension PendingToolApproval {
    func toFerroApprovalItems() -> [FerroToolApprovalItem] {
        calls.enumerated().map { index, call in
            let title = StudioCapabilityCatalog.descriptor(mcpToolName: call.name)?.summary ?? call.name
            let args = call.arguments.values.keys.sorted().map { key in
                FerroToolApprovalArg(key: key, value: call.arguments.values[key]?.textValue ?? "")
            }
            return FerroToolApprovalItem(
                id: "\(id)-\(index)-\(call.name)",
                title: title,
                toolName: call.name,
                arguments: args
            )
        }
    }
}

extension StudioStore {
    var designerSlashCommands: [FerroSlashCommand] {
        StudioStore.assistantSlashCommands.map { FerroSlashCommand(id: $0.id, command: $0.command, description: $0.summary) }
    }

    /// Auto first, then each provider's models under the provider's name.
    var composerModelOptions: [FerroComposerOption] {
        assistantModelMenu.map { entry in
            FerroComposerOption(
                id: entry.id,
                label: entry.label,
                detail: entry.detail,
                tag: entry.detail,
                group: entry.provider,
                isActive: entry.isChosen
            )
        }
    }

    /// The effort levels the chosen model lists. Auto, and a model that lists none, show no effort menu.
    var composerEffortOptions: [FerroComposerOption] {
        selectedModelEffortOptions.map { eff in
            FerroComposerOption(
                id: eff,
                label: AssistantModelRun.effortLabel(eff),
                isActive: eff == aiEffort
            )
        }
    }

    var composerModeOptions: [FerroComposerOption] {
        ExecutionMode.allCases.map { mode in
            FerroComposerOption(
                id: mode.rawValue,
                label: mode.label,
                isActive: mode == executionMode
            )
        }
    }
}
