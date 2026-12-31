import CryptoKit
import Foundation

/// One DESIGN.md file a library offers.
public struct DesignMarkdownLibraryEntry: Equatable, Sendable, Identifiable {
    /// The name people use for it, such as `linear.app`.
    public let id: String
    public let url: URL
    /// The SHA-256 of the file as lowercase hex, or empty when the library lists none.
    public let sha256: String

    public init(id: String, url: URL, sha256: String) {
        self.id = id
        self.url = url
        self.sha256 = sha256
    }

    static func sha256(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

public enum DesignMarkdownLibraryProblem: Error, LocalizedError, Equatable, Sendable {
    case unreadableIndex
    case unknownDesign(String, suggestions: [String])
    case untrustedAddress(String)
    case checksumMismatch(String)
    case tooLarge(String)
    case unreadableFile(String)

    public var errorDescription: String? {
        switch self {
        case .unreadableIndex:
            return "The design library's list could not be read. Try again later, or give the file by path."
        case .unknownDesign(let name, let suggestions):
            let hint = suggestions.isEmpty ? "" : " Close matches: \(suggestions.joined(separator: ", "))."
            return "The library has no design named \(name).\(hint)"
        case .untrustedAddress(let address):
            return "\(address) is outside the design library, so it was not fetched."
        case .checksumMismatch(let name):
            return "The file for \(name) is not the one the library lists, so it was not used."
        case .tooLarge(let name):
            return "The file for \(name) is larger than a DESIGN.md file should be, so it was not used."
        case .unreadableFile(let name):
            return "The file for \(name) is not text, so it was not used."
        }
    }
}

/// A source of DESIGN.md files that can be listed and fetched by name.
public protocol DesignMarkdownLibrary: Sendable {
    func entries() async throws -> [DesignMarkdownLibraryEntry]
    func text(of entry: DesignMarkdownLibraryEntry) async throws -> String
}

public extension DesignMarkdownLibrary {
    /// The entry a name means: the exact name, the name without regard to case, or the one name that starts with it.
    func entry(named name: String) async throws -> DesignMarkdownLibraryEntry {
        let all = try await entries()
        let wanted = name.trimmingCharacters(in: .whitespaces).lowercased()
        if let exact = all.first(where: { $0.id == name }) ?? all.first(where: { $0.id.lowercased() == wanted }) { return exact }
        let starting = all.filter { $0.id.lowercased().hasPrefix(wanted) }
        if starting.count == 1, !wanted.isEmpty { return starting[0] }
        let close = starting.isEmpty ? all.matching(wanted) : starting
        throw DesignMarkdownLibraryProblem.unknownDesign(name, suggestions: close.prefix(5).map(\.id))
    }
}

public extension Array where Element == DesignMarkdownLibraryEntry {
    /// Entries whose name contains the text, without regard to case. Empty text matches all.
    func matching(_ query: String) -> [DesignMarkdownLibraryEntry] {
        let wanted = query.trimmingCharacters(in: .whitespaces).lowercased()
        return wanted.isEmpty ? self : filter { $0.id.lowercased().contains(wanted) }
    }
}

/// The public library at getdesign.md. Its list needs no account.
public struct PublicDesignMarkdownLibrary: DesignMarkdownLibrary {
    public typealias Loader = @Sendable (URL) async throws -> Data

    public static let publicIndexURL = URL(string: "https://getdesign.md/.well-known/agent-skills/index.json")!
    private static let largestFile = 1_048_576

    private let indexURL: URL
    private let load: Loader

    public init(indexURL: URL = PublicDesignMarkdownLibrary.publicIndexURL, load: @escaping Loader = PublicDesignMarkdownLibrary.loadOverHTTPS) {
        self.indexURL = indexURL
        self.load = load
    }

    public static let loadOverHTTPS: Loader = { url in
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("ferro-designer", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    private struct Index: Decodable {
        struct Skill: Decodable {
            let name: String
            let type: String?
            let url: String
            let sha256: String?
        }

        let skills: [Skill]
    }

    public func entries() async throws -> [DesignMarkdownLibraryEntry] {
        let data = try await load(indexURL)
        guard let index = try? JSONDecoder().decode(Index.self, from: data) else {
            throw DesignMarkdownLibraryProblem.unreadableIndex
        }
        return index.skills.compactMap { skill -> DesignMarkdownLibraryEntry? in
            guard skill.type == "design-system", skill.name.hasSuffix("/DESIGN"),
                  let url = URL(string: skill.url), isInLibrary(url) else { return nil }
            let digest = (skill.sha256 ?? "").lowercased()
            return DesignMarkdownLibraryEntry(
                id: String(skill.name.dropLast("/DESIGN".count)), url: url,
                sha256: digest.hasPrefix("sha256-") ? String(digest.dropFirst("sha256-".count)) : digest
            )
        }
    }

    public func text(of entry: DesignMarkdownLibraryEntry) async throws -> String {
        guard isInLibrary(entry.url) else { throw DesignMarkdownLibraryProblem.untrustedAddress(entry.url.absoluteString) }
        let data = try await load(entry.url)
        guard data.count <= Self.largestFile else { throw DesignMarkdownLibraryProblem.tooLarge(entry.id) }
        if !entry.sha256.isEmpty, DesignMarkdownLibraryEntry.sha256(of: data) != entry.sha256 {
            throw DesignMarkdownLibraryProblem.checksumMismatch(entry.id)
        }
        guard let text = String(data: data, encoding: .utf8) else { throw DesignMarkdownLibraryProblem.unreadableFile(entry.id) }
        return text
    }

    /// Files are fetched only over HTTPS and only from the host that serves the list.
    private func isInLibrary(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host?.lowercased() == indexURL.host?.lowercased() && url.user == nil
    }
}
