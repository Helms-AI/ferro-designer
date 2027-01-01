import Foundation

/// What the top bar's one MCP Stream button shows. The button is the only control in the bar
/// that opens the drawer, so the unread count, the pause and the latest notice all live on it.
public struct McpStreamButton: Equatable, Sendable {
    public static let label = "MCP Stream"
    private static let highestCount = 99

    public let isOpen: Bool
    public let writesPaused: Bool
    /// The unread count as text, while the drawer is closed and there is something unread.
    public let unreadLabel: String?
    public let title: String
    public let help: String

    public init(isOpen: Bool, unreadCount: Int, latestNotice: String?, writesPaused: Bool) {
        self.isOpen = isOpen
        self.writesPaused = writesPaused
        if isOpen || unreadCount <= 0 {
            unreadLabel = nil
        } else {
            unreadLabel = unreadCount > Self.highestCount ? "\(Self.highestCount)+" : "\(unreadCount)"
        }
        title = unreadLabel.map { "\(Self.label) (\($0))" } ?? Self.label

        var sentences = [isOpen ? "Hide the \(Self.label)." : "Show the \(Self.label)."]
        if writesPaused {
            sentences.append("External writes are paused.")
        }
        let notice = latestNotice?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !notice.isEmpty {
            sentences.append("Latest: \(notice)")
        }
        help = sentences.joined(separator: " ")
    }
}

/// Shortens a name in the middle, so its start and its end both stay readable.
public enum MiddleTruncation {
    private static let ellipsis = "…"

    /// `text` when it has at most `limit` characters. Otherwise its start, an ellipsis and its
    /// end, `limit` characters in all, or fewer when a space falls at the cut.
    public static func fit(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        let kept = max(2, limit - 1)
        let head = text.prefix((kept + 1) / 2)
        let tail = text.suffix(kept / 2)
        return head.trimmingCharacters(in: .whitespaces) + ellipsis + tail.trimmingCharacters(in: .whitespaces)
    }
}

/// How much the top bar shows. The bar uses the first density that fits the window, so the four
/// workspace tabs always keep their whole titles on one line.
public enum TopBarDensity: CaseIterable, Equatable, Sendable {
    /// Everything.
    case regular
    /// No brand name, and shorter names.
    case compact
    /// The names at their shortest.
    case narrow
    /// The MCP Stream button and the GitHub menu as icons.
    case tight

    /// The most characters of a project or design system name that the bar shows.
    public var nameLimit: Int {
        switch self {
        case .regular: return 28
        case .compact: return 18
        case .narrow, .tight: return 12
        }
    }

    /// Whether the brand shows its name beside its mark. The name is the first thing to go,
    /// because it is the one thing in the bar that nobody has to read.
    public var showsBrandName: Bool {
        self == .regular
    }

    /// Whether the GitHub menu shows the account name beside its icon.
    public var showsAccountName: Bool {
        self != .tight
    }

    /// Whether the MCP Stream button shows its title beside its icon.
    public var showsStreamTitle: Bool {
        self != .tight
    }

    public func name(_ full: String) -> String {
        MiddleTruncation.fit(full, limit: nameLimit)
    }
}

extension StudioStore {
    public var mcpStreamButton: McpStreamButton {
        McpStreamButton(
            isOpen: isMcpStreamDrawerOpen,
            unreadCount: unreadMcpEventCount,
            latestNotice: lastLiveSyncNotice,
            writesPaused: policy.pauseExternalMcpWrites
        )
    }
}
