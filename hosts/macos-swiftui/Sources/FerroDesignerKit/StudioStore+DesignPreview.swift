import Foundation

/// Before and After in App Designer: the running page as it is, and with the project's design
/// system applied to it.
public extension StudioStore {
    /// The stylesheet After puts on the page. Nil while the project has no design system.
    var designPreviewStylesheet: DesignPreviewStylesheet? {
        projectDesignSystem.map(DesignPreviewStylesheet.init(designSystem:))
    }

    /// Shows a side on the running page and returns what the page reported. Opens App Designer
    /// and waits for the page, so a tool can call it from anywhere.
    @discardableResult
    func setDesignPreviewSide(_ side: DesignPreviewSide) async throws -> DesignPreviewReport {
        let surface = try await loadedPreviewSurface()
        appDesigner.previewSide = side
        return try await showDesignPreview(on: surface)
    }

    /// The person chose a side. The control follows at once, and the page when it answers.
    func showDesignPreviewSide(_ side: DesignPreviewSide) {
        appDesigner.previewSide = side
        Task { await syncDesignPreview() }
    }

    /// Puts the chosen side on the page again: after the page loads, and after the design
    /// system changes. Does nothing while no page is showing.
    @discardableResult
    func syncDesignPreview() async -> DesignPreviewReport? {
        guard liveRepoURL != nil, let surface = appDesigner.surface, surface.isPageLoaded else { return nil }
        return try? await showDesignPreview(on: surface)
    }

    private func showDesignPreview(on surface: any AppPreviewSurface) async throws -> DesignPreviewReport {
        do {
            guard let sheet = designPreviewStylesheet else { throw DesignPreviewProblem.noDesignSystem }
            let side = appDesigner.previewSide
            let raw = try await surface.evaluate(DesignPreviewBridge.showScript(sheet, side: side))
            guard let reply = try? JSONDecoder().decode(DesignPreviewBridge.Reply.self, from: Data(raw.utf8)) else {
                throw DesignPreviewProblem.unreadableAnswer
            }
            let report = DesignPreviewReport(
                side: side,
                systemName: sheet.systemName,
                systemVersion: sheet.systemVersion,
                pageIsLight: reply.light,
                propertyCount: sheet.propertyNames.count,
                changes: reply.changes,
                skippedPropertyNames: sheet.skippedPropertyNames)
            appDesigner.previewReport = report
            appDesigner.previewError = nil
            return report
        } catch {
            appDesigner.previewReport = nil
            appDesigner.previewError = error.localizedDescription
            throw error
        }
    }
}
