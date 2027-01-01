import Foundation

/// A place outside the studio where the assistant can look up design references during a turn.
public struct DesignSource: Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    /// The name of the MCP server as the harness lists it.
    public let serverName: String
    /// What it offers and when to use it, as one or two sentences.
    public let offers: String

    public init(id: String, name: String, serverName: String, offers: String) {
        self.id = id
        self.name = name
        self.serverName = serverName
        self.offers = offers
    }
}

/// The design sources the studio knows, matched against the MCP servers a harness has.
public enum DesignSourceCatalog {
    private struct Entry {
        let id: String
        let name: String
        let offers: String
    }

    private static let entries = [
        Entry(id: "mobbin", name: "Mobbin", offers: "screens and flows of real apps."),
        Entry(id: "getdesign", name: "getdesign.md", offers: "brand designs beyond the free library. Each use spends the person's credits, so use it only when asked."),
        Entry(id: "figma", name: "Figma", offers: "the person's own Figma files.")
    ]

    /// The known sources among a harness's MCP servers, in catalog order. Case does not matter.
    public static func connected(among serverNames: [String]) -> [DesignSource] {
        entries.compactMap { entry in
            serverNames.first { $0.lowercased() == entry.id }.map {
                DesignSource(id: entry.id, name: entry.name, serverName: $0, offers: entry.offers)
            }
        }
    }

    /// The lines that tell the model which sources it has and how to record what it used.
    static func instruction(for sources: [DesignSource]) -> String {
        (["Design sources you can use in this turn:",
          "- The public DESIGN.md library: design_md_library lists brand designs and design_md_apply applies one. It costs nothing."]
            + sources.map { "- \($0.name), through the MCP server \($0.serverName): \($0.offers)" }
            + ["Look at references before you choose a direction. Record each reference you rely on with ds_reference_attach."])
            .joined(separator: "\n")
    }
}

/// The web address of a reference, as the studio stores and shows it.
enum DesignReferenceLink {
    /// The address without the campaign tags (`utm_…`) a source adds for its own statistics.
    static func withoutCampaignTags(_ url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false), let items = components.queryItems else {
            return url.absoluteString
        }
        let kept = items.filter { !$0.name.lowercased().hasPrefix("utm_") }
        guard kept.count < items.count else { return url.absoluteString }
        components.queryItems = kept.isEmpty ? nil : kept
        return components.string ?? url.absoluteString
    }
}
