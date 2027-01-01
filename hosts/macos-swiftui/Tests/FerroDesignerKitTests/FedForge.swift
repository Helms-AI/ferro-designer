import Foundation
@testable import FerroDesignerKit

/// A generator the test feeds the answer to, piece by piece. It serves one generation. No model runs.
final class FedForge: AssetGenerating, @unchecked Sendable {
    private let pieces: AsyncStream<String>
    private let feed: AsyncStream<String>.Continuation

    init() {
        (pieces, feed) = AsyncStream.makeStream(of: String.self)
    }

    /// The next piece of the answer arrives.
    func send(_ piece: String) { feed.yield(piece) }

    /// The answer ends.
    func end() { feed.finish() }

    func generate(
        prompt: String, modelID: String, providerLabel: String, palette: ThemePalette, currentAsset: ForgeAsset?
    ) async -> Result<ForgeAsset, ForgeGenerationError> {
        .failure(.harnessFailed("the store must ask for the draft"))
    }

    func generate(
        _ request: ForgeGenerationRequest, onDraft: @escaping @Sendable (ForgeDraft) -> Void
    ) async -> Result<ForgeAsset, ForgeGenerationError> {
        var reader = ForgeAnswerReader()
        var answer = ""
        for await piece in pieces {
            answer += piece
            if reader.read(piece), reader.draft.stage != nil { onDraft(reader.draft) }
        }
        if Task.isCancelled { return .failure(.cancelled) }
        guard let asset = LiveHarnessAssetGenerator.decodePayload(
            from: answer, prompt: request.prompt, providerLabel: request.providerLabel
        ) else {
            return .failure(.invalidPayload("the answer is no asset"))
        }
        return .success(asset)
    }
}
