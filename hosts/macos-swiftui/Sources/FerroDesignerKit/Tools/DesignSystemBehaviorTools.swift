import Foundation

/// Interaction, guardrails, motion, copy, icons and charts.
extension DesignSystemTools {
    private enum LineCap: String, CaseIterable { case round, square, butt }
    private enum LineJoin: String, CaseIterable { case round, miter, bevel }
    private enum ReducedMotion: String, CaseIterable {
        case opacityFade = "opacity-fade"
        case instant
    }
    private enum PaletteMode: String, CaseIterable { case dark, light }

    private struct SpringInput: Decodable {
        let id: String
        let name: String?
        let stiffness: Double?
        let damping: Double?
        let mass: Double?
        let usage: String?
    }

    private struct ChoreographyInput: Decodable {
        let id: String
        let name: String?
        let stagger_ms: Int?
        let enter_ms: Int?
        let exit_ms: Int?
        let easing: String?
    }

    private struct ExampleInput: Decodable {
        let id: String?
        let `do`: String
        let dont: String
        let context: String?
    }

    static let behaviorTools: [StudioTool] = [
        StudioTool(descriptor(.dsInteractionStatesSet, "set-states", "Change focus, hover, pressed, disabled and loading behavior", inputs: [
            "focus_ring_color": ToolInput.text("Focus ring color, #rrggbb"),
            "focus_ring_width_px": ToolInput.number("Width, 1 to 4"),
            "focus_ring_offset_px": ToolInput.number("Offset, 0 to 6"),
            "hover_opacity": ToolInput.number("0.7 to 1"),
            "active_scale": ToolInput.number("0.92 to 1"),
            "disabled_opacity": ToolInput.number("0.3 to 0.75"),
            "skeleton_shimmer_ms": ToolInput.integer("600 to 2400")
        ])) { context in
            let args = context.arguments
            try context.requireAny(["focus_ring_color", "focus_ring_width_px", "focus_ring_offset_px", "hover_opacity", "active_scale", "disabled_opacity", "skeleton_shimmer_ms"])
            return try context.editDesignSystem { ds in
                var spec = ds.interactionStates
                assign(try context.hexColor("focus_ring_color"), to: &spec.focusRingColor)
                assign(try args.double("focus_ring_width_px", in: 1...4), to: &spec.focusRingWidthPx)
                assign(try args.double("focus_ring_offset_px", in: 0...6), to: &spec.focusRingOffsetPx)
                assign(try args.double("hover_opacity", in: 0.7...1), to: &spec.hoverOpacity)
                assign(try args.double("active_scale", in: 0.92...1), to: &spec.activeScale)
                assign(try args.double("disabled_opacity", in: 0.3...0.75), to: &spec.disabledOpacity)
                assign(try args.int("skeleton_shimmer_ms", in: 600...2400), to: &spec.skeletonShimmerMs)
                context.store.updateInteractionStates(spec, in: ds.id)
                return ["interaction_states": try ToolValue(encoding: spec)]
            }
        },
        StudioTool(descriptor(.dsGuardrailsSet, "set-guardrails", "Change the design guardrails that audits enforce", inputs: [
            "max_badges_per_row": ToolInput.integer("1 to 4"),
            "single_primary_cta": ToolInput.flag("Allow only one primary button per surface"),
            "min_desktop_hit_target_px": ToolInput.integer("20 to 44"),
            "min_touch_hit_target_px": ToolInput.integer("36 to 56"),
            "forbid_double_arrow_pickers": ToolInput.flag("Forbid up/down arrows on pickers"),
            "preserve_technical_casing": ToolInput.flag("Keep the casing of code identifiers"),
            "min_wcag_contrast": ToolInput.number("3 to 7"),
            "min_apca_body_lc": ToolInput.number("45 to 90"),
            "require_reduced_motion": ToolInput.flag("Require a reduced-motion fallback")
        ])) { context in
            let args = context.arguments
            try context.requireAny(["max_badges_per_row", "single_primary_cta", "min_desktop_hit_target_px", "min_touch_hit_target_px", "forbid_double_arrow_pickers", "preserve_technical_casing", "min_wcag_contrast", "min_apca_body_lc", "require_reduced_motion"])
            return try context.editDesignSystem { ds in
                var policy = ds.guardrails
                assign(try args.int("max_badges_per_row", in: 1...4), to: &policy.maxBadgesPerRow)
                assign(try args.bool("single_primary_cta"), to: &policy.singlePrimaryCtaPerSurface)
                assign(try args.int("min_desktop_hit_target_px", in: 20...44), to: &policy.minDesktopHitTargetPx)
                assign(try args.int("min_touch_hit_target_px", in: 36...56), to: &policy.minTouchHitTargetPx)
                assign(try args.bool("forbid_double_arrow_pickers"), to: &policy.forbidDoubleArrowPickers)
                assign(try args.bool("preserve_technical_casing"), to: &policy.preserveTechnicalCasing)
                assign(try args.double("min_wcag_contrast", in: 3...7), to: &policy.minWcagContrast)
                assign(try args.double("min_apca_body_lc", in: 45...90), to: &policy.minApcaBodyLc)
                assign(try args.bool("require_reduced_motion"), to: &policy.requireReducedMotionFallback)
                context.store.updateGuardrails(policy, in: ds.id)
                return ["guardrails": try ToolValue(encoding: policy)]
            }
        },
        StudioTool(descriptor(.dsMotionSet, "set-motion", "Add, change or remove springs and choreographies, and set the reduced-motion policy", inputs: [
            "springs": ToolInput.list("Springs to add or change by id: {id, name?, stiffness, damping, mass?, usage?}", items: "object"),
            "remove_springs": ToolInput.list("Spring ids to remove"),
            "choreographies": ToolInput.list("Choreographies to add or change by id: {id, name?, stagger_ms?, enter_ms, exit_ms, easing?}", items: "object"),
            "remove_choreographies": ToolInput.list("Choreography ids to remove"),
            "reduced_motion": ToolInput.text("opacity-fade or instant"),
            "reduced_motion_max_ms": ToolInput.integer("0 to 250"),
            "disable_parallax": ToolInput.flag("Turn off parallax in reduced motion"),
            "disable_scale": ToolInput.flag("Turn off scaling in reduced motion")
        ])) { context in
            let args = context.arguments
            try context.requireAny(["springs", "remove_springs", "choreographies", "remove_choreographies", "reduced_motion", "reduced_motion_max_ms", "disable_parallax", "disable_scale"])
            return try context.editDesignSystem { ds in
                var spec = ds.motionStudio
                try removeItems(args.textList("remove_springs"), from: &spec.springs, argument: "remove_springs") { $0.id }
                try removeItems(args.textList("remove_choreographies"), from: &spec.choreographies, argument: "remove_choreographies") { $0.id }
                for item in try args.decode("springs", as: [SpringInput].self) ?? [] {
                    let index = spec.springs.firstIndex { $0.id == item.id }
                    let current = index.map { spec.springs[$0] }
                    guard let stiffness = item.stiffness ?? current?.stiffness, let damping = item.damping ?? current?.damping, !item.id.isEmpty else {
                        throw StudioToolError.invalidArgument(name: "springs", reason: "a new spring needs an id, stiffness and damping")
                    }
                    try context.inRange(stiffness, 1...2000, "springs.stiffness")
                    try context.inRange(damping, 0...200, "springs.damping")
                    try context.inRange(item.mass, 0.05...20, "springs.mass")
                    let next = SpringRecipe(
                        id: item.id, name: item.name ?? current?.name ?? item.id, stiffness: stiffness, damping: damping,
                        mass: item.mass ?? current?.mass ?? 1, usage: item.usage ?? current?.usage ?? ""
                    )
                    if let index { spec.springs[index] = next } else { spec.springs.append(next) }
                }
                for item in try args.decode("choreographies", as: [ChoreographyInput].self) ?? [] {
                    let index = spec.choreographies.firstIndex { $0.id == item.id }
                    let current = index.map { spec.choreographies[$0] }
                    guard let enter = item.enter_ms ?? current?.enterDurationMs, let exit = item.exit_ms ?? current?.exitDurationMs, !item.id.isEmpty else {
                        throw StudioToolError.invalidArgument(name: "choreographies", reason: "a new choreography needs an id, enter_ms and exit_ms")
                    }
                    try context.inRange(enter, 0...5000, "choreographies.enter_ms")
                    try context.inRange(exit, 0...5000, "choreographies.exit_ms")
                    try context.inRange(item.stagger_ms, 0...1000, "choreographies.stagger_ms")
                    let next = ChoreographyRecipe(
                        id: item.id, name: item.name ?? current?.name ?? item.id, staggerMs: item.stagger_ms ?? current?.staggerMs ?? 0,
                        enterDurationMs: enter, exitDurationMs: exit, easingToken: item.easing ?? current?.easingToken ?? "ease.standard"
                    )
                    if let index { spec.choreographies[index] = next } else { spec.choreographies.append(next) }
                }
                assign(try args.choice("reduced_motion", ReducedMotion.self)?.rawValue, to: &spec.reducedMotion.strategy)
                assign(try args.int("reduced_motion_max_ms", in: 0...250), to: &spec.reducedMotion.maxDurationMs)
                assign(try args.bool("disable_parallax"), to: &spec.reducedMotion.disableParallax)
                assign(try args.bool("disable_scale"), to: &spec.reducedMotion.disableScale)
                context.store.updateMotionSpec(spec, in: ds.id)
                return ["motion": try ToolValue(encoding: spec)]
            }
        },
        StudioTool(descriptor(.dsMicrocopyRulesSet, "set-microcopy", "Change the microcopy rules and examples", inputs: [
            "examples": ToolInput.list("Examples to add, or change by id: {id?, do, dont, context?}", items: "object"),
            "remove_examples": ToolInput.list("Example ids to remove"),
            "cta_templates": ToolInput.list("Full replacement list of button label templates"),
            "forbid_vague_ctas": ToolInput.list("Full replacement list of forbidden button labels"),
            "error_what_happened": ToolInput.text("Error rule: how to say what failed"),
            "error_why": ToolInput.text("Error rule: how to explain the cause"),
            "error_next_step": ToolInput.text("Error rule: how to give the next step"),
            "forbid_exclamation_marks": ToolInput.flag("Forbid exclamation marks"),
            "forbid_machine_ids": ToolInput.flag("Forbid machine IDs in the interface")
        ])) { context in
            let args = context.arguments
            try context.requireAny(["examples", "remove_examples", "cta_templates", "forbid_vague_ctas", "error_what_happened", "error_why", "error_next_step", "forbid_exclamation_marks", "forbid_machine_ids"])
            return try context.editDesignSystem { ds in
                var rules = ds.microcopyRules
                try removeItems(args.textList("remove_examples"), from: &rules.examples, argument: "remove_examples") { $0.id }
                for item in try args.decode("examples", as: [ExampleInput].self) ?? [] {
                    if let id = item.id, let index = rules.examples.firstIndex(where: { $0.id == id }) {
                        rules.examples[index].doText = item.do
                        rules.examples[index].dontText = item.dont
                        assign(item.context, to: &rules.examples[index].context)
                    } else {
                        rules.examples.append(MicrocopyExample(id: item.id ?? UUID().uuidString, doText: item.do, dontText: item.dont, context: item.context ?? ""))
                    }
                }
                assign(try context.phrases("cta_templates"), to: &rules.ctaTemplates)
                assign(try context.phrases("forbid_vague_ctas"), to: &rules.forbidVagueCtas)
                assign(args.text("error_what_happened"), to: &rules.errorFormula.whatHappened)
                assign(args.text("error_why"), to: &rules.errorFormula.why)
                assign(args.text("error_next_step"), to: &rules.errorFormula.nextStep)
                assign(try args.bool("forbid_exclamation_marks"), to: &rules.forbidExclamationMarks)
                assign(try args.bool("forbid_machine_ids"), to: &rules.forbidMachineIdsInUI)
                context.store.updateMicrocopyRules(rules, in: ds.id)
                return ["microcopy": try ToolValue(encoding: rules)]
            }
        },
        StudioTool(descriptor(.dsIconographySet, "set-iconography", "Change the icon drawing rules", inputs: [
            "stroke_width_px": ToolInput.number("1 to 2.5"),
            "line_cap": ToolInput.text("round, square or butt"),
            "line_join": ToolInput.text("round, miter or bevel"),
            "grid_sizes_px": ToolInput.list("Icon sizes, 8 to 128", items: "integer"),
            "optical_padding_px": ToolInput.number("0 to 4"),
            "corner_radius_px": ToolInput.number("0 to 4")
        ])) { context in
            let args = context.arguments
            try context.requireAny(["stroke_width_px", "line_cap", "line_join", "grid_sizes_px", "optical_padding_px", "corner_radius_px"])
            return try context.editDesignSystem { ds in
                var spec = ds.iconography
                assign(try args.double("stroke_width_px", in: 1...2.5), to: &spec.strokeWidthPx)
                assign(try args.choice("line_cap", LineCap.self)?.rawValue, to: &spec.lineCap)
                assign(try args.choice("line_join", LineJoin.self)?.rawValue, to: &spec.lineJoin)
                if let raw = args.textList("grid_sizes_px") {
                    let sizes = raw.compactMap(Int.init)
                    guard !sizes.isEmpty, sizes.count == raw.count, sizes.allSatisfy((8...128).contains) else {
                        throw StudioToolError.invalidArgument(name: "grid_sizes_px", reason: "expected whole numbers from 8 to 128")
                    }
                    spec.gridSizesPx = Set(sizes).sorted()
                }
                assign(try args.double("optical_padding_px", in: 0...4), to: &spec.opticalPaddingPx)
                assign(try args.double("corner_radius_px", in: 0...4), to: &spec.cornerRadiusPx)
                context.store.updateIconography(spec, in: ds.id)
                return ["iconography": try ToolValue(encoding: spec)]
            }
        },
        StudioTool(descriptor(.dsDatavizSet, "set-dataviz", "Change chart axis, gridline and numeral settings", inputs: [
            "axis_opacity": ToolInput.number("0.1 to 0.8"),
            "gridline_opacity": ToolInput.number("0.04 to 0.4"),
            "use_tabular_nums": ToolInput.flag("Use fixed-width numerals in charts")
        ])) { context in
            let args = context.arguments
            try context.requireAny(["axis_opacity", "gridline_opacity", "use_tabular_nums"])
            return try context.editDesignSystem { ds in
                var spec = ds.dataViz
                assign(try args.double("axis_opacity", in: 0.1...0.8), to: &spec.axisOpacity)
                assign(try args.double("gridline_opacity", in: 0.04...0.4), to: &spec.gridlineOpacity)
                assign(try args.bool("use_tabular_nums"), to: &spec.useTabularNums)
                context.store.updateDesignSystem(ds.id) { $0.dataViz = spec }
                return ["dataviz": try ToolValue(encoding: spec)]
            }
        },
        StudioTool(descriptor(.dsDatavizRegenerate, "regenerate-dataviz", "Rebuild the chart palettes from the accent color", inputs: [
            "mode": ToolInput.text("dark or light (default: the mode last previewed)")
        ])) { context in
            let mode = try context.arguments.choice("mode", PaletteMode.self)
            return try context.editDesignSystem { ds in
                context.store.regenerateDataVizPalettes(isDark: mode.map { $0 == .dark }, in: ds.id)
                return ["dataviz": try ToolValue(encoding: context.store.designSystem(withID: ds.id)?.dataViz ?? ds.dataViz)]
            }
        }
    ]
}
