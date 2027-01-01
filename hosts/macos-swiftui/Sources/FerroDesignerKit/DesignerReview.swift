import AppKit
import CryptoKit

struct ReviewTheme: Codable, Equatable, Sendable {
    let name: String
    let selector: String
    let expected: String
}

struct ReviewStep: Codable, Equatable, Sendable {
    enum Action: String, Codable { case inspect, click, press }
    let action: Action
    let selector: String
    let key: String?
    let expected: String?
    let expectFocus: String?

    enum CodingKeys: String, CodingKey {
        case action, selector, key, expected
        case expectFocus = "expect_focus"
    }
}

enum ReviewInput: String, CaseIterable, Codable, Sendable {
    case simulated = "simulated_page"
    case keyboard = "webkit_keyboard"
}

struct ReviewPlan: Codable, Equatable, Sendable {
    let widths: [Int]
    let height: Int
    let themes: [ReviewTheme]
    let steps: [ReviewStep]
    let input: ReviewInput
    let motion: String
    let route: String
    let urlDigest: String

    init(_ args: StudioToolArguments, url: URL) throws {
        widths = try args.decode("widths", as: [Int].self) ?? [390, 820, 1440]
        height = try args.int("height", in: 320...2560) ?? 900
        themes = try args.decode("themes", as: [ReviewTheme].self) ?? []
        steps = try args.decode("steps", as: [ReviewStep].self) ?? []
        input = try args.choice("input", ReviewInput.self) ?? .simulated
        motion = args.text("motion") ?? "full"
        route = SecretRedactor.redact(url.path)
        urlDigest = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        guard ["full", "reduced"].contains(motion), !widths.isEmpty, widths.count <= 8,
              widths.allSatisfy({ (320...2560).contains($0) }), Set(widths).count == widths.count,
              widths.count * max(themes.count, 1) <= 12, steps.count <= 12,
              Set(themes.map(\.name)).count == themes.count else {
            throw StudioToolError.failed("Use distinct widths from 320 to 2560, full or reduced motion, at most 12 views and 12 steps.")
        }
        for theme in themes {
            guard !theme.name.isEmpty, !theme.selector.isEmpty, !theme.expected.isEmpty else {
                throw StudioToolError.failed("Each theme needs a name, selector and expected state.")
            }
        }
        for step in steps {
            guard !step.selector.isEmpty,
                  step.action == .inspect || step.expected != nil || step.expectFocus != nil,
                  step.action != .press || step.key?.isEmpty == false,
                  !(step.key == "Tab" && input == .simulated) else {
                throw StudioToolError.failed("Each input needs a selector and an expected outcome. Use webkit_keyboard to test Tab.")
            }
        }
    }
}

struct ReviewBox: Codable, Equatable, Sendable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double
}

struct ReviewTarget: Codable, Sendable {
    let selector: String
    let label: String
    let role: String
    let bounds: ReviewBox
    let focused: Bool
}

struct ReviewObservation: Codable, Sendable {
    let target: ReviewTarget
    let action: String
    let expected: String
    let actual: String
    let passed: Bool
}

public struct ReviewFinding: Codable, Sendable {
    public let rule: String
    public let target: String
    public let expected: String
    public let actual: String
    public let retest: String
    var overlapPx: Double?
    var bounds: ReviewBox?
}

struct ReviewCase: Codable, Sendable {
    let width: Int
    let height: Int
    let theme: String
    let themePersisted: Bool?
    let motion: String
    let input: ReviewInput
    let route: String
    let displayScale: Double
    let imagePath: String
    let findings: [ReviewFinding]
    let steps: [ReviewObservation]
    let comparison: ReviewComparison?
    let keyboardOrder: [String]
    let manualChecks: Int
    var passed: Bool { findings.isEmpty && comparison?.passed != false }
}

struct ReviewFolder {
    let id: String
    let url: URL
    let baseline: URL?

    init(root: URL, project: String, baselineID: String?) throws {
        id = UUID().uuidString
        let path = root.appendingPathComponent("reviews").appendingPathComponent(try PathValidator.validateSlug(project))
        url = try PathValidator.ensureContained(child: path.appendingPathComponent(id), within: root)
        if let baselineID {
            guard let uuid = UUID(uuidString: baselineID) else {
                throw StudioToolError.invalidArgument(name: "baseline", reason: "use a review_id from the same project")
            }
            baseline = try PathValidator.ensureContained(child: path.appendingPathComponent(uuid.uuidString), within: path)
        } else { baseline = nil }
    }

    func prepare(_ plan: ReviewPlan? = nil) throws {
        if let baseline {
            let manifest = try PathValidator.ensureContained(child: baseline.appendingPathComponent("plan.json"), within: baseline)
            guard let plan, let data = try? Data(contentsOf: manifest),
                  try JSONDecoder().decode(ReviewPlan.self, from: data) == plan,
                  FileManager.default.fileExists(atPath: baseline.appendingPathComponent("report.json").path) else {
                throw StudioToolError.failed("No completed baseline matches this project, route, size, theme, motion and input sequence.")
            }
        }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if let plan {
            try JSONEncoder().encode(plan).write(to: url.appendingPathComponent("plan.json"), options: .atomic)
        }
    }

    func save(_ result: StudioToolOutput) throws -> StudioToolOutput {
        let destination = url.appendingPathComponent("report.json")
        var report = result
        report.fields["schema_version"] = 1
        report.fields["review_id"] = .string(id)
        report.fields["report_path"] = .string(destination.path)
        try JSONEncoder().encode(report.fields).write(to: destination, options: .atomic)
        return report
    }
}
