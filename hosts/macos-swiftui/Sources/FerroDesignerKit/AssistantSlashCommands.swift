import Foundation

/// A command the assistant's composer offers after "/".
public struct AssistantSlashCommand: Identifiable, Equatable, Sendable {
    public let id: String
    /// What the person types, such as "/audit".
    public let command: String
    /// One line that says what it does, shown beside the command.
    public let summary: String

    public init(id: String, command: String, summary: String) {
        self.id = id
        self.command = command
        self.summary = summary
    }
}

public extension StudioStore {
    /// Every command the composer offers, in the order it lists them.
    static let assistantSlashCommands: [AssistantSlashCommand] = [
        AssistantSlashCommand(id: "design-page", command: "/design-page", summary: "Design the page on show with its components"),
        AssistantSlashCommand(id: "audit", command: "/audit", summary: "Audit contrast, guardrails, and repo drift"),
        AssistantSlashCommand(id: "components", command: "/components", summary: "Jump to Design System components"),
        AssistantSlashCommand(id: "palette", command: "/palette", summary: "List available studio palettes"),
        AssistantSlashCommand(id: "export", command: "/export", summary: "Export transcript as Markdown"),
        AssistantSlashCommand(id: "clear", command: "/clear", summary: "Clear the active conversation"),
        AssistantSlashCommand(id: "help", command: "/help", summary: "Show available commands and tool parity")
    ]

    /// The starter prompt of App Designer that starts the same run as `/design-page`.
    static let designPageStarter = "Design this page with its components"

    /// Starts a design run on the page the running app shows: the assistant looks at the page,
    /// says what it lacks, builds or reuses components, places them and checks the result.
    /// Without a running page it says what to do first and sends nothing to a model.
    func startDesignPageRun() {
        let subject = "The assistant designs the page that is on show."
        aiInput = ""
        guard let scope = assistantDesignScope else {
            postStudioNotice("Open App Designer on a repository of the project first. \(subject)")
            return
        }
        guard liveRepoURL != nil else {
            postStudioNotice("Run the app first. \(subject)")
            return
        }
        // The run shows in the Assistant, so it must not start behind the inspector's tab.
        appDesigner.dockPanel = .assistant
        aiInput = "Design this page with the components of \(scope.systemName)."
        submitAssistantPrompt()
    }

    /// A line from the app itself in the conversation, not from a model.
    internal func postStudioNotice(_ text: String) {
        messages.append(AssistantMessage(
            id: UUID().uuidString, isUser: false, author: "Ferro Designer", modelLabel: "System",
            text: text, timestamp: ConversationPersistenceStore.isoTimestamp()
        ))
        persistActiveConversationScope()
    }
}
