import Foundation

/// DESIGN.md files: the public library, a preview of what one changes, and applying it.
extension DesignSystemTools {
    private static let sourceInputs: [String: [String: String]] = [
        "name": ToolInput.text("Name from design_md_library, such as linear.app"),
        "path": ToolInput.text("Absolute path to a DESIGN.md file"),
        "content": ToolInput.text("The text of a DESIGN.md file"),
        "layers": ToolInput.list("Any of colors, typography, shape, guidance. Default: colors, typography, shape")
    ]

    static let designMarkdownTools: [StudioTool] = [
        StudioTool(descriptor(
            .designMdLibrary, verb: "design-md", "library", "List the DESIGN.md files of the public library that design_md_apply takes by name",
            writes: false, inputs: ["query": ToolInput.text("Part of a name, such as linear")], hasSystem: false, gate: .connectorNetwork
        )) { context in
            let found = try await context.store.designMarkdownLibrary.entries().matching(context.arguments.text("query") ?? "")
            return ["count": .int(found.count), "designs": .strings(found.map(\.id)), "library": "getdesign.md"]
        },
        StudioTool(descriptor(
            .designMdPlan, verb: "design-md", "plan", "Show what a DESIGN.md file would change in a design system. Changes nothing. Give exactly one of name, path or content",
            writes: false, inputs: sourceInputs
        )) { context in
            let file = try await designMarkdownFile(context)
            let system = try context.designSystem()
            let plan = try context.store.planDesignMarkdown(file.text, source: file.source, layers: try designMarkdownLayers(context), in: system.id)
            var output = describe(plan, source: file.source)
            output.fields["system"] = .string(system.id)
            output.fields["would_change"] = .bool(plan.changesTheSystem)
            return output
        },
        StudioTool(descriptor(
            .designMdApply, verb: "design-md", "apply", "Apply a DESIGN.md file to a design system: its colors, type and shape become the system's token values. Give exactly one of name, path or content",
            inputs: sourceInputs
        )) { context in
            let file = try await designMarkdownFile(context)
            let layers = try designMarkdownLayers(context)
            return try context.editDesignSystem { system in
                describe(try context.store.applyDesignMarkdown(file.text, source: file.source, layers: layers, in: system.id), source: file.source)
            }
        }
    ]

    private struct DesignMarkdownFile {
        let text: String
        let source: String
    }

    @MainActor
    private static func designMarkdownFile(_ context: StudioToolContext) async throws -> DesignMarkdownFile {
        let arguments = context.arguments
        guard ["name", "path", "content"].filter({ arguments.text($0) != nil }).count == 1 else {
            throw StudioToolError.failed("give exactly one of name, path or content")
        }
        if let content = arguments.text("content") { return DesignMarkdownFile(text: content, source: "pasted text") }
        if arguments.text("path") != nil {
            let url = try context.localPath("path")
            guard let text = try? String(contentsOf: url, encoding: .utf8) else {
                throw StudioToolError.failed("could not read \(url.path) as text")
            }
            return DesignMarkdownFile(text: text, source: url.path)
        }
        // Only a name reaches the network, so only a name needs the switch.
        guard !context.origin.isExternal || context.allowances.connectorNetwork else {
            throw StudioToolError.failed("\(StudioToolPolicyGate.connectorNetwork.rawValue) is off; turn it on in Settings > CLI/MCP or pass its --allow flag")
        }
        let library = context.store.designMarkdownLibrary
        let entry = try await library.entry(named: try arguments.requiredText("name"))
        return DesignMarkdownFile(text: try await library.text(of: entry), source: entry.url.absoluteString)
    }

    @MainActor
    private static func designMarkdownLayers(_ context: StudioToolContext) throws -> Set<DesignMarkdownLayer> {
        guard let names = context.arguments.textList("layers"), !names.isEmpty else { return DesignMarkdownLayer.standard }
        return Set(try names.map { raw -> DesignMarkdownLayer in
            guard let layer = DesignMarkdownLayer(rawValue: raw) else {
                let valid = DesignMarkdownLayer.allCases.map(\.rawValue).joined(separator: ", ")
                throw StudioToolError.invalidArgument(name: "layers", reason: "'\(raw)' is not one of \(valid)")
            }
            return layer
        })
    }

    private static func describe(_ plan: DesignMarkdownPlan, source: String) -> StudioToolOutput {
        [
            "design": .string(plan.documentName),
            "mode": .string(plan.documentIsLight ? "light" : "dark"),
            "source": .string(source),
            "layers": .strings(DesignMarkdownLayer.allCases.filter(plan.layers.contains).map(\.rawValue)),
            "summary": .string(plan.summary),
            "changes": .array(plan.changes.map { change in
                var fields: [String: ToolValue] = [
                    "token": .string(change.token),
                    "mode": .string(change.light.map { $0 ? "light" : "dark" } ?? "both"),
                    "before": .string(change.before),
                    "after": .string(change.after),
                    "from": .string(change.origin.rawValue)
                ]
                if let role = change.role { fields["role"] = .string(role) }
                return .object(fields)
            }),
            "rules_added": .strings(plan.rulesAdded),
            "replaces_type_scale": .bool(plan.replacesTypeScale),
            "unused_roles": .strings(plan.unusedColorRoles),
            "notes": .strings(plan.notes)
        ]
    }
}
