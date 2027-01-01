import XCTest
@testable import FerroDesignerKit

/// A contrast tag is graded from the audited pair that scores lowest, and a ratio is never shown higher than it is.
final class ContrastStandingTests: XCTestCase {
    private func pair(
        _ foreground: String, on background: String, _ ratio: Double, passes: Bool = true
    ) -> ContrastPairAudit {
        ContrastPairAudit(
            foregroundToken: foreground, backgroundToken: background,
            foregroundHex: "#111111", backgroundHex: "#eeeeee",
            wcagRatio: ratio, apcaLc: 80, passesWCAG: passes, passesAPCA: true, suggestedFixedHex: "#111111"
        )
    }

    /// A dark system whose text scores far above AAA while its accent only reaches AA.
    private func systemWithAModestAccent() -> DesignSystemModel {
        var ds = DesignSystemModel.blank(id: "modest-accent", name: "Modest Accent")
        ds.tokens = [
            DesignToken(tier: .semantic, name: "color.canvas", dtcgType: "color", value: "#0b0d12"),
            DesignToken(tier: .semantic, name: "color.surface", dtcgType: "color", value: "#131720"),
            DesignToken(tier: .semantic, name: "color.text.primary", dtcgType: "color", value: "#f1f5f9"),
            DesignToken(tier: .semantic, name: "color.accent", dtcgType: "color", value: "#4f8cff")
        ]
        ds.guardrails.minWcagContrast = 4.5
        ds.guardrails.minApcaBodyLc = 0
        return ds
    }

    // MARK: - The level of one ratio

    func testARatioReachesTheLevelItsNumberAllows() {
        XCTAssertEqual(ContrastLevel(ratio: 21), .aaa)
        XCTAssertEqual(ContrastLevel(ratio: 7.0), .aaa)
        XCTAssertEqual(ContrastLevel(ratio: 6.99), .aa)
        XCTAssertEqual(ContrastLevel(ratio: 4.5), .aa)
        XCTAssertEqual(ContrastLevel(ratio: 4.49), .below)
        XCTAssertEqual(ContrastLevel(ratio: 1), .below)

        XCTAssertEqual(ContrastLevel.aaa.name, "AAA")
        XCTAssertEqual(ContrastLevel.aa.name, "AA")
        XCTAssertEqual(ContrastLevel.below.name, "Below AA")
        XCTAssertTrue(ContrastLevel.aaa.meetsAA)
        XCTAssertTrue(ContrastLevel.aa.meetsAA)
        XCTAssertFalse(ContrastLevel.below.meetsAA)
    }

    func testARatioIsCutAndNeverRoundedUp() {
        XCTAssertEqual(ContrastLevel.ratioText(6.96), "6.9:1", "6.96 does not reach AAA, so the text must not say 7.0")
        XCTAssertEqual(ContrastLevel.ratioText(4.49), "4.4:1", "4.49 does not reach AA, so the text must not say 4.5")
        XCTAssertEqual(ContrastLevel.ratioText(4.5), "4.5:1")
        XCTAssertEqual(ContrastLevel.ratioText(7.0), "7.0:1")
        XCTAssertEqual(ContrastLevel.ratioText(6.04), "6.0:1")
        XCTAssertEqual(ContrastLevel.ratioText(21), "21.0:1")
        XCTAssertEqual(ContrastLevel.ratioText(0), "0.0:1")
        XCTAssertEqual(ContrastLevel.ratioText(.nan), "0.0:1")

        XCTAssertEqual(ContrastLevel.ratioText(4.496, decimals: 2), "4.49:1", "a message must not call 4.50:1 too low")
        XCTAssertEqual(ContrastLevel.ratioText(4.5, decimals: 2), "4.50:1")
        XCTAssertEqual(ContrastLevel.ratioText(3.14159, decimals: 2), "3.14:1")
    }

    func testAPerceptualScoreIsCutTowardZero() {
        XCTAssertEqual(ContrastLevel.lcText(59.6), "Lc 59", "59.6 misses a floor of 60, so the text must not say 60")
        XCTAssertEqual(ContrastLevel.lcText(-59.6), "Lc 59")
        XCTAssertEqual(ContrastLevel.lcText(60), "Lc 60")
        XCTAssertEqual(ContrastLevel.lcText(59.6, signed: true), "Lc +59")
        XCTAssertEqual(ContrastLevel.lcText(-59.6, signed: true), "Lc -59")
        XCTAssertEqual(ContrastLevel.lcText(0, signed: true), "Lc 0")
        XCTAssertEqual(ContrastLevel.lcText(.nan), "Lc 0")
    }

    func testAFileWarningNeverNamesTheRatioItAsksFor() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("contrast-warning-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        // #837469 on white scores 4.4995:1: below the 4.5:1 that WCAG AA asks for, and two decimals round it up to 4.50.
        try ".note {\n  color: #837469;\n  background: #ffffff;\n}\n"
            .write(to: dir.appendingPathComponent("note.css"), atomically: true, encoding: .utf8)
        let measured = PaletteRGB.wcagContrastRatio(PaletteRGB(hex: "#837469"), PaletteRGB(hex: "#ffffff"))
        XCTAssertTrue((4.495..<4.5).contains(measured), "the fixture needs a ratio that rounds up to 4.50, got \(measured)")

        let report = DesignAdherenceScanner.scan(
            repoRoot: dir, repoFullName: "octo/notes", syncPath: "", designSystem: .blank(id: "scan", name: "Scan")
        )
        let warning = try XCTUnwrap(report.violations.first { $0.category == .contrastFailure })
        XCTAssertTrue(warning.message.hasPrefix("Contrast ratio 4.49:1 (#837469 on #ffffff)"), warning.message)
        XCTAssertFalse(warning.message.contains("4.50:1 ("), warning.message)
    }

    func testTheTextOfARatioNeverShowsAHigherLevelThanTheRatioReaches() {
        var ratio = 1.0
        while ratio < 8.0 {
            let shown = Double(ContrastLevel.ratioText(ratio).dropLast(2)) ?? -1
            XCTAssertLessThanOrEqual(shown, ratio, "\(ratio) is shown as \(shown)")
            XCTAssertEqual(
                ContrastLevel(ratio: shown).meetsAA && !ContrastLevel(ratio: ratio).meetsAA, false,
                "\(ratio) is below AA and is shown as \(shown)"
            )
            ratio += 0.013
        }
    }

    func testAPageFindingNeverNamesTheRatioItAsksFor() throws {
        let note = DOMElementMetric(
            selector: ".note", tag: "p", text: "Note", xPct: 10, yPct: 10, widthPx: 300, heightPx: 24,
            colorHex: "#837469", bgHex: "#ffffff"
        )
        let findings = VisualCritiqueService.analyzeDeterministically(
            metrics: [note], viewport: .desktop1440, lightMode: true, designSystem: .blank(id: "page", name: "Page")
        )
        let finding = try XCTUnwrap(findings.first { $0.category == "contrast" })
        XCTAssertTrue(finding.title.hasPrefix("Low contrast (4.4:1 · Lc "), finding.title)
    }

    // MARK: - The standing of a set of pairs

    func testTheLowestPairDecidesTheGrade() {
        let standing = ContrastStanding(audits: [
            pair("color.text.primary", on: "color.canvas", 15.9),
            pair("color.accent", on: "color.canvas", 6.04),
            pair("color.text.secondary", on: "color.surface", 8.2)
        ])
        XCTAssertEqual(standing.grade, .passing(.aa))
        XCTAssertEqual(standing.label, "WCAG AA", "text at 15.9:1 does not make an accent at 6.0:1 AAA")
        XCTAssertEqual(standing.lowest?.foregroundToken, "color.accent")
        XCTAssertEqual(standing.detail, "Lowest pair: color.accent on color.canvas, 6.0:1.")
        XCTAssertTrue(standing.meetsTarget)
    }

    func testEveryPairAtSevenOrMoreIsAAA() {
        let standing = ContrastStanding(audits: [
            pair("color.text.primary", on: "color.canvas", 15.9),
            pair("color.accent", on: "color.canvas", 7.0)
        ])
        XCTAssertEqual(standing.grade, .passing(.aaa))
        XCTAssertEqual(standing.label, "WCAG AAA")
        XCTAssertEqual(standing.detail, "Lowest pair: color.accent on color.canvas, 7.0:1.")
        XCTAssertTrue(standing.meetsTarget)
    }

    func testAPairThatMissesTheFloorIsCounted() {
        let standing = ContrastStanding(audits: [
            pair("color.text.primary", on: "color.canvas", 15.9),
            pair("color.accent", on: "color.canvas", 2.9, passes: false),
            pair("color.warning", on: "color.surface", 3.4, passes: false),
            pair("color.text.secondary", on: "color.surface", 8.2)
        ])
        XCTAssertEqual(standing.grade, .failing(passing: 2, total: 4))
        XCTAssertEqual(standing.label, "2 of 4 pairs pass")
        XCTAssertEqual(
            standing.detail,
            "2 pairs miss a contrast floor of this design system. Weakest: color.accent on color.canvas, 2.9:1 and Lc 80."
        )
        XCTAssertFalse(standing.meetsTarget)
    }

    func testAPairThatMissesOnlyThePerceptualFloorIsCountedToo() {
        let quiet = ContrastPairAudit(
            foregroundToken: "color.text.muted", backgroundToken: "color.surface",
            foregroundHex: "#777777", backgroundHex: "#ffffff",
            wcagRatio: 4.6, apcaLc: 41, passesWCAG: true, passesAPCA: false, suggestedFixedHex: "#666666"
        )
        let standing = ContrastStanding(audits: [
            pair("color.text.primary", on: "color.canvas", 15.9),
            pair("color.accent", on: "color.canvas", 4.55),
            quiet
        ])
        XCTAssertEqual(standing.grade, .failing(passing: 2, total: 3))
        XCTAssertEqual(standing.lowest?.foregroundToken, "color.accent")
        XCTAssertFalse(standing.meetsTarget)
        XCTAssertEqual(
            standing.detail,
            "1 pair misses a contrast floor of this design system. Weakest: color.text.muted on color.surface, 4.6:1 and Lc 41.",
            "the sentence names a pair that misses a floor, not the strong pair with the lowest ratio"
        )
    }

    func testPairsThatPassALowProjectFloorAreStillBelowAA() {
        let standing = ContrastStanding(audits: [
            pair("color.text.primary", on: "color.canvas", 12),
            pair("color.accent", on: "color.canvas", 3.2)
        ])
        XCTAssertEqual(standing.grade, .passing(.below))
        XCTAssertEqual(standing.label, "Below WCAG AA")
        XCTAssertFalse(standing.meetsTarget, "a project floor of 3.0:1 does not make 3.2:1 a WCAG AA result")
    }

    func testNoPairsMeansNotAudited() {
        let standing = ContrastStanding(audits: [])
        XCTAssertEqual(standing.grade, .notAudited)
        XCTAssertEqual(standing.label, "Contrast not audited")
        XCTAssertEqual(standing.detail, "Add colour tokens such as color.text.primary and color.canvas to audit contrast.")
        XCTAssertNil(standing.lowest)
        XCTAssertFalse(standing.meetsTarget)
        XCTAssertFalse(standing.isAudited)
    }

    // MARK: - The standing of a design system

    func testADesignSystemIsGradedFromItsOwnAudit() throws {
        let ds = systemWithAModestAccent()
        let text = PaletteRGB.wcagContrastRatio(PaletteRGB(hex: "#f1f5f9"), PaletteRGB(hex: "#0b0d12"))
        let accent = PaletteRGB.wcagContrastRatio(PaletteRGB(hex: "#4f8cff"), PaletteRGB(hex: "#131720"))
        XCTAssertGreaterThanOrEqual(text, 7.0, "the fixture needs text that reaches AAA")
        XCTAssertTrue((4.5..<7.0).contains(accent), "the fixture needs an accent that reaches AA only, got \(accent)")

        let standing = ContrastStanding(designSystem: ds, lightMode: false)
        XCTAssertEqual(standing, ContrastStanding(audits: ColorScience.auditContrastMatrix(for: ds, lightMode: false)))
        XCTAssertEqual(standing.label, "WCAG AA")
        let lowest = try XCTUnwrap(standing.lowest)
        XCTAssertEqual(lowest.foregroundToken, "color.accent")
        XCTAssertEqual(lowest.backgroundToken, "color.surface")
        XCTAssertEqual(standing.detail, "Lowest pair: color.accent on color.surface, \(ContrastLevel.ratioText(accent)).")
    }

    func testAColourIsScoredAgainstTheBackgroundTheAuditUses() throws {
        var ds = systemWithAModestAccent()
        ds.tokens.append(DesignToken(tier: .semantic, name: "color.on.accent", dtcgType: "color", value: "#0b0d12"))
        ds.lightTokenOverrides = ["color.canvas": "#f5f6f7", "color.text.primary": "#0f172a"]

        let onCanvas = try XCTUnwrap(ds.contrastOnItsBackground(tokenNamed: "color.text.primary", lightMode: true))
        XCTAssertEqual(
            onCanvas, PaletteRGB.wcagContrastRatio(PaletteRGB(hex: "#0f172a"), PaletteRGB(hex: "#f5f6f7")), accuracy: 0.0001
        )
        let audited = try XCTUnwrap(ColorScience.auditContrastMatrix(for: ds, lightMode: true).first {
            $0.foregroundToken == "color.text.primary" && $0.backgroundToken == "color.canvas"
        })
        XCTAssertEqual(onCanvas, audited.wcagRatio, accuracy: 0.0001, "the colour card and the audit must show one score")

        let onAccent = try XCTUnwrap(ds.contrastOnItsBackground(tokenNamed: "color.on.accent", lightMode: false))
        XCTAssertEqual(
            onAccent, PaletteRGB.wcagContrastRatio(PaletteRGB(hex: "#0b0d12"), PaletteRGB(hex: "#4f8cff")), accuracy: 0.0001
        )

        XCTAssertNil(ds.contrastOnItsBackground(tokenNamed: "color.missing", lightMode: false))
        XCTAssertNil(ds.contrastOnItsBackground(tokenNamed: "space.1", lightMode: false))
        ds.tokens.removeAll { $0.name == "color.canvas" }
        XCTAssertNil(ds.contrastOnItsBackground(tokenNamed: "color.text.primary", lightMode: false))
    }

    // MARK: - The app takes its contrast words from the kit

    func testNoSourceFileGradesOrFormatsAContrastRatioItself() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources", isDirectory: true)
        var texts: [String: String] = [:]
        for folder in ["FerroDesigner", "FerroDesignerKit", "FerroDesignerKit/Tools"] {
            let files = try FileManager.default.contentsOfDirectory(
                at: sources.appendingPathComponent(folder, isDirectory: true), includingPropertiesForKeys: nil
            ).filter { $0.pathExtension == "swift" }
            for file in files {
                texts[file.lastPathComponent] = try String(contentsOf: file, encoding: .utf8)
            }
        }
        XCTAssertNotNil(texts["ContrastStanding.swift"])
        XCTAssertNotNil(texts["DesignSystemStudioView.swift"])

        for (name, source) in texts where name != "ContrastStanding.swift" {
            XCTAssertFalse(source.contains("f:1"), "\(name) formats a contrast ratio itself, which can round it up")
            XCTAssertFalse(source.contains(#""Lc %"#), "\(name) formats a perceptual score itself, which can round it up")
            for words in [#""WCAG AAA""#, #""WCAG AA""#, #""AAA""#, "Contrast Warn", "contrastGrade"] {
                XCTAssertFalse(source.contains(words), "\(name) grades contrast itself with \(words)")
            }
        }

        // The header of the Design System tab and the bar of the App Designer show the same standing.
        for name in ["DesignSystemStudioView.swift", "WorkspaceViews.swift"] {
            let source = try XCTUnwrap(texts[name])
            XCTAssertEqual(source.components(separatedBy: "ContrastStanding(designSystem:").count - 1, 1, name)
        }
    }
}
