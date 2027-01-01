import Foundation

extension PortableTheme {
    public init(reading bytes: Data) throws {
        guard bytes.count <= Self.byteLimit else { throw ThemeIssue("The theme exceeds 256 KB.") }
        try ThemeEngine.validate(bytes)
        let decoder = JSONDecoder()
        let value = try decoder.decode(ThemePayload.self, from: bytes)
        // Codable ignores extra fields. Reject any data lost in the typed round trip.
        guard try decoder.decode(ToolValue.self, from: bytes) == ToolValue(encoding: value) else {
            throw ThemeIssue("Unexpected theme fields.")
        }
        try self.init(payload: value)
    }

    public init(file: URL) throws {
        guard file.isFileURL, file.lastPathComponent.hasSuffix(".ferro-theme.json") else {
            throw ThemeIssue("Choose a local .ferro-theme.json file.")
        }
        let attributes = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard attributes.isRegularFile == true, attributes.isSymbolicLink != true else {
            throw ThemeIssue("Choose a regular file.")
        }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        try self.init(reading: handle.read(upToCount: Self.byteLimit + 1) ?? Data())
    }

    /// Preview each variant through the same engine as an installed theme.
    public var palettes: [ThemePalette] {
        payload.variants.compactMap { variant in
            guard let mode = SharedAppearance.Mode(rawValue: variant.mode.rawValue) else { return nil }
            let prefs = SharedAppearance(theme: "local." + payload.id, mode: mode)
            return try? ThemeEngine.snapshot(prefs, source: data, systemDark: mode != .light).palette(base: variant.base)
        }
    }
}

extension ThemeSnapshot {
    func palette(base: ThemePaletteID?) throws -> ThemePalette {
        let fallback = mode.themeBases.first ?? .ferro
        let paletteID = ThemePaletteID(rawValue: id) ?? base ?? fallback
        func color(_ key: String) throws -> PaletteRGB {
            guard case let .text(hex) = tokens[key] else { throw ThemeIssue("Missing color in theme snapshot.") }
            return PaletteRGB(hex: hex)
        }
        guard case let .integer(radius) = tokens["radius_sm"] else { throw ThemeIssue("Missing theme radius.") }
        return try ThemePalette(
            id: paletteID, name: name, isDark: mode != .light,
            bgCanvas: color("bg_canvas"), bgSurface: color("bg_surface"), bgElevated: color("bg_elevated"),
            borderSubtle: color("border_subtle"), borderStrong: color("border_strong"),
            textPrimary: color("text_primary"), textSecondary: color("text_secondary"), textMuted: color("text_muted"),
            accent: color("accent"), accentFg: color("accent_fg"), success: color("success"),
            warning: color("warning"), danger: color("danger"), radiusSm: CGFloat(radius)
        )
    }
}

struct SharedAppearance: Codable {
    enum Mode: String, Codable { case system, dark, light, highContrast = "high-contrast" }
    enum Density: String, Codable { case compact, comfortable, touch }
    enum Motion: String, Codable { case system, reduced, full }

    var schema_version = 1
    var theme: String
    var mode: Mode
    var density: Density = .comfortable
    var motion: Motion = .system
    var revision = 1
}

public struct SharedThemeHome: Sendable {
    private let directory: URL
    private var file: URL { directory.appending(component: "appearance.json") }

    init(directory: URL) { self.directory = directory }

    public static var configured: SharedThemeHome? {
        if let path = ProcessInfo.processInfo.environment["FERRO_THEME_HOME"] {
            guard path.hasPrefix("/"), path != "/" else { return nil }
            return SharedThemeHome(directory: URL(fileURLWithPath: path, isDirectory: true))
        }
        return SharedThemeHome(directory: FileManager.default.homeDirectoryForCurrentUser.appending(path: ".config/ferro/ui/theme"))
    }

    private func read(_ url: URL) throws -> Data {
        let attrs = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard attrs.isRegularFile == true, attrs.isSymbolicLink != true, let size = attrs.fileSize,
              size <= PortableTheme.byteLimit, url.resolvingSymlinksInPath().path.hasPrefix(directory.resolvingSymlinksInPath().path + "/")
        else { throw ThemeIssue("Invalid shared theme file.") }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try handle.read(upToCount: PortableTheme.byteLimit + 1) ?? Data()
    }

    private func appearance() throws -> SharedAppearance? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let saved = try JSONDecoder().decode(SharedAppearance.self, from: read(file))
        guard saved.schema_version == 1, (0..<Int.max).contains(saved.revision) else {
            throw ThemeIssue("Unsupported appearance preferences.")
        }
        return saved
    }

    public func palette(systemDark: Bool, highContrast: Bool = false, reducedMotion: Bool = false) throws -> ThemePalette? {
        guard let saved = try appearance() else { return nil }
        var source = Data()
        if ThemePaletteID(rawValue: saved.theme) == nil {
            let parts = saved.theme.components(separatedBy: ".")
            guard parts.count == 2, parts.allSatisfy(PortableTheme.validID) else {
                throw ThemeIssue("Invalid installed theme name.")
            }
            let path = directory.appending(path: "themes").appending(component: saved.theme + ".ferro-theme.json")
            source = try read(path)
            guard !source.isEmpty else { throw ThemeIssue("Empty theme file.") }
        }
        let result = try ThemeEngine.snapshot(saved, source: source, systemDark: systemDark, highContrast: highContrast,
                                              reducedMotion: reducedMotion)
        let base = source.isEmpty ? nil : try JSONDecoder().decode(ThemePayload.self, from: source)
            .variants.first(where: { $0.mode == result.mode })?.base
        return try result.palette(base: base)
    }

    /// Only an explicit “Use across apps” action updates the shared file.
    public func use(_ id: ThemePaletteID) throws {
        let previous = try appearance()
        let mode: SharedAppearance.Mode = id == .highContrast ? .highContrast : (ThemePalette.resolve(id).isDark ? .dark : .light)
        let next = SharedAppearance(theme: id.rawValue, mode: mode, density: previous?.density ?? .comfortable,
                                    motion: previous?.motion ?? .system, revision: (previous?.revision ?? 0) + 1)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try PortableTheme.encode(next).write(to: file, options: .atomic)
    }
}
