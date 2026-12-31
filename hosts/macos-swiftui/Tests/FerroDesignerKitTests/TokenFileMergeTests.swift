import XCTest
@testable import FerroDesignerKit

/// A sync writes the system's values into the repository's own token file. The file keeps its
/// blocks, order and comments, and only tokens whose values differ count as changes.
final class TokenFileMergeTests: XCTestCase {
    private let path = "src/theme/tokens.css"

    private func system() -> DesignSystemModel {
        var ds = DesignSystemModel.blank(id: "t", name: "T", paletteID: .ferro)
        ds.tokens = [
            DesignToken(tier: .primitive, name: "palette.red", dtcgType: "color", value: "#dc2626"),
            DesignToken(tier: .semantic, name: "color.canvas", dtcgType: "color", value: "#0b0d12"),
            DesignToken(tier: .semantic, name: "color.accent", dtcgType: "color", value: "{palette.red}"),
            DesignToken(tier: .primitive, name: "space.4", dtcgType: "spacing", value: "16px"),
            DesignToken(tier: .primitive, name: "radius.sm", dtcgType: "radius", value: "4px")
        ]
        ds.lightTokenOverrides = ["color.canvas": "#ffffff", "color.accent": "#b91c1c"]
        ds.darkTokenOverrides = [:]
        return ds
    }

    private func merge(_ ds: DesignSystemModel, into current: String?, path: String? = nil) -> TokenFileSync {
        let target = path ?? self.path
        return TokenFileMerge.merge(
            ds, into: current, path: target,
            canonical: ds.expectedTokenFileContent(platformTarget: "web-react", syncPath: target)
        )
    }

    /// A hand-kept file: its own selectors, indentation, order and comments, and a rule that is not a token.
    private func handKeptFile(_ ds: DesignSystemModel) -> String {
        let dark = ds.cssTokenValues(lightMode: false).reversed().map { "    \($0.name): \($0.value);" }
        let light = ds.cssTokenValues(lightMode: true).map { "\t\($0.name): \($0.value);" }
        return ([
            "/* Brand tokens. Edit them in Ferro Designer. */",
            ":root {",
            "    /* newest first */"
        ] + dark + [
            "}",
            "",
            "body { margin: 0; }",
            "",
            "[data-theme=\"light\"] {"
        ] + light + ["}", ""]).joined(separator: "\n")
    }

    // MARK: - A file that already holds the system's values

    func testTheSystemsOwnTwoThemeExportIsInSync() {
        let ds = system()
        let file = StudioCommandExecutor.generateWebCSS(for: ds)
        XCTAssertTrue(file.contains(#"html[data-theme="light"]"#))

        let sync = merge(ds, into: file)

        XCTAssertEqual(sync.content, file)
        XCTAssertEqual(sync.changes, [])
        XCTAssertEqual(sync.layout, .kept)
        XCTAssertFalse(sync.hasChanges)
    }

    func testAHandKeptLayoutWithTheSameValuesIsInSync() {
        let ds = system()
        let file = handKeptFile(ds)

        let sync = merge(ds, into: file)

        XCTAssertEqual(sync.content, file)
        XCTAssertEqual(sync.changes, [])
        XCTAssertFalse(sync.hasChanges)
    }

    func testANewFileIsInSyncWithItself() {
        let ds = system()
        for target in ["web-react", "tailwind-v4", "linux-gtk4"] {
            let file = ds.expectedTokenFileContent(platformTarget: target, syncPath: path)
            let sync = TokenFileMerge.merge(ds, into: file, path: path, canonical: file)
            XCTAssertEqual(sync.changes, [], target)
            XCTAssertEqual(sync.content, file, target)
        }
    }

    func testHexCaseAndSpacingAreNotDifferences() {
        let ds = system()
        let file = handKeptFile(ds)
            .replacingOccurrences(of: "--palette-red: #dc2626;", with: "--palette-red:   #DC2626 ;")
        XCTAssertNotEqual(file, handKeptFile(ds))

        let sync = merge(ds, into: file)

        XCTAssertEqual(sync.changes, [])
        XCTAssertEqual(sync.content, file)
    }

    func testAReferenceToAnotherTokenCountsByItsValue() {
        let ds = system()
        let file = handKeptFile(ds)
            .replacingOccurrences(of: "    --color-accent: #dc2626;", with: "    --color-accent: var(--palette-red);")
        XCTAssertTrue(file.contains("var(--palette-red)"))

        let sync = merge(ds, into: file)

        XCTAssertEqual(sync.changes, [])
        XCTAssertEqual(sync.content, file)
    }

    // MARK: - Values that differ

    func testAChangedValueIsReplacedWhereItStands() throws {
        var ds = system()
        let file = handKeptFile(ds)
        ds.lightTokenOverrides["color.accent"] = "#7f1d1d"

        let sync = merge(ds, into: file)

        XCTAssertEqual(sync.content, file.replacingOccurrences(of: "\t--color-accent: #b91c1c;", with: "\t--color-accent: #7f1d1d;"))
        XCTAssertEqual(sync.changes, [
            TokenValueChange(name: "--color-accent", scope: #"[data-theme="light"]"#, current: "#b91c1c", expected: "#7f1d1d")
        ])
        XCTAssertEqual(sync.layout, .kept)
        XCTAssertTrue(sync.hasChanges)
    }

    func testAValueChangedInBothThemesIsReplacedInBoth() throws {
        var ds = system()
        let file = handKeptFile(ds)
        let index = try XCTUnwrap(ds.tokens.firstIndex { $0.name == "space.4" })
        ds.tokens[index].value = "20px"

        let sync = merge(ds, into: file)

        XCTAssertEqual(sync.content, file.replacingOccurrences(of: "--space-4: 16px;", with: "--space-4: 20px;"))
        XCTAssertEqual(sync.changes.map(\.scope), [":root", #"[data-theme="light"]"#])
        XCTAssertEqual(Set(sync.changes.map(\.name)), ["--space-4"])
    }

    func testAReferenceFollowsTheTokenItPointsTo() throws {
        var ds = system()
        let file = handKeptFile(ds)
            .replacingOccurrences(of: "    --color-accent: #dc2626;", with: "    --color-accent: var(--palette-red);")
        let index = try XCTUnwrap(ds.tokens.firstIndex { $0.name == "palette.red" })
        ds.tokens[index].value = "#ef4444"

        let sync = merge(ds, into: file)

        // Only the palette value changes. The accent keeps pointing at it.
        XCTAssertTrue(sync.content.contains("    --color-accent: var(--palette-red);"))
        XCTAssertTrue(sync.content.contains("    --palette-red: #ef4444;"))
        XCTAssertFalse(sync.changes.contains { $0.name == "--color-accent" && $0.scope == ":root" })
    }

    func testAMissingTokenIsAddedToEachThemeBlock() {
        var ds = system()
        let file = handKeptFile(ds)
        ds.tokens.append(DesignToken(tier: .primitive, name: "space.9", dtcgType: "spacing", value: "72px"))

        let sync = merge(ds, into: file)

        XCTAssertEqual(sync.changes, [
            TokenValueChange(name: "--space-9", scope: ":root", current: nil, expected: "72px"),
            TokenValueChange(name: "--space-9", scope: #"[data-theme="light"]"#, current: nil, expected: "72px")
        ])
        // Each block gets the line with its own indentation, before its closing brace.
        XCTAssertTrue(sync.content.contains("    --space-9: 72px;\n}\n\nbody { margin: 0; }"))
        XCTAssertTrue(sync.content.hasSuffix("\t--space-9: 72px;\n}\n"))
        XCTAssertEqual(merge(ds, into: sync.content).changes, [], "a second sync changes nothing")
    }

    func testAnAddedTokenIsAReferenceWhereTheFileWritesReferences() {
        var ds = system()
        let references = ds.expectedTokenFileContent(platformTarget: "web-react", syncPath: path)
        let literals = StudioCommandExecutor.generateWebCSS(for: ds)
        ds.tokens.append(DesignToken(tier: .semantic, name: "color.link", dtcgType: "color", value: "{color.accent}"))

        XCTAssertTrue(merge(ds, into: references).content.contains("  --color-link: var(--color-accent);\n}"))

        let spelledOut = merge(ds, into: literals)
        XCTAssertEqual(spelledOut.changes.map(\.expected), ["#dc2626", "#b91c1c"], "each theme gets its own value")
        XCTAssertFalse(spelledOut.content.contains("var("))
    }

    func testDerivedValuesAreKeptInStepButNotRequired() throws {
        var ds = system()
        ds.fontFamilies = ["sans": "Inter"]
        // The single-block export has tokens only: no font stacks and no elevation backgrounds.
        let tokensOnly = ds.expectedTokenFileContent(platformTarget: "web-react", syncPath: path)
        XCTAssertFalse(tokensOnly.contains("--font-sans"))
        XCTAssertEqual(merge(ds, into: tokensOnly).changes, [])

        // A file that has a derived value follows the system when it changes.
        let withStack = StudioCommandExecutor.generateWebCSS(for: ds)
        XCTAssertTrue(withStack.contains("--font-sans: Inter, "))
        ds.fontFamilies = ["sans": "Geist"]
        let sync = merge(ds, into: withStack)
        XCTAssertEqual(Set(sync.changes.map(\.name)), ["--font-sans"])
        XCTAssertTrue(sync.content.contains("--font-sans: Geist, "))
    }

    func testTokensOnlyInTheRepositoryAreKept() {
        let ds = system()
        let file = handKeptFile(ds)
            .replacingOccurrences(of: "    /* newest first */", with: "    /* newest first */\n    --legacy-brand: #123456;")

        let sync = merge(ds, into: file)

        XCTAssertEqual(sync.content, file)
        XCTAssertEqual(sync.changes, [])
        XCTAssertEqual(sync.repositoryOnly, ["--legacy-brand"])
    }

    func testAComponentOverrideIsLeftAlone() {
        let ds = system()
        let file = handKeptFile(ds) + "\n.card { --color-accent: #ff00ff; }\n"

        let sync = merge(ds, into: file)

        XCTAssertEqual(sync.content, file)
        XCTAssertEqual(sync.changes, [])
    }

    func testCommentsStringsAndUrlsDoNotConfuseTheReader() {
        let ds = system()
        let file = handKeptFile(ds)
            .replacingOccurrences(
                of: "    /* newest first */",
                with: "    /* --space-4: 999px; } */\n    --logo: url(\"data:image/svg+xml;utf8,<svg>{}</svg>\");"
            )

        let sync = merge(ds, into: file)

        XCTAssertEqual(sync.content, file)
        XCTAssertEqual(sync.changes, [])
        XCTAssertEqual(sync.repositoryOnly, ["--logo"])
    }

    // MARK: - Which theme a block holds

    func testABlockNamedLightHoldsLightValuesAndOthersTheDefault() {
        let ds = system()
        let file = [
            ":root { --color-canvas: #0b0d12; }",
            "@media (prefers-color-scheme: light) {",
            "  :root { --color-canvas: #0b0d12; }",
            "}",
            ""
        ].joined(separator: "\n")

        let sync = merge(ds, into: file)

        let canvas = sync.changes.filter { $0.name == "--color-canvas" }
        XCTAssertEqual(canvas, [
            TokenValueChange(name: "--color-canvas", scope: "@media (prefers-color-scheme: light) :root", current: "#0b0d12", expected: "#ffffff")
        ])
    }

    func testOneLineBlocksAreMergedInPlace() {
        let ds = system()
        let file = ":root{--color-canvas:#000000;--space-4:16px}\n"

        let sync = merge(ds, into: file)

        XCTAssertTrue(sync.content.hasPrefix(":root{--color-canvas:#0b0d12;--space-4:16px;"), sync.content)
        XCTAssertTrue(sync.content.hasSuffix("}\n"))
        XCTAssertEqual(merge(ds, into: sync.content).changes, [])
    }

    // MARK: - Files the merge cannot place values in

    func testAStylesheetWithoutAThemeBlockGetsTheSystemAppended() {
        let ds = system()
        let file = "body { margin: 0; }\n"

        let sync = merge(ds, into: file)

        XCTAssertEqual(sync.layout, .appended)
        XCTAssertTrue(sync.content.hasPrefix(file))
        XCTAssertTrue(sync.content.contains("--color-canvas: #0b0d12;"))
        XCTAssertEqual(merge(ds, into: sync.content).changes, [])
    }

    func testNoFileMeansANewFile() {
        let ds = system()

        let sync = merge(ds, into: nil)

        XCTAssertEqual(sync.layout, .created)
        XCTAssertEqual(sync.content, ds.expectedTokenFileContent(platformTarget: "web-react", syncPath: path))
        XCTAssertTrue(sync.hasChanges)
    }

    func testAnotherFormatIsReplacedWhole() {
        let ds = system()
        let swiftPath = "Sources/DesignTokens.swift"
        let canonical = ds.expectedTokenFileContent(platformTarget: "macos-swiftui", syncPath: swiftPath)

        let stale = TokenFileMerge.merge(ds, into: "// old\n", path: swiftPath, canonical: canonical)
        XCTAssertEqual(stale.layout, .replaced)
        XCTAssertEqual(stale.content, canonical)
        XCTAssertTrue(stale.hasChanges)

        let current = TokenFileMerge.merge(ds, into: canonical, path: swiftPath, canonical: canonical)
        XCTAssertEqual(current.layout, .kept)
        XCTAssertFalse(current.hasChanges)
    }

    // MARK: - What the person reads before a sync

    func testTheEffectNamesWhatChangesAndWhatStays() throws {
        var ds = system()
        let file = handKeptFile(ds)
            .replacingOccurrences(of: "    /* newest first */", with: "    /* newest first */\n    --legacy-brand: #123456;")
        XCTAssertEqual(merge(ds, into: file).effect, "The file already holds the design system's values.")

        // One spacing value, declared once in each of the two theme blocks.
        ds.tokens[try XCTUnwrap(ds.tokens.firstIndex { $0.name == "space.4" })].value = "20px"
        XCTAssertEqual(
            merge(ds, into: file).effect,
            "2 values change. The rest of the file stays as it is, including 1 declaration that only the repository has."
        )

        ds.tokens.append(DesignToken(tier: .semantic, name: "color.link", dtcgType: "color", value: "{color.accent}"))
        XCTAssertEqual(
            merge(ds, into: file).effect,
            "2 values change and 2 declarations are added. The rest of the file stays as it is, including 1 declaration that only the repository has."
        )
        XCTAssertEqual(
            merge(ds, into: handKeptFile(system())).effect,
            "2 values change and 2 declarations are added. The rest of the file stays as it is."
        )
    }

    func testTheEffectCountsOneOfEach() {
        var ds = system()
        let oneBlock = ds.cssBlock(selector: ":root", lightMode: ds.isDefaultLight) + "\n"
        ds.tokens.append(DesignToken(tier: .semantic, name: "color.link", dtcgType: "color", value: "#2563eb"))
        XCTAssertEqual(merge(ds, into: oneBlock).effect, "1 declaration is added. The rest of the file stays as it is.")

        XCTAssertEqual(
            merge(ds, into: oneBlock.replacingOccurrences(of: "--space-4: 16px;", with: "--space-4: 12px;")).effect,
            "1 value changes and 1 declaration is added. The rest of the file stays as it is."
        )
    }

    func testTheEffectSaysWhenTheLayoutCannotBeKept() {
        let ds = system()
        XCTAssertEqual(
            merge(ds, into: "body { margin: 0; }\n").effect,
            "The file has no token block yet. The design system's tokens are added at its end."
        )
        XCTAssertEqual(merge(ds, into: nil).effect, "The repository has no file at this path yet. The sync creates it.")
        let swiftPath = "Sources/DesignTokens.swift"
        let canonical = ds.expectedTokenFileContent(platformTarget: "macos-swiftui", syncPath: swiftPath)
        XCTAssertEqual(
            TokenFileMerge.merge(ds, into: "// old\n", path: swiftPath, canonical: canonical).effect,
            "This format has no named declarations to compare. The design system's export replaces the file."
        )
    }

    // MARK: - The file a repository gets when it has none

    func testANewWebFileAppliesWithoutAThemeAttributeAndKeepsReferences() {
        let ds = system()
        let file = ds.expectedTokenFileContent(platformTarget: "web-react", syncPath: path)
        XCTAssertTrue(file.hasPrefix(":root {\n"))
        XCTAssertTrue(file.contains("  --color-accent: var(--palette-red);"))
    }

    func testANewTailwindFileUsesTheThemeBlock() {
        let ds = system()
        let file = ds.expectedTokenFileContent(platformTarget: "tailwind-v4", syncPath: path)
        XCTAssertTrue(file.hasPrefix("@import \"tailwindcss\";\n@theme {\n"))
    }
}
