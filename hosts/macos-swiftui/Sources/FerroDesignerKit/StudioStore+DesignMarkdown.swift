import Foundation

/// DESIGN.md files: what one would change in a design system, and applying it.
public extension StudioStore {
    /// What a DESIGN.md text would change in a design system. Saves nothing.
    func planDesignMarkdown(
        _ text: String,
        source: String = "",
        layers: Set<DesignMarkdownLayer> = DesignMarkdownLayer.standard,
        in systemID: String? = nil
    ) throws -> DesignMarkdownPlan {
        guard let index = designSystemIndex(systemID) else { throw DesignPreviewProblem.noDesignSystem }
        let document = try DesignMarkdownReader().document(from: text)
        return DesignMarkdownApplication(document: document, source: source).plan(for: designSystems[index], layers: layers)
    }

    /// Applies a DESIGN.md text to a design system and saves it. One undo step takes it back.
    @discardableResult
    func applyDesignMarkdown(
        _ text: String,
        source: String = "",
        layers: Set<DesignMarkdownLayer> = DesignMarkdownLayer.standard,
        in systemID: String? = nil
    ) throws -> DesignMarkdownPlan {
        let plan = try planDesignMarkdown(text, source: source, layers: layers, in: systemID)
        guard plan.changesTheSystem, let index = designSystemIndex(systemID) else { return plan }
        recordSnapshot()
        designSystems[index] = plan.result
        _ = try? persistence.saveDesignSystem(designSystems[index])
        scheduleMultiRepoRippleRecompute()
        log("design_md", "Applied \(plan.documentName) to \(plan.systemName)")
        return plan
    }
}
