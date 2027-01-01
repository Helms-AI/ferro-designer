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

    /// 0 when a word of `words` is missing. Title words count most.
    func score(_ words: [String]) -> Int {
        let head = title.lowercased(), body = [lesson, why, how].joined(separator: " ").lowercased()
        var total = 1
        for word in words {
            let points = (head.contains(word) ? 5 : 0) + (body.contains(word) ? 2 : 0)
            if points == 0 { return 0 }
            total += points
        }
        return total
    }
}

extension StudioStore {
    /// Saved lessons first, then the built-in ones that haven't been changed.
    public var designLessons: [DesignLesson] {
        let saved = Set(savedLessons.map(\.id))
        return savedLessons + DesignLesson.builtIn.filter { !saved.contains($0.id) }
    }

    public func findLessons(query: String, kind: DesignLessonKind? = nil, surface: DesignSurface? = nil) -> [DesignLesson] {
        let words = query.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        var found: [(lesson: DesignLesson, score: Int)] = []
        for lesson in designLessons {
            if let kind, lesson.kind != kind { continue }
            if let surface, !lesson.surfaces.contains(surface) { continue }
            let score = lesson.score(words)
            if score > 0 { found.append((lesson, score)) }
        }
        // `sorted` keeps the order of equal scores.
        return found.sorted { $0.score > $1.score }.map(\.lesson)
    }

    func saveLessons(_ change: (inout [DesignLesson]) -> Void) throws {
        var all = persistence.loadDesignLessons()
        change(&all)
        try persistence.saveDesignLessons(all)
        savedLessons = all
    }
}
