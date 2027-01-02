import Foundation
@testable import FerroDesignerKit

/// A page that answers the first question it knows, in the order given. Some scripts name more
/// than one marker (the capture script names the preview's stylesheet too), so the order
/// decides which answer a script gets.
@MainActor
final class ScriptedPage: AppPreviewSurface {
    var isPageLoaded = true
    var renderedSize: CGSize? = CGSize(width: 1200, height: 800)
    var replies: [(marker: String, answer: String)] = []
    private(set) var scripts: [String] = []

    func evaluate(_ script: String) async throws -> String {
        scripts.append(script)
        return replies.first { script.contains($0.marker) }?.answer ?? "ok"
    }

    func capturePNG() async -> Data? { nil }
}
