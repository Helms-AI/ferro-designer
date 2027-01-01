import Foundation

extension PortableTheme {
    public init(reading bytes: Data) throws {
        guard bytes.count <= Self.byteLimit else { throw ThemeIssue("The theme exceeds 256 KB.") }
        let decoder = JSONDecoder()
        let value = try decoder.decode(ThemePayload.self, from: bytes)
        // Codable ignores extra fields. Reject any data lost in the typed round trip.
        guard try decoder.decode(ToolValue.self, from: bytes) == ToolValue(encoding: value) else {
            throw ThemeIssue("Unexpected theme fields.")
        }
        try self.init(payload: value)
    }

    /// The same projection drives the sheet specimen and the editor's shared appearance.
    public var palettes: [ThemePalette] {
        payload.variants.map { variant in
            let base = ThemePalette.resolve(variant.base)
            let values = (try? variant.resolved()) ?? [:] // Already validated on construction.
            func color(_ key: String, _ fallback: PaletteRGB) -> PaletteRGB {
                guard let hex = values[key]?.string else { return fallback }
                return PaletteRGB(hex: hex)
            }
            return ThemePalette(
                id: base.id, name: payload.name, isDark: base.isDark,
                bgCanvas: color("bg_canvas", base.bgCanvas), bgSurface: color("bg_surface", base.bgSurface),
                bgElevated: color("bg_elevated", base.bgElevated),
                borderSubtle: color("border_subtle", color("border_row", base.borderSubtle)),
                borderStrong: color("border_strong", base.borderStrong),
                textPrimary: color("text_primary", base.textPrimary), textSecondary: color("text_secondary", base.textSecondary),
                textMuted: color("text_muted", base.textMuted), accent: color("accent", base.accent),
                accentFg: color("accent_fg", base.accentFg), success: color("success", base.success),
                warning: color("warning", base.warning), danger: color("danger", base.danger),
                radiusSm: values["radius_sm"].flatMap { Int($0.string) }.map { CGFloat($0) } ?? base.radiusSm
            )
        }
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

    public func palette(systemDark: Bool) throws -> ThemePalette? {
        guard let saved = try appearance() else { return nil }
        let mode = ThemeVariant(rawValue: saved.mode.rawValue) ?? (systemDark ? .dark : .light)
        if let builtin = ThemePaletteID(rawValue: saved.theme) {
            if mode.themeBases.contains(builtin) { return ThemePalette.resolve(builtin) }
            switch mode {
            case .dark: return ThemePalette.resolve(builtin == .cobaltLight ? .cobalt : builtin == .paper ? .obsidian : .ferro)
            case .light: return ThemePalette.resolve(builtin == .cobalt ? .cobaltLight : builtin == .obsidian ? .paper : .ferroLight)
            case .highContrast: return ThemePalette.resolve(.highContrast)
            }
        }
        let parts = saved.theme.components(separatedBy: ".")
        guard parts.count == 2, parts.allSatisfy(PortableTheme.validID) else { throw ThemeIssue("Invalid installed theme name.") }
        let path = directory.appending(path: "themes").appending(component: saved.theme + ".ferro-theme.json")
        let package = try PortableTheme(reading: read(path))
        guard package.payload.id == parts[1] else { throw ThemeIssue("The installed theme ID does not match its file.") }
        let index = package.payload.variants.firstIndex { $0.mode == mode } ?? 0
        return package.palettes[index]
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
