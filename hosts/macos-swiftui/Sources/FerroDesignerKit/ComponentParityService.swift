import Foundation

// MARK: - Cross-Repo Component Parity Matrix & Scaffolder

public enum ComponentImplementationStatus: String, Codable, Equatable, Sendable {
    case implemented
    case missing
}

public struct ComponentImplementationMatch: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let repoFullName: String
    public let platformLabel: String
    public let filePath: String
    public let symbolName: String
    public let status: ComponentImplementationStatus

    public init(
        id: String? = nil,
        repoFullName: String,
        platformLabel: String,
        filePath: String,
        symbolName: String,
        status: ComponentImplementationStatus
    ) {
        self.id = id ?? "\(repoFullName):\(symbolName)"
        self.repoFullName = repoFullName
        self.platformLabel = platformLabel
        self.filePath = filePath
        self.symbolName = symbolName
        self.status = status
    }
}

public struct ComponentParityRow: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let componentName: String
    public let ferroUIControlId: String
    public let dsCatalogId: String?
    public let matches: [ComponentImplementationMatch]

    public init(
        id: String? = nil,
        componentName: String,
        ferroUIControlId: String,
        dsCatalogId: String?,
        matches: [ComponentImplementationMatch]
    ) {
        self.id = id ?? componentName
        self.componentName = componentName
        self.ferroUIControlId = ferroUIControlId
        self.dsCatalogId = dsCatalogId
        self.matches = matches
    }
}

public struct ComponentScaffoldPreview: Equatable, Sendable {
    public let repoFullName: String
    public let relativePath: String
    public let language: String
    public let content: String
    public let fileAlreadyExists: Bool

    public init(
        repoFullName: String,
        relativePath: String,
        language: String,
        content: String,
        fileAlreadyExists: Bool
    ) {
        self.repoFullName = repoFullName
        self.relativePath = relativePath
        self.language = language
        self.content = content
        self.fileAlreadyExists = fileAlreadyExists
    }
}

public enum ComponentParityService {
    private static let scanExtensions: Set<String> = ["ferro", "swift", "tsx", "jsx", "xaml"]
    private static let excludedDirs: Set<String> = [
        ".git", "node_modules", ".build", "target", "dist", "DerivedData"
    ]

    private struct IndexedSymbol {
        let normalized: String
        let rawSymbol: String
        let filePath: String
    }

    public static func scanParity(
        designSystem: DesignSystemModel,
        repos: [LinkedRepo]
    ) -> [ComponentParityRow] {
        let clonedRepos = repos.filter { $0.localPath != nil && !($0.localPath?.isEmpty ?? true) }
        var symbolsByRepo: [String: [IndexedSymbol]] = [:]
        for repo in clonedRepos {
            if let path = repo.localPath {
                symbolsByRepo[repo.fullName] = indexSymbols(in: URL(fileURLWithPath: path, isDirectory: true))
            }
        }

        return designSystem.components.map { spec in
            let controlId = FerroUIControlMapper.controlId(for: spec)
            let dsCatalogId = FerroUIControlMapper.dsCatalogId(for: spec)
            var candidates: [String] = [normalizeSymbol(spec.name), normalizeSymbol(controlId)]
            if let dsCatalogId {
                candidates.append(normalizeSymbol(dsCatalogId))
            }
            let candidateSet = Set(candidates.filter { !$0.isEmpty })

            let matches: [ComponentImplementationMatch] = clonedRepos.map { repo in
                let symbols = symbolsByRepo[repo.fullName] ?? []
                let label = platformLabel(for: repo.platformTarget)
                if let found = symbols.first(where: { sym in
                    candidateSet.contains(sym.normalized)
                        || candidateSet.contains(sym.normalized.replacingOccurrences(of: "view", with: ""))
                        || candidateSet.contains(sym.normalized.replacingOccurrences(of: "render", with: ""))
                }) {
                    return ComponentImplementationMatch(
                        repoFullName: repo.fullName,
                        platformLabel: label,
                        filePath: found.filePath,
                        symbolName: found.rawSymbol,
                        status: .implemented
                    )
                }
                return ComponentImplementationMatch(
                    repoFullName: repo.fullName,
                    platformLabel: label,
                    filePath: "",
                    symbolName: spec.name,
                    status: .missing
                )
            }

            return ComponentParityRow(
                componentName: spec.name,
                ferroUIControlId: controlId,
                dsCatalogId: dsCatalogId,
                matches: matches
            )
        }
    }

    public static func scaffoldComponent(
        spec: ComponentSpec,
        in repo: LinkedRepo,
        designSystem: DesignSystemModel
    ) -> ComponentScaffoldPreview {
        let pascal = pascalCase(spec.name)
        let snake = snakeCase(spec.name)
        let accent = designSystem.resolvedColorHex(named: "color.accent", fallback: "#dc2626")
        let surface = designSystem.resolvedColorHex(named: "color.surface", fallback: "#131720")
        let textPrimary = designSystem.resolvedColorHex(named: "color.text.primary", fallback: "#f1f5f9")
        let radius = designSystem.prefersSquareGeometry ? "0" : "6"

        let relativePath: String
        let language: String
        let content: String

        switch repo.platformTarget {
        case "ferro-ui":
            relativePath = "src/ui/components/\(snake).ferro"
            language = "ferro"
            content = """
            // Scaffolded by Ferro Designer for \(designSystem.name) v\(designSystem.version)
            namespace ui;

            pub fn render_\(snake)(tokens: ThemeTokens) -> str {
                // Role: \(spec.roleContract) | States: \(spec.states.joined(separator: ", "))
                "<div data-component='\(spec.name)' style='background:\(surface);color:\(textPrimary);border-radius:\(radius)px'>\(spec.name)</div>"
            }
            """
        case "macos-swiftui", "swiftui", "ios-android":
            relativePath = "Sources/Components/\(pascal)View.swift"
            language = "swift"
            content = """
            // Scaffolded by Ferro Designer for \(designSystem.name) v\(designSystem.version)
            import SwiftUI

            public struct \(pascal)View: View {
                public init() {}

                public var body: some View {
                    Text("\(spec.name)")
                        .padding(12)
                        .foregroundStyle(Color(hex: "\(textPrimary)"))
                        .background(Color(hex: "\(surface)"))
                        .cornerRadius(\(radius))
                }
            }
            """
        case "windows-winui3":
            relativePath = "Controls/\(pascal).xaml"
            language = "xaml"
            content = """
            <UserControl
                x:Class="App.Controls.\(pascal)"
                xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
                xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
                <Border Background="\(surface)" CornerRadius="\(radius)" Padding="12">
                    <TextBlock Text="\(spec.name)" Foreground="\(textPrimary)" />
                </Border>
            </UserControl>
            """
        default:
            relativePath = "src/components/\(pascal).tsx"
            language = "tsx"
            content = """
            // Scaffolded by Ferro Designer for \(designSystem.name) v\(designSystem.version)
            import React from "react";

            export interface \(pascal)Props {
              className?: string;
              children?: React.ReactNode;
            }

            export function \(pascal)({ className, children }: \(pascal)Props) {
              return (
                <div
                  className={className}
                  data-role="\(spec.roleContract)"
                  style={{
                    background: "var(--color-surface, \(surface))",
                    color: "var(--color-text-primary, \(textPrimary))",
                    borderColor: "var(--color-accent, \(accent))",
                    borderRadius: "\(radius)px",
                  }}
                >
                  {children ?? "\(spec.name)"}
                </div>
              );
            }
            """
        }

        let exists: Bool
        if let localPath = repo.localPath, !localPath.isEmpty {
            let candidate = URL(fileURLWithPath: localPath, isDirectory: true).appendingPathComponent(relativePath)
            exists = FileManager.default.fileExists(atPath: candidate.path)
        } else {
            exists = false
        }

        return ComponentScaffoldPreview(
            repoFullName: repo.fullName,
            relativePath: relativePath,
            language: language,
            content: content,
            fileAlreadyExists: exists
        )
    }

    public static func writeComponentScaffold(
        _ preview: ComponentScaffoldPreview,
        repoURL: URL
    ) -> Result<URL, Error> {
        let resolvedRoot = repoURL.resolvingSymlinksInPath().standardizedFileURL
        do {
            let destURL = try PathValidator.ensureContained(
                child: resolvedRoot.appendingPathComponent(preview.relativePath),
                within: resolvedRoot
            )
            try FileManager.default.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(preview.content.utf8).write(to: destURL, options: .atomic)
            return .success(destURL)
        } catch {
            return .failure(error)
        }
    }

    public static func platformLabel(for target: String) -> String {
        switch target {
        case "ferro-ui": return "Ferro"
        case "macos-swiftui", "swiftui": return "SwiftUI"
        case "tailwind-v4", "web-react", "react-ts": return "Web"
        case "windows-winui3": return "WinUI"
        case "linux-gtk4": return "GTK4"
        case "ios-android": return "Mobile"
        case "undetected", "": return "Source"
        default: return target
        }
    }

    // MARK: - Symbol Indexing

    private static let ferroRegex = try! NSRegularExpression(pattern: #"\b(?:pub\s+)?(?:fn|struct)\s+([A-Za-z_][A-Za-z0-9_]*)"#)
    private static let swiftRegex = try! NSRegularExpression(pattern: #"\b(?:struct|class|enum|func)\s+([A-Za-z_][A-Za-z0-9_]*)"#)
    private static let jsRegex = try! NSRegularExpression(pattern: #"\b(?:export\s+)?(?:default\s+)?(?:function|const|class)\s+([A-Za-z_][A-Za-z0-9_]*)"#)
    private static let xamlRegex = try! NSRegularExpression(pattern: #"x:(?:Class|Name|Key)=\"(?:[A-Za-z0-9_.]+\.)?([A-Za-z_][A-Za-z0-9_]*)\""#)

    private static func indexSymbols(in repoRoot: URL) -> [IndexedSymbol] {
        let fm = FileManager.default
        let resolvedRoot = repoRoot.resolvingSymlinksInPath().standardizedFileURL
        guard fm.fileExists(atPath: resolvedRoot.path),
              let enumerator = fm.enumerator(
                at: resolvedRoot,
                includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey],
                options: [.skipsPackageDescendants]
              ) else {
            return []
        }

        let rootPrefix = resolvedRoot.path.hasSuffix("/") ? resolvedRoot.path : resolvedRoot.path + "/"
        var out: [IndexedSymbol] = []

        for case let itemURL as URL in enumerator {
            let vals = try? itemURL.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey])
            if vals?.isDirectory == true {
                if excludedDirs.contains(itemURL.lastPathComponent) {
                    enumerator.skipDescendants()
                }
                continue
            }
            guard vals?.isRegularFile == true else { continue }
            let ext = itemURL.pathExtension.lowercased()
            guard scanExtensions.contains(ext) else { continue }
            let size = Int64(vals?.fileSize ?? 0)
            guard size > 0 && size <= 512 * 1024 else { continue }
            let resolved = itemURL.resolvingSymlinksInPath().standardizedFileURL
            guard PathValidator.isContained(child: resolved, within: resolvedRoot) else { continue }
            guard let content = try? String(contentsOf: resolved, encoding: .utf8) else { continue }

            let relPath = String(resolved.path.dropFirst(rootPrefix.count))
            let regex: NSRegularExpression
            switch ext {
            case "ferro": regex = ferroRegex
            case "swift": regex = swiftRegex
            case "tsx", "jsx": regex = jsRegex
            case "xaml": regex = xamlRegex
            default: continue
            }

            let nsRange = NSRange(content.startIndex..<content.endIndex, in: content)
            for match in regex.matches(in: content, range: nsRange) {
                guard let r = Range(match.range(at: 1), in: content) else { continue }
                let raw = String(content[r])
                let norm = normalizeSymbol(raw)
                if !norm.isEmpty {
                    out.append(IndexedSymbol(normalized: norm, rawSymbol: raw, filePath: relPath))
                }
            }
        }
        return out
    }

    private static func normalizeSymbol(_ raw: String) -> String {
        raw.lowercased()
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")
    }

    private static func pascalCase(_ raw: String) -> String {
        let parts = raw.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        let joined = parts.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
        return joined.isEmpty ? "Component" : joined
    }

    private static func snakeCase(_ raw: String) -> String {
        var out = ""
        for (i, ch) in raw.enumerated() {
            if ch.isUppercase && i > 0 {
                let prev = raw[raw.index(raw.startIndex, offsetBy: i - 1)]
                if prev.isLowercase || prev.isNumber {
                    out.append("_")
                }
            }
            if ch.isLetter || ch.isNumber {
                out.append(ch.lowercased())
            } else if !out.hasSuffix("_") && !out.isEmpty {
                out.append("_")
            }
        }
        while out.hasSuffix("_") { out.removeLast() }
        return out.isEmpty ? "component" : out
    }
}
