import Foundation

public enum DesignLessonKind: String, CaseIterable, Codable, Sendable {
    case technique, good, neutral, bad

    public var title: String {
        switch self {
        case .technique: return "Technique"
        case .good: return "Do"
        case .neutral: return "It depends"
        case .bad: return "Avoid"
        }
    }
}

public enum DesignSurface: String, CaseIterable, Codable, Sendable { case web, desktop, mobile, brand, image, motion, scene }

/// Something learned by building and looking: what to do, why, and what showed it.
public struct DesignLesson: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var kind: DesignLessonKind
    public var surfaces: [DesignSurface]
    public var lesson: String
    public var why: String
    /// Code or steps.
    public var how: String
    public var evidence: [String]

    /// How many of the question's words this lesson has, and how prominent they are. Title words count most.
    func match(_ question: LessonQuestion) -> (words: Int, score: Int) {
        let head = LessonQuestion.words(title), body = LessonQuestion.words([lesson, why, how].joined(separator: " "))
        var found = (words: 0, score: 0)
        for word in question.subject {
            let points = (head.contains { word.matches($0) } ? 5 : 0) + (body.contains { word.matches($0) } ? 2 : 0)
            if points > 0 { found = (found.words + 1, found.score + points) }
        }
        return found
    }
}

/// A question in plain words, reduced to the words that say what it is about.
struct LessonQuestion {
    struct Word: Hashable {
        let stem: String

        /// "errors" finds "error", and "blending" finds "blend". Short words must be the same.
        func matches(_ other: String) -> Bool { other == stem || (stem.count > 3 && other.hasPrefix(stem)) }

        init(_ word: String) {
            let ending = ["ing", "ed", "es", "s"].first { word.hasSuffix($0) && word.count - $0.count > 3 && !word.hasSuffix("ss") }
            stem = String(word.dropLast(ending?.count ?? 0))
        }
    }

    private static let fillers: Set<String> = Set("""
    a about all also am an and any are as at be been but by can could did do does for from get had has have how i if in into is it its
    just like make may me might my need not of on or our out please shall should so some than that the their them then there these they
    this those to too up us use very want was we were what when where which while who why will with would you your
    """.split(whereSeparator: \.isWhitespace).map(String.init))

    let isEmpty: Bool
    let subject: Set<Word>

    init(_ text: String) {
        let words = Self.words(text)
        isEmpty = words.isEmpty
        subject = Set(words.subtracting(Self.fillers).map(Word.init))
    }

    static func words(_ text: String) -> Set<String> {
        Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
    }
}

extension StudioStore {
    /// Saved lessons first, then the built-in ones that haven't been changed.
    public var designLessons: [DesignLesson] {
        let saved = Set(savedLessons.map(\.id))
        return savedLessons + DesignLesson.builtIn.filter { !saved.contains($0.id) }
    }

    public func findLessons(query: String, kind: DesignLessonKind? = nil, surface: DesignSurface? = nil) -> [DesignLesson] {
        let question = LessonQuestion(query)
        let allowed = designLessons.filter { lesson in
            (kind == nil || lesson.kind == kind) && (surface.map(lesson.surfaces.contains) ?? true)
        }
        if question.isEmpty { return allowed }
        let found = allowed.map { (lesson: $0, match: $0.match(question)) }
        // A lesson with half the words of the best one, or fewer, is about something else.
        let most = found.map(\.match.words).max() ?? 0
        return found.filter { $0.match.words * 2 > most }
            .sorted { ($0.match.words, $0.match.score) > ($1.match.words, $1.match.score) }
            .map(\.lesson)
    }

    func saveLessons(_ change: (inout [DesignLesson]) -> Void) throws {
        var all = persistence.loadDesignLessons()
        change(&all)
        try persistence.saveDesignLessons(all)
        savedLessons = all
    }
}
