import Foundation

struct PortableStyleVariant: Codable, Equatable, Sendable {
    let mode: ThemeVariant
    let tokens: [String: ThemeScalar]
}

struct StylePayload: Codable, Equatable, Sendable {
    let schema_version: Int
    let contract_id: String
    let id: String
    let version: String
    let variants: [PortableStyleVariant]
}

/// The optional style file beside a theme. It has the theme's id and version, and the shared engine accepts it
/// in every variant.
public struct PortableStyle: Equatable, Sendable {
    static let suffix = ".ferro-style.json"
    let payload: StylePayload
    public let data: Data
    public var filename: String { payload.id + Self.suffix }
    public var json: String { String(decoding: data, as: UTF8.self) }

    init(variants: [PortableStyleVariant], for theme: PortableTheme) throws {
        payload = StylePayload(schema_version: 1, contract_id: "@ferro/theme-style@1", id: theme.payload.id,
                               version: theme.payload.version, variants: variants)
        data = try PortableTheme.encode(payload)
        if let refusal = try Self.refusal(of: data, in: variants.map(\.mode), for: theme) { throw ThemeIssue(refusal.reason) }
    }

    /// Opens a style that belongs to `theme`. One that fails for contrast opens too, so that a person can correct it.
    public init(file: URL, for theme: PortableTheme) throws {
        let bytes = try PortableTheme.bytes(of: file, suffix: Self.suffix)
        let modes = theme.payload.variants.map(\.mode)
        if let refusal = try Self.refusal(of: bytes, in: modes, for: theme), refusal.status != .contrastFailed {
            throw ThemeIssue(refusal.reason)
        }
        payload = try JSONDecoder().decode(StylePayload.self, from: bytes)
        data = try PortableTheme.encode(payload)
    }

    /// Where the style of a theme file is: `ada.midnight.ferro-style.json` beside `ada.midnight.ferro-theme.json`.
    public static func location(beside theme: URL) -> URL {
        let name = theme.lastPathComponent
        let stem = name.hasSuffix(PortableTheme.suffix) ? String(name.dropLast(PortableTheme.suffix.count)) : name
        return theme.deletingLastPathComponent().appending(component: stem + suffix)
    }

    /// The engine's answer for the first variant that it refuses.
    private static func refusal(of style: Data, in modes: [ThemeVariant], for theme: PortableTheme) throws -> ThemeStyleSnapshot? {
        for mode in modes {
            let result = try theme.styleSnapshot(mode, style: style)
            switch result.status {
            case .applied, .none: continue
            case .mismatch, .invalid, .contrastFailed: return result
            }
        }
        return nil
    }
}

extension PortableTheme {
    /// Resolves a style on this theme through the same engine as an installed one.
    func styleSnapshot(_ variant: ThemeVariant, style: Data) throws -> ThemeStyleSnapshot {
        guard let mode = SharedAppearance.Mode(rawValue: variant.rawValue) else { throw ThemeIssue("Unknown variant.") }
        let prefs = SharedAppearance(theme: "local." + payload.id, mode: mode)
        return try ThemeEngine.style(prefs, source: data, style: style, systemDark: variant != .light)
    }

    /// Reads a file that a person chose, without following a link.
    static func bytes(of file: URL, suffix: String) throws -> Data {
        guard file.isFileURL, file.lastPathComponent.hasSuffix(suffix) else { throw ThemeIssue("Choose a local \(suffix) file.") }
        let attributes = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard attributes.isRegularFile == true, attributes.isSymbolicLink != true else { throw ThemeIssue("Choose a regular file.") }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        return try handle.read(upToCount: byteLimit + 1) ?? Data()
    }
}

public struct ThemeExport: Equatable, Sendable {
    public let package: PortableTheme
    /// The style file. Nil when no value sets a style token, or when the engine refuses the style.
    public let style: PortableStyle?
    /// Why the engine refuses the style. The theme is complete without it.
    public let styleRefusal: String?
    /// Stored values that are in neither file, with the reason for each.
    public let omissions: [ThemeOmission]

    /// Saves the theme, and its style beside it.
    public func write(to destination: URL) throws {
        try package.write(to: destination)
        try style?.data.write(to: PortableStyle.location(beside: destination), options: .atomic)
    }
}
