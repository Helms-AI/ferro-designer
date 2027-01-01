import XCTest
@testable import FerroDesignerKit

/// Finds the names in a document that read as a tool or a command of the designer.
enum DocumentedNameScanner {
    /// The names in backticks that are written like a tool's name: lower-case words joined by `_`.
    static func toolLikeNames(in text: String) -> Set<String> {
        Set(text.matches(of: /`([a-z][a-z0-9]*(?:_[a-z0-9]+)+)`/).map { String($0.1) })
    }

    /// The first word after `ferro-designer` wherever a document writes a command in backticks.
    static func commandVerbs(in text: String) -> Set<String> {
        Set(text.matches(of: /`ferro-designer ([a-z][a-z0-9-]*)/).map { String($0.1) })
    }

    /// The word a tool's name starts with. Tools that start alike form a family, such as `ds`.
    static func family(of name: String) -> String {
        name.split(separator: "_").first.map(String.init) ?? name
    }
}

/// What the documents name that the designer does not have.
struct DocumentedNameGaps: Equatable {
    /// Names that read as a tool and are none, each with its document.
    var unknownTools: [String] = []
    /// Commands the command line does not take, each with its document.
    var unknownCommands: [String] = []
    /// Listed other names that no document uses any more.
    var unusedOtherNames: [String] = []

    /// - Parameters:
    ///   - documents: The text of each document by its file name.
    ///   - tools: The names of the tools that exist.
    ///   - commands: The first words the command line takes.
    ///   - otherNames: Names that read like a tool's and are something else.
    init(documents: [String: String], tools: Set<String>, commands: Set<String>, otherNames: Set<String>) {
        let families = Set(tools.map(DocumentedNameScanner.family(of:)))
        var used = Set<String>()
        for (file, text) in documents {
            for name in DocumentedNameScanner.toolLikeNames(in: text) where !tools.contains(name) {
                guard families.contains(DocumentedNameScanner.family(of: name)) else { continue }
                if otherNames.contains(name) {
                    used.insert(name)
                } else {
                    unknownTools.append("\(file): \(name)")
                }
            }
            for verb in DocumentedNameScanner.commandVerbs(in: text) where !commands.contains(verb) {
                unknownCommands.append("\(file): ferro-designer \(verb)")
            }
        }
        unknownTools.sort()
        unknownCommands.sort()
        unusedOtherNames = otherNames.subtracting(used).sorted()
    }
}

final class DocumentedNamesTests: XCTestCase {
    func testTheDocumentsNameOnlyToolsAndCommandsThatExist() throws {
        let documents = try Self.documents()
        XCTAssertGreaterThan(documents.count, 5)
        let descriptors = StudioCapabilityCatalog.allDescriptors
        let gaps = DocumentedNameGaps(
            documents: documents,
            tools: Set(descriptors.map(\.mcpToolName)),
            commands: Set(descriptors.map(\.cliVerb)).union(Self.commandLineOnly),
            otherNames: Set(Self.otherNames.keys)
        )
        XCTAssertEqual(gaps.unknownTools, [], "Name the tool that exists, or say that this is not built")
        XCTAssertEqual(gaps.unknownCommands, [], "Name the command that exists, or say that this is not built")
        XCTAssertEqual(gaps.unusedOtherNames, [], "Remove the names the documents no longer use")
    }

    func testEveryDocumentLeftOutExistsAndHasAReason() throws {
        let root = Self.repositoryRoot()
        for (file, reason) in Self.plans {
            XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("docs/\(file)").path), "\(file) is gone")
            XCTAssertGreaterThan(reason.count, 15)
        }
        for reason in Self.otherNames.values { XCTAssertGreaterThan(reason.count, 15) }
    }

    func testTheScannerFindsToolLikeNamesAndCommands() {
        let sample = """
        Call `ds_get` or `ds_get_tokens`, then run `ferro-designer ds upsert-component --json`.
        The field `schema_version` and the word `design` are no tools. Plain ds_diff is not in backticks.
        Ferro Designer pulls nothing, and `ferro-designer pull --from x` is not a command.
        """
        XCTAssertEqual(DocumentedNameScanner.toolLikeNames(in: sample), ["ds_get", "ds_get_tokens", "schema_version"])
        XCTAssertEqual(DocumentedNameScanner.commandVerbs(in: sample), ["ds", "pull"])
        XCTAssertEqual(DocumentedNameScanner.family(of: "ds_get_tokens"), "ds")
    }

    func testGapsAreReported() {
        let gaps = DocumentedNameGaps(
            documents: ["A.md": "`ds_get`, `ds_diff`, `ds_note`, `schema_version` and `ferro-designer pull`; `ferro-designer ds get`"],
            tools: ["ds_get"],
            commands: ["ds"],
            otherNames: ["ds_note", "ds_gone"]
        )
        XCTAssertEqual(gaps.unknownTools, ["A.md: ds_diff"])
        XCTAssertEqual(gaps.unknownCommands, ["A.md: ferro-designer pull"])
        XCTAssertEqual(gaps.unusedOtherNames, ["ds_gone"])
    }

    // MARK: - What is read

    /// Commands the command line takes itself, without a tool behind them.
    static let commandLineOnly: Set<String> = ["help", "capabilities", "mcp"]

    /// Names that start like a tool's and are something else.
    static let otherNames: [String: String] = [
        "mcp_tool": "A field of the help manifest: the tool's name",
        "model_3d_spatial": "A kind of work the Router sends to a model",
        "pattern_reference": "A kind of work the Router sends to a model",
        "assistant_mcp_server": "A field of what connector_list returns",
        "connector_network_off": "A failure code of a sign-in"
    ]

    /// Documents that describe a plan or a picture of one, not the app. They may name what is not built.
    static let plans: [String: String] = [
        "GEN_UI.md": "The design of adaptive widgets and their tools; none of it is built",
        "PLAN.md": "The plan the app started from",
        "MOCKUPS.md": "Describes the mockup pictures, which show more than the app has"
    ]

    private static func repositoryRoot() -> URL {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        return root
    }

    /// The README and every document in `docs` that describes the app, by file name.
    private static func documents() throws -> [String: String] {
        let root = repositoryRoot()
        let docs = try FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("docs"), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "md" && plans[$0.lastPathComponent] == nil }
        return try (docs + [root.appendingPathComponent("README.md")]).reduce(into: [:]) { result, url in
            result[url.lastPathComponent] = try String(contentsOf: url, encoding: .utf8)
        }
    }
}
