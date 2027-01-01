import Foundation

extension StudioStore {
    var directionArchive: DirectionArchive { DirectionArchive(root: persistence.rootURL) }

    @discardableResult
    public func exploreDirections(
        projectID: String, threadID: String, briefRevision: Int, brief: String, headline: String, body: String, action: String
    ) async throws -> DesignerDirectionBoard {
        try await exploreDirections(DirectionRequest(
            project: projectID, thread: threadID, revision: briefRevision, requestID: UUID().uuidString,
            brief: brief, audience: "", headline: headline, body: body, action: action, product: nil,
            references: [], exclusions: [], lessonIDs: [], trialIDs: [], rights: nil, count: 3, widths: [390, 820, 1440]))
    }

    func exploreDirections(_ request: DirectionRequest) async throws -> DesignerDirectionBoard {
        try request.validate()
        let sources = try DirectionSources(store: self, request: request)
        if let cached = try request.existing(in: directionArchive.read()) {
            return try sources.checked(cached)
        }
        let snapshot = try designerThread(projectID: request.project, threadID: request.thread)
        guard let brief = snapshot.brief, brief.threadID == request.thread, brief.projectID == request.project,
              brief.revision == request.revision else {
            throw StudioToolError.failed("Choose an existing project brief at its current revision.")
        }
        let lessons = try request.lessonIDs.map { id in
            guard let lesson = designLessons.first(where: { $0.id == id }) else {
                throw StudioToolError.notFound(kind: "design lesson", id: id)
            }
            return lesson
        }
        let trials = try request.trialIDs.map { id in
            guard let trial = designTrials.first(where: { $0.id == id }) else {
                throw StudioToolError.notFound(kind: "design trial", id: id)
            }
            return trial
        }
        let brand = sources.brand
        let feedback = snapshot.events.last(where: { $0.kind == .feedback })?.message ?? ""
        let remembered = brandDirectionNotes(projectID: request.project, systemID: sources.system.id)
        let content = [brief.summary, remembered, feedback, request.brief, request.audience, request.headline, brand.idea]
            + brand.voice + brand.rules + request.exclusions + lessons.map(\.lesson) + trials.flatMap(\.notes)
        let options = await ArtDirectionExplorerService.explore(
            brief: content.joined(separator: "\n"), baseSystem: sources.system)
        let styles = DesignerDirection.Style.allCases.prefix(request.count)
        let directions = zip(styles, options.candidates).map(DesignerDirection.init)
        guard directions.count == request.count else { throw StudioToolError.failed("Could not prepare enough distinct directions.") }
        let board = DesignerDirectionBoard(
            id: UUID().uuidString, systemID: sources.system.id, systemRevision: sources.system.computeLockSha256(),
            brandName: brand.name.isEmpty ? sources.system.name : brand.name, sourceBrief: brief,
            decisionRevision: snapshot.decisionRevision, voice: brand.voice, rules: brand.rules,
            directions: directions, lessons: lessons, trials: trials, warnings: sources.warnings, request: request,
            marks: sources.artwork.map(\.mark))
        let latest = try DirectionSources(store: self, request: request)
        guard try isCurrentDirectionBoard(board), latest.system == sources.system, latest.brand == brand,
              latest.artwork.map(\.mark) == board.marks else {
            throw StudioToolError.failed("Brand inputs changed. Review the latest brief and try again.")
        }
        directionBoards = try directionArchive.update { boards in
            if try request.existing(in: boards) == nil { boards.insert(board, at: 0) }
        }
        return try request.existing(in: directionBoards) ?? board
    }

    public func directionBoard(id: String, projectID: String) throws -> DesignerDirectionBoard {
        guard let board = try directionArchive.read().first(where: { $0.id == id && $0.projectID == projectID }) else {
            throw StudioToolError.notFound(kind: "comparison board", id: id)
        }
        var current = try DirectionSources(store: self, request: board.request).checked(board)
        if try !isCurrentDirectionBoard(board) {
            current.warnings.append("The brief or feedback changed. Start a new comparison before saving more choices.")
        }
        return current
    }

    func isCurrentDirectionBoard(_ board: DesignerDirectionBoard) throws -> Bool {
        let snapshot = try designerThread(projectID: board.projectID, threadID: board.threadID)
        return snapshot.brief == board.sourceBrief && snapshot.decisionRevision == board.decisionRevision
    }

    public func directionHTML(boardID: String, directionID: String?, width: Int? = nil) throws -> String {
        guard let board = try directionArchive.read().first(where: { $0.id == boardID }) else {
            throw StudioToolError.notFound(kind: "comparison board", id: boardID)
        }
        let sources = try DirectionSources(store: self, request: board.request)
        let checked = try sources.checked(board)
        return try DirectionPreview.render(board: checked, directionID: directionID, artwork: sources.artwork, width: width)
    }
}

private extension DirectionRequest {
    func validate() throws {
        let keys = [project, thread, requestID]
        let copy = [brief, headline, body, action]
        let notes = references + exclusions + lessonIDs + trialIDs
        let values = keys + copy + notes + [audience, product ?? "", rights ?? ""]
        guard revision > 0, (2...3).contains(count), (1...6).contains(widths.count),
              Set(widths).count == widths.count, widths.allSatisfy({ (280...3840).contains($0) }),
              keys.allSatisfy({ $0.count <= 160 }), notes.count <= 40,
              (keys + copy).allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
              values.allSatisfy({ $0.count <= 4000 && SecretRedactor.redact($0) == $0 }) else {
            throw StudioToolError.failed("Supply a scoped brief, fixed copy and 2 or 3 directions with distinct widths from 280 to 3840.")
        }
    }

    func existing(in boards: [DesignerDirectionBoard]) throws -> DesignerDirectionBoard? {
        guard let board = boards.first(where: {
            $0.projectID == project && $0.threadID == thread && $0.request.requestID == requestID
        }) else { return nil }
        guard board.request == self else {
            throw StudioToolError.invalidArgument(name: "request_id", reason: "already used with different inputs")
        }
        return board
    }
}

private extension DesignerDirection {
    init(style: Style, candidate: ArtDirectionCandidate) {
        id = candidate.id
        self.style = style
        accent = candidate.designSystem.resolvedColorHex(named: "color.accent", fallback: "#dc2626")
        switch style {
        case .index:
            title = "Product index"
            composition = "Split workspace"
            navigation = "Compact section links"
            typography = "System sans with a tight hierarchy"
            imagery = "Grid of brand colors"
            motion = "Instant changes"
            interaction = "Direct jump to details"
            rationale = "Show the product structure at a glance. A shorter headline leaves room for the visual index."
        case .editorial:
            title = "Editorial lead"
            composition = "Sequential reading column"
            navigation = "Centered masthead"
            typography = "Large serif headline"
            imagery = "Full-width typographic specimen"
            motion = "Brief fade"
            interaction = "Inline disclosure"
            rationale = "Lead with the story and reveal supporting information on demand. The action sits farther down the page."
        case .gallery:
            title = "Identity study"
            composition = "Visual lead with offset copy"
            navigation = "Section menu"
            typography = "Measured monospaced text"
            imagery = "Concentric color study"
            motion = "Short slide"
            interaction = "Focused detail panel"
            rationale = "Give the identity a strong first impression. The visual takes priority over dense product details."
        }
    }
}
