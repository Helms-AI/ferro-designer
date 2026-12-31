import Foundation

// MARK: - Streaming Reply Extractor (Hides Raw JSON Tool Envelopes)

/// Incrementally extracts human-readable text from a model stream that may be either:
/// - plain Markdown text (forwarded immediately), OR
/// - a JSON envelope `{"reply":"...","tool_calls":[...]}` (optionally wrapped in ```json fences),
///   forwarding ONLY the unescaped `"reply"` string content so raw JSON never flashes in the UI.
public struct StreamingReplyExtractor: Sendable {
    private enum Mode: Sendable {
        case undecided
        case plainText
        case jsonSeekingReply
        case jsonReadingReply
        case jsonDone
    }

    private var mode: Mode = .undecided
    private var buffer: String = ""
    private var inEscape: Bool = false
    private var unicodeRemaining: Int = 0
    private var unicodeDigits: String = ""

    public init() {}

    public mutating func reset() {
        mode = .undecided
        buffer = ""
        inEscape = false
        unicodeRemaining = 0
        unicodeDigits = ""
    }

    public mutating func push(_ chunk: String) -> String {
        guard !chunk.isEmpty else { return "" }
        switch mode {
        case .plainText:
            return chunk
        case .jsonDone:
            return ""
        case .undecided:
            buffer.append(chunk)
            let trimmed = buffer.drop(while: { $0.isWhitespace })
            guard !trimmed.isEmpty else { return "" }
            if trimmed.hasPrefix("{") || trimmed.hasPrefix("```") {
                // Wait briefly if it's just ``` or ```j before deciding if it's a JSON envelope.
                if trimmed.hasPrefix("```") {
                    let afterTicks = trimmed.dropFirst(3)
                    let lower = afterTicks.lowercased()
                    if lower.hasPrefix("json") {
                        mode = .jsonSeekingReply
                        return consumeJSONSeeking()
                    } else if lower.hasPrefix("\n") || lower.contains("\n") {
                        let firstLine = lower.prefix(while: { $0 != "\n" }).trimmingCharacters(in: .whitespaces)
                        if firstLine.isEmpty || firstLine == "json" {
                            // Wait for '{' on next line.
                            let rest = afterTicks.drop(while: { $0 != "\n" }).dropFirst().drop(while: { $0.isWhitespace })
                            if rest.isEmpty { return "" }
                            if rest.hasPrefix("{") {
                                mode = .jsonSeekingReply
                                return consumeJSONSeeking()
                            }
                        }
                        mode = .plainText
                        let out = buffer
                        buffer = ""
                        return out
                    } else if lower.count <= 6 && "json".hasPrefix(lower) {
                        return ""
                    } else {
                        mode = .plainText
                        let out = buffer
                        buffer = ""
                        return out
                    }
                }
                mode = .jsonSeekingReply
                return consumeJSONSeeking()
            } else {
                mode = .plainText
                let out = buffer
                buffer = ""
                return out
            }
        case .jsonSeekingReply:
            buffer.append(chunk)
            return consumeJSONSeeking()
        case .jsonReadingReply:
            return consumeReplyChars(chunk)
        }
    }

    private mutating func consumeJSONSeeking() -> String {
        guard let keyRange = buffer.range(of: "\"reply\"") else {
            // If buffer already contains a non-JSON closing fence or clearly isn't a reply object
            // and grew past 800 bytes without "reply", check for tool_calls.
            if buffer.contains("\"tool_calls\"") {
                mode = .jsonDone
                buffer = ""
            }
            return ""
        }
        var idx = keyRange.upperBound
        while idx < buffer.endIndex && buffer[idx].isWhitespace {
            idx = buffer.index(after: idx)
        }
        guard idx < buffer.endIndex else { return "" }
        guard buffer[idx] == ":" else {
            buffer = String(buffer[idx...])
            return consumeJSONSeeking()
        }
        idx = buffer.index(after: idx)
        while idx < buffer.endIndex && buffer[idx].isWhitespace {
            idx = buffer.index(after: idx)
        }
        guard idx < buffer.endIndex else { return "" }
        guard buffer[idx] == "\"" else {
            mode = .jsonDone
            buffer = ""
            return ""
        }
        let start = buffer.index(after: idx)
        let remainder = String(buffer[start...])
        buffer = ""
        mode = .jsonReadingReply
        return consumeReplyChars(remainder)
    }

    private mutating func consumeReplyChars(_ chars: String) -> String {
        var out = ""
        for ch in chars {
            if unicodeRemaining > 0 {
                unicodeDigits.append(ch)
                unicodeRemaining -= 1
                if unicodeRemaining == 0 {
                    if let scalarVal = UInt32(unicodeDigits, radix: 16),
                       let scalar = UnicodeScalar(scalarVal) {
                        out.append(Character(scalar))
                    }
                    unicodeDigits = ""
                }
                continue
            }
            if inEscape {
                inEscape = false
                switch ch {
                case "n": out.append("\n")
                case "r": out.append("\r")
                case "t": out.append("\t")
                case "\"": out.append("\"")
                case "\\": out.append("\\")
                case "/": out.append("/")
                case "b": out.append("\u{0008}")
                case "f": out.append("\u{000C}")
                case "u":
                    unicodeRemaining = 4
                    unicodeDigits = ""
                default:
                    out.append(ch)
                }
                continue
            }
            if ch == "\\" {
                inEscape = true
                continue
            }
            if ch == "\"" {
                mode = .jsonDone
                return out
            }
            out.append(ch)
        }
        return out
    }
}

// MARK: - Harness Stream Line Parsers (Claude / Codex / Ollama)

public struct ParsedStreamLine: Equatable, Sendable {
    public var thinkingDelta: String = ""
    public var textDelta: String = ""
    public var finalText: String? = nil
    public var promptTokens: Int = 0
    public var completionTokens: Int = 0
    public var isDone: Bool = false

    public init(
        thinkingDelta: String = "",
        textDelta: String = "",
        finalText: String? = nil,
        promptTokens: Int = 0,
        completionTokens: Int = 0,
        isDone: Bool = false
    ) {
        self.thinkingDelta = thinkingDelta
        self.textDelta = textDelta
        self.finalText = finalText
        self.promptTokens = promptTokens
        self.completionTokens = completionTokens
        self.isDone = isDone
    }
}

public enum HarnessStreamLineParser: Sendable {
    /// Parses one NDJSON line emitted by `claude -p --output-format stream-json --verbose --include-partial-messages`.
    public static func parseClaudeStreamJSONLine(_ line: String) -> ParsedStreamLine {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"),
              let data = trimmed.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else {
            return ParsedStreamLine()
        }

        switch type {
        case "stream_event":
            guard let event = obj["event"] as? [String: Any],
                  let eventType = event["type"] as? String else {
                return ParsedStreamLine()
            }
            if eventType == "content_block_delta",
               let delta = event["delta"] as? [String: Any],
               let deltaType = delta["type"] as? String {
                if deltaType == "text_delta", let text = delta["text"] as? String {
                    return ParsedStreamLine(textDelta: text)
                }
                if deltaType == "thinking_delta", let thinking = delta["thinking"] as? String {
                    return ParsedStreamLine(thinkingDelta: thinking)
                }
            }
            if eventType == "message_delta",
               let usage = event["usage"] as? [String: Any] {
                return ParsedStreamLine(
                    completionTokens: (usage["output_tokens"] as? Int) ?? 0
                )
            }
            return ParsedStreamLine()

        case "result":
            let final = obj["result"] as? String
            var promptTokens = 0
            var completionTokens = 0
            if let usage = obj["usage"] as? [String: Any] {
                promptTokens = (usage["input_tokens"] as? Int) ?? 0
                completionTokens = (usage["output_tokens"] as? Int) ?? 0
            }
            return ParsedStreamLine(
                finalText: final,
                promptTokens: promptTokens,
                completionTokens: completionTokens,
                isDone: true
            )

        case "assistant":
            // Fallback full-message event when partial deltas aren't emitted.
            guard let msg = obj["message"] as? [String: Any],
                  let content = msg["content"] as? [[String: Any]] else {
                return ParsedStreamLine()
            }
            var thinking = ""
            var text = ""
            for block in content {
                let kind = block["type"] as? String
                if kind == "thinking", let t = block["thinking"] as? String {
                    thinking.append(t)
                } else if kind == "text", let s = block["text"] as? String {
                    text.append(s)
                }
            }
            if !text.isEmpty {
                return ParsedStreamLine(thinkingDelta: thinking, finalText: text)
            }
            return ParsedStreamLine(thinkingDelta: thinking)

        default:
            return ParsedStreamLine()
        }
    }

    /// Parses one JSONL line emitted by `codex exec --json`.
    public static func parseCodexJSONLLine(_ line: String) -> ParsedStreamLine {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"),
              let data = trimmed.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else {
            return ParsedStreamLine()
        }

        if type == "item.completed" || type == "item.updated",
           let item = obj["item"] as? [String: Any],
           let itemType = item["type"] as? String,
           let text = item["text"] as? String, !text.isEmpty {
            if itemType == "reasoning" {
                return ParsedStreamLine(thinkingDelta: type == "item.completed" ? text : "")
            }
            if itemType == "agent_message" {
                if type == "item.completed" {
                    return ParsedStreamLine(finalText: text)
                }
                return ParsedStreamLine(textDelta: text)
            }
        }
        if type == "response.output_text.delta", let delta = obj["delta"] as? String {
            return ParsedStreamLine(textDelta: delta)
        }
        if type == "response.reasoning_summary_text.delta", let delta = obj["delta"] as? String {
            return ParsedStreamLine(thinkingDelta: delta)
        }
        if type == "turn.completed" {
            let usage = obj["usage"] as? [String: Any]
            return ParsedStreamLine(
                promptTokens: (usage?["input_tokens"] as? Int) ?? 0,
                completionTokens: (usage?["output_tokens"] as? Int) ?? 0,
                isDone: true
            )
        }
        return ParsedStreamLine()
    }

    /// Parses one NDJSON line emitted by Ollama `/api/chat` with `stream: true`.
    public static func parseOllamaStreamLine(_ line: String) -> ParsedStreamLine {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"),
              let data = trimmed.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ParsedStreamLine()
        }
        let msg = obj["message"] as? [String: Any]
        let thinking = (msg?["thinking"] as? String) ?? ""
        let content = (msg?["content"] as? String) ?? ""
        let done = (obj["done"] as? Bool) ?? false
        let promptTokens = (obj["prompt_eval_count"] as? Int) ?? 0
        let completionTokens = (obj["eval_count"] as? Int) ?? 0
        return ParsedStreamLine(
            thinkingDelta: thinking,
            textDelta: content,
            promptTokens: promptTokens,
            completionTokens: completionTokens,
            isDone: done
        )
    }
}

// MARK: - Smooth Frame-Paced Text Streamer

/// Smooths bursty token deltas into steady, comfortable visual delivery (~24ms cadence)
/// with proportional catch-up so large bursts never lag behind, plus instant `flush()`.
@MainActor
public final class SmoothTextStreamer {
    private var pending: String = ""
    private var timerTask: Task<Void, Never>?
    private let intervalNanoseconds: UInt64
    private let onEmit: @MainActor (String) -> Void

    public init(
        intervalMilliseconds: UInt64 = 24,
        onEmit: @escaping @MainActor (String) -> Void
    ) {
        self.intervalNanoseconds = max(8, intervalMilliseconds) * 1_000_000
        self.onEmit = onEmit
    }

    public func enqueue(_ chunk: String) {
        guard !chunk.isEmpty else { return }
        pending.append(chunk)
        ensureTimerRunning()
    }

    public func flush() {
        timerTask?.cancel()
        timerTask = nil
        guard !pending.isEmpty else { return }
        let remaining = pending
        pending = ""
        onEmit(remaining)
    }

    public func cancel() {
        timerTask?.cancel()
        timerTask = nil
        pending = ""
    }

    private func ensureTimerRunning() {
        guard timerTask == nil else { return }
        let interval = intervalNanoseconds
        timerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: interval)
                guard !Task.isCancelled, let self else { break }
                if self.pending.isEmpty {
                    self.timerTask = nil
                    break
                }
                let step = self.nextChunkSize(bufferedCount: self.pending.count)
                let end = self.pending.index(self.pending.startIndex, offsetBy: min(step, self.pending.count))
                let slice = String(self.pending[..<end])
                self.pending.removeSubrange(..<end)
                self.onEmit(slice)
            }
        }
    }

    private func nextChunkSize(bufferedCount: Int) -> Int {
        if bufferedCount > 240 { return max(24, bufferedCount / 6) }
        if bufferedCount > 96 { return 16 }
        if bufferedCount > 36 { return 8 }
        return 4
    }
}
