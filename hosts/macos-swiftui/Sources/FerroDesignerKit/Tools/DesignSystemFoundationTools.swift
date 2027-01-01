import Foundation

/// Rules, tokens, color, type and layout.
extension DesignSystemTools {
    private struct BreakpointInput: Decodable {
        let name: String
        let min_width_px: Int
        let columns: Int
        let gutter_px: Int
    }

    private struct LayerInput: Decodable {
        let name: String
        let value: Int
        let usage: String?
    }

    static let foundationTools: [StudioTool] = [
        StudioTool(descriptor(.dsList, "list", "List every design system with its version, counts and which one is active", writes: false, hasSystem: false)) { context in
            let activeID = context.store.activeDesignSystem?.id
            return ["systems": .array(context.store.designSystems.map { ds in
                [
                    "id": .string(ds.id), "name": .string(ds.name), "version": .string(ds.version), "active": .bool(ds.id == activeID),
                    "tokens": .int(ds.tokens.count), "components": .int(ds.components.count), "assets": .int(ds.assets.count),
                    "projects": .strings(context.store.projects.filter { $0.designSystemId == ds.id }.map(\.id))
                ]
            })]
        },
        StudioTool(descriptor(.dsFilesList, "files", "List the files in a design system bundle", writes: false)) { context in
            let ds = try context.designSystem()
            return [
                "system": .string(ds.id),
                "root": .string(context.store.persistence.bundleDirectoryURL(for: ds.id).path),
                "files": .array(context.store.bundleFiles(for: ds.id).map {
                    ["path": .string($0.relativePath), "bytes": .number(Double($0.byteSize))]
                })
            ]
        },
        StudioTool(descriptor(.dsPrinciplesUpdate, "principles", "Replace, add or remove design principles", inputs: [
            "principles": ToolInput.list("Full replacement list, in order"),
            "add": ToolInput.list("Principles to append"),
            "remove": ToolInput.list("Principles to remove, by exact text")
        ])) { context in
            try context.requireAny(["principles", "add", "remove"])
            return try context.editDesignSystem { ds in
                var next = try context.phrases("principles") ?? ds.principles
                try removeItems(try context.phrases("remove"), from: &next, argument: "remove") { $0 }
                for rule in try context.phrases("add") ?? [] where !next.contains(rule) { next.append(rule) }
                context.store.updateDesignSystem(ds.id) { $0.principles = next }
                return ["principles": .strings(next)]
            }
        },
        StudioTool(descriptor(.dsTokenDelete, "delete-token", "Delete a token and its light and dark overrides", inputs: [
            "token": ToolInput.text("Exact token name")
        ], required: ["token"], confirm: true)) { context in
            let name = try context.arguments.requiredText("token")
            return try context.editDesignSystem { ds in
                guard ds.tokens.contains(where: { $0.name == name })
                    || ds.lightTokenOverrides[name] != nil || ds.darkTokenOverrides[name] != nil else {
                    throw StudioToolError.notFound(kind: "token", id: name)
                }
                context.store.deleteToken(named: name, in: ds.id)
                let users = ds.tokens.filter { $0.name != name && $0.value.contains("{\(name)}") }.map(\.name)
                return ["deleted": .string(name), "still_referenced_by": .strings(users)]
            }
        },
        StudioTool(descriptor(.dsTonalRampApply, "tonal-ramp", "Generate an OKLCH tonal ramp from one color and save its stops as primitive tokens", inputs: [
            "seed": ToolInput.text("Seed color, #rrggbb"),
            "prefix": ToolInput.text("Token prefix; 'sky' saves palette.sky.50 and so on (default: palette.brand)")
        ], required: ["seed"])) { context in
            _ = try context.arguments.requiredText("seed")
            let seed = try context.hexColor("seed") ?? ""
            return try context.editDesignSystem { ds in
                context.store.applyOklchTonalRamp(prefix: context.arguments.text("prefix") ?? "", seedHex: seed, in: ds.id)
                return ["stops": .array(ColorScience.generateTonalRamp(seedHex: seed).map { ["step": .int($0.step), "hex": .string($0.hex)] })]
            }
        },
        StudioTool(descriptor(.dsThemeTwinsDerive, "theme-twins", "Derive matching dark, light and high-contrast semantic colors from a brand color and save them", inputs: [
            "brand": ToolInput.text("Brand color, #rrggbb"),
            "neutral": ToolInput.text("Optional neutral seed color, #rrggbb")
        ], required: ["brand"])) { context in
            _ = try context.arguments.requiredText("brand")
            let brand = try context.hexColor("brand") ?? ""
            let neutral = try context.hexColor("neutral")
            return try context.editDesignSystem { ds in
                context.store.applyDerivedThemeTwins(brandHex: brand, neutralSeedHex: neutral, in: ds.id)
                let twins = ColorScience.deriveThemeTwins(brandHex: brand, neutralSeedHex: neutral)
                return [
                    "dark": .object(twins.dark.mapValues(ToolValue.string)),
                    "light": .object(twins.light.mapValues(ToolValue.string)),
                    "high_contrast": .object(twins.highContrast.mapValues(ToolValue.string))
                ]
            }
        },
        StudioTool(descriptor(.dsContrastAudit, "contrast", "Check text and background token pairs against the system's WCAG and APCA limits", writes: false, inputs: [
            "mode": ToolInput.text("dark, light, both or high-contrast (default: both, which is dark and light)")
        ])) { context in
            let ds = try context.designSystem()
            let scope = try context.arguments.choice("mode", ContrastAuditScope.self) ?? .both
            guard scope != .highContrast || ds.hasHighContrastColors else {
                throw StudioToolError.failed("\(ds.id) has no high-contrast colors; derive them with ds_theme_twins_derive")
            }
            return contrastReport(ds, variants: scope.variants)
        },
        StudioTool(descriptor(.dsContrastAutofix, "fix-contrast", "Adjust failing text colors until they meet the system's contrast limits", inputs: [
            "mode": ToolInput.text("dark, light or both (default: both)")
        ])) { context in
            let mode = try context.arguments.choice("mode", ThemeModeSelection.self) ?? .both
            return try context.editDesignSystem { ds in
                let fixed = mode.lightModes.map { context.store.autoFixContrastMatrix(lightMode: $0, in: ds.id) }.reduce(0, +)
                let after = context.store.designSystem(withID: ds.id) ?? ds
                var output = contrastReport(after, variants: mode.lightModes.map(ThemeVariant.init(lightMode:)))
                if fixed == 0, output.fields["failing"] != 0 {
                    throw StudioToolError.failed("could not fix the failing pairs automatically; change the tokens with ds_update_token")
                }
                output.fields["fixed"] = .int(fixed)
                return output
            }
        },
        StudioTool(descriptor(.dsTypeStyleUpsert, "set-type-style", "Create a type style, or change only the given fields of an existing one", inputs: [
            "role": ToolInput.text("Style name, such as display or body"),
            "family": ToolInput.text("Font family"),
            "size_px": ToolInput.integer("Size, 6 to 200"),
            "weight": ToolInput.integer("Weight, 100 to 900"),
            "line_height_pct": ToolInput.integer("Line height in percent, 80 to 250"),
            "tracking": ToolInput.text("Letter spacing, such as -0.02em"),
            "usage": ToolInput.text("Where to use it"),
            "css_var": ToolInput.text("CSS variable name"),
            "font_category": ToolInput.text("Font group, such as sans, display or mono"),
            "uppercase": ToolInput.flag("Render in capitals"),
            "tabular_nums": ToolInput.flag("Use fixed-width numerals"),
            "max_measure_ch": ToolInput.integer("Longest line in characters, 20 to 140"),
            "fluid_min_px": ToolInput.number("Smallest fluid size; give with fluid_max_px"),
            "fluid_max_px": ToolInput.number("Largest fluid size; give with fluid_min_px")
        ], required: ["role"])) { context in
            let args = context.arguments
            let role = try args.requiredText("role")
            return try context.editDesignSystem { ds in
                var entry = ds.typeScale.first { $0.role == role }
                    ?? TypeScaleEntry(role: role, family: "System UI", sizePx: 14, weight: 500, lineHeightPct: 140)
                assign(args.text("family"), to: &entry.family)
                assign(try args.int("size_px", in: 6...200), to: &entry.sizePx)
                assign(try args.int("weight", in: 100...900), to: &entry.weight)
                assign(try args.int("line_height_pct", in: 80...250), to: &entry.lineHeightPct)
                assign(args.text("tracking"), to: &entry.tracking)
                assign(args.text("usage"), to: &entry.usage)
                assign(args.text("css_var"), to: &entry.cssVar)
                assign(args.text("font_category"), to: &entry.fontCategory)
                assign(try args.bool("uppercase"), to: &entry.isUppercase)
                assign(try args.bool("tabular_nums"), to: &entry.tabularNums)
                if let measure = try args.int("max_measure_ch", in: 20...140) { entry.maxMeasureCh = measure }
                switch (try args.double("fluid_min_px", in: 6...200), try args.double("fluid_max_px", in: 6...200)) {
                case (nil, nil): break
                case let (low?, high?) where low < high:
                    entry.fluidClamp = TypeScaleEntry.fluidClampExpression(minPx: low, maxPx: high)
                default:
                    throw StudioToolError.failed("fluid_min_px and fluid_max_px must be given together, smallest first")
                }
                context.store.upsertTypeStyle(entry, in: ds.id)
                return ["type_style": try ToolValue(encoding: entry)]
            }
        },
        StudioTool(descriptor(.dsTypeStyleDelete, "delete-type-style", "Delete a type style", inputs: [
            "role": ToolInput.text("Exact style name")
        ], required: ["role"], confirm: true)) { context in
            let role = try context.arguments.requiredText("role")
            return try context.editDesignSystem { ds in
                guard ds.typeScale.contains(where: { $0.role == role }) else {
                    throw StudioToolError.notFound(kind: "type style", id: role)
                }
                context.store.deleteTypeStyle(role: role, in: ds.id)
                return ["deleted": .string(role)]
            }
        },
        StudioTool(descriptor(.dsDensitySet, "set-density", "Set the density profile", inputs: [
            "profile": ToolInput.text("compact, default or comfortable")
        ], required: ["profile"])) { context in
            _ = try context.arguments.requiredText("profile")
            let profile = try context.arguments.choice("profile", DensityProfile.self) ?? .default
            return try context.editDesignSystem { ds in
                context.store.setDensityProfile(profile, in: ds.id)
                return ["profile": .string(profile.rawValue), "row_height_px": .int(profile.rowHeightPx)]
            }
        },
        StudioTool(descriptor(.dsLayoutGridSet, "set-grid", "Change the layout grid and breakpoints", inputs: [
            "base_unit_px": ToolInput.integer("Base unit, 2 to 8"),
            "columns": ToolInput.integer("Columns, 1 to 24"),
            "gutter_px": ToolInput.integer("Gutter, 8 to 32"),
            "max_width_px": ToolInput.integer("Content width, 320 to 3840"),
            "breakpoints": ToolInput.list("Full replacement list of {name, min_width_px, columns, gutter_px}", items: "object")
        ])) { context in
            let args = context.arguments
            try context.requireAny(["base_unit_px", "columns", "gutter_px", "max_width_px", "breakpoints"])
            return try context.editDesignSystem { ds in
                var grid = ds.layoutGrid
                assign(try args.int("base_unit_px", in: 2...8), to: &grid.baseUnitPx)
                assign(try args.int("columns", in: 1...24), to: &grid.columns)
                assign(try args.int("gutter_px", in: 8...32), to: &grid.gutterPx)
                assign(try args.int("max_width_px", in: 320...3840), to: &grid.maxWidthPx)
                if let inputs = try args.decode("breakpoints", as: [BreakpointInput].self) {
                    let ids = inputs.map { PathValidator.slugify($0.name) }
                    guard !inputs.isEmpty, !ids.contains(""), Set(ids).count == ids.count else {
                        throw StudioToolError.invalidArgument(name: "breakpoints", reason: "give at least one, each with a different name")
                    }
                    for item in inputs {
                        try context.inRange(item.min_width_px, 0...7680, "breakpoints.min_width_px")
                        try context.inRange(item.columns, 1...24, "breakpoints.columns")
                        try context.inRange(item.gutter_px, 0...64, "breakpoints.gutter_px")
                    }
                    grid.breakpoints = zip(ids, inputs)
                        .map { LayoutBreakpoint(id: $0, name: $1.name, minWidthPx: $1.min_width_px, columns: $1.columns, gutterPx: $1.gutter_px) }
                        .sorted { $0.minWidthPx < $1.minWidthPx }
                }
                context.store.updateLayoutGrid(grid, in: ds.id)
                return ["layout_grid": try ToolValue(encoding: grid)]
            }
        },
        StudioTool(descriptor(.dsZLayersSet, "set-z-layers", "Add, change or remove z-index layers", inputs: [
            "layers": ToolInput.list("Layers to add or change by name: {name, value, usage?}", items: "object"),
            "remove": ToolInput.list("Layer names to remove")
        ])) { context in
            try context.requireAny(["layers", "remove"])
            return try context.editDesignSystem { ds in
                var layers = ds.zIndexLayers
                try removeItems(context.arguments.textList("remove"), from: &layers, argument: "remove") { $0.name }
                for item in try context.arguments.decode("layers", as: [LayerInput].self) ?? [] {
                    let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty else { throw StudioToolError.invalidArgument(name: "layers", reason: "every layer needs a name") }
                    if let index = layers.firstIndex(where: { $0.name.lowercased() == name.lowercased() }) {
                        layers[index].value = item.value
                        assign(item.usage, to: &layers[index].usage)
                    } else {
                        layers.append(ZIndexLayerToken(id: name.lowercased(), name: name, value: item.value, usage: item.usage ?? ""))
                    }
                }
                layers.sort { $0.value < $1.value }
                context.store.updateZIndexLayers(layers, in: ds.id)
                return ["layers": try ToolValue(encoding: layers)]
            }
        }
    ]

    private static func contrastReport(_ ds: DesignSystemModel, variants: [ThemeVariant]) -> StudioToolOutput {
        var failing = 0
        var pairs: [ToolValue] = []
        for variant in variants {
            for audit in ColorScience.auditContrastMatrix(for: ds, variant: variant) {
                let passes = audit.passesWCAG && audit.passesAPCA
                if !passes { failing += 1 }
                pairs.append([
                    "mode": .string(variant.rawValue),
                    "foreground": .string(audit.foregroundToken), "foreground_hex": .string(audit.foregroundHex),
                    "background": .string(audit.backgroundToken), "background_hex": .string(audit.backgroundHex),
                    "wcag_ratio": .number(audit.wcagRatio), "apca_lc": .number(audit.apcaLc),
                    "passes": .bool(passes), "suggested_hex": .string(audit.suggestedFixedHex)
                ])
            }
        }
        return [
            "system": .string(ds.id), "failing": .int(failing), "pairs": .array(pairs),
            "min_wcag": .number(ds.guardrails.minWcagContrast), "min_apca": .number(ds.guardrails.minApcaBodyLc)
        ]
    }
}
