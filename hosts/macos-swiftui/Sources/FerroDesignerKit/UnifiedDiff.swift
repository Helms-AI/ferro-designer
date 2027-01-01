import Foundation

/// Builds a complete unified diff that `git apply` accepts.
public enum UnifiedDiff {
    private struct Line {
        let mark: Character
        let text: String
    }

    /// Returns an empty string when nothing changed. Empty `old` means a new file; empty `new` a deleted one.
    public static func make(path: String, old: String, new: String, context: Int = 3) -> String {
        guard old != new else { return "" }
        let oldLines = lines(old)
        let newLines = lines(new)
        let change = newLines.difference(from: oldLines)
        var removed = Set<Int>()
        var inserted = Set<Int>()
        for step in change {
            switch step {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }

        var script: [Line] = []
        var o = 0
        var n = 0
        while o < oldLines.count || n < newLines.count {
            if o < oldLines.count, removed.contains(o) {
                script.append(Line(mark: "-", text: oldLines[o])); o += 1
            } else if n < newLines.count, inserted.contains(n) {
                script.append(Line(mark: "+", text: newLines[n])); n += 1
            } else {
                script.append(Line(mark: " ", text: oldLines[o])); o += 1; n += 1
            }
        }

        var hunks: [Range<Int>] = []
        for index in script.indices where script[index].mark != " " {
            let range = max(0, index - context)..<min(script.count, index + context + 1)
            if let last = hunks.last, range.lowerBound <= last.upperBound {
                hunks[hunks.count - 1] = last.lowerBound..<range.upperBound
            } else {
                hunks.append(range)
            }
        }

        var out = [old.isEmpty ? "--- /dev/null" : "--- a/\(path)", new.isEmpty ? "+++ /dev/null" : "+++ b/\(path)"]
        var position = 0
        var oldBefore = 0
        var newBefore = 0
        for hunk in hunks {
            for line in script[position..<hunk.lowerBound] {
                if line.mark != "+" { oldBefore += 1 }
                if line.mark != "-" { newBefore += 1 }
            }
            let body = script[hunk]
            let oldCount = body.count { $0.mark != "+" }
            let newCount = body.count { $0.mark != "-" }
            out.append("@@ -\(oldCount == 0 ? oldBefore : oldBefore + 1),\(oldCount) +\(newCount == 0 ? newBefore : newBefore + 1),\(newCount) @@")
            for line in body {
                if line.text.hasSuffix("\n") {
                    out.append("\(line.mark)\(line.text.dropLast())")
                } else {
                    out.append("\(line.mark)\(line.text)")
                    out.append("\\ No newline at end of file")
                }
            }
            oldBefore += oldCount
            newBefore += newCount
            position = hunk.upperBound
        }
        return out.joined(separator: "\n")
    }

    /// The number of changes in one file's diff. A line that is replaced counts once, not as one
    /// line removed and one added.
    public static func changeCount(in diff: String) -> Int {
        var total = 0
        var removed = 0
        var added = 0
        var inHunk = false
        for line in diff.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("@@") { inHunk = true }
            guard inHunk else { continue }
            switch line.first {
            case "-": removed += 1
            case "+": added += 1
            case "\\": continue
            default:
                total += max(removed, added)
                removed = 0
                added = 0
            }
        }
        return total + max(removed, added)
    }

    /// Splits diffs joined by a blank line into one diff per file. A blank line never occurs
    /// inside a diff, because each of its lines starts with a mark.
    public static func split(_ combined: String) -> [(path: String, diff: String)] {
        combined.components(separatedBy: "\n\n").compactMap { section in
            let diff = section.trimmingCharacters(in: .newlines)
            let head = diff.split(separator: "\n", maxSplits: 2).prefix(2)
            guard head.count == 2, head[0].hasPrefix("--- "), head[1].hasPrefix("+++ ") else { return nil }
            let name = head[1] == "+++ /dev/null" ? head[0] : head[1]
            return (String(name.dropFirst(6)), diff)
        }
    }

    /// Lines with their terminators, so a missing final newline counts as a difference.
    private static func lines(_ text: String) -> [String] {
        var result: [String] = []
        var current = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            current.append(scalar)
            if scalar == "\n" {
                result.append(String(current))
                current = String.UnicodeScalarView()
            }
        }
        if !current.isEmpty { result.append(String(current)) }
        return result
    }
}
