import XCTest
@testable import FerroDesignerKit

/// A checkout on disk, built from a list of files.
struct RunFixture {
    let root: URL

    init(_ files: [String: String] = [:], folders: [String] = []) throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ferro-run-\(UUID().uuidString)", isDirectory: true)
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        for (path, content) in files { try write(path, content) }
        for folder in folders {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
    }

    func write(_ path: String, _ content: String) throws {
        let file = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(content.utf8).write(to: file)
    }

    func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path)
    }

    func cleanUp() { try? FileManager.default.removeItem(at: root) }

    func detect(_ platform: String = "undetected") -> RepoRunPlan {
        LiveRepoCommandDetector.detect(repoURL: root, platformTarget: platform)
    }

    func candidates(_ platform: String = "undetected") -> [RepoRunPlan] {
        LiveRepoCommandDetector.candidates(repoURL: root, platformTarget: platform)
    }

    static func package(scripts: [String: String], manager: String? = nil) -> String {
        var object: [String: Any] = ["scripts": scripts]
        if let manager { object["packageManager"] = manager }
        let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    static let swiftPackage = """
    // swift-tools-version: 6.0
    import PackageDescription
    let package = Package(
        name: "Demo",
        targets: [
            .target(name: "DemoKit"),
            .executableTarget(name: "DemoApp", dependencies: ["DemoKit"])
        ]
    )
    """
}

final class RunPlanDetectionTests: XCTestCase {
    private var fixtures: [RunFixture] = []

    override func tearDown() {
        fixtures.forEach { $0.cleanUp() }
        fixtures = []
    }

    private func fixture(_ files: [String: String] = [:], folders: [String] = []) throws -> RunFixture {
        let made = try RunFixture(files, folders: folders)
        fixtures.append(made)
        return made
    }

    // MARK: - Web apps

    func testADevScriptInTheRootRunsThere() throws {
        let repo = try fixture(["package.json": RunFixture.package(scripts: ["dev": "vite", "build": "vite build"]), "index.html": "<html></html>"])
        let plan = repo.detect("web-react")
        XCTAssertEqual(plan.kind, .webDevServer)
        XCTAssertEqual(plan.setting.folder, "")
        XCTAssertEqual(plan.setting.install, "npm install")
        XCTAssertEqual(plan.setting.build, "")
        XCTAssertEqual(plan.setting.start, "npm run dev")
        XCTAssertEqual(plan.workingDirectory.path, repo.root.path)
        XCTAssertFalse(plan.isSaved)
    }

    func testTheLockfilePicksThePackageManager() throws {
        let scripts = RunFixture.package(scripts: ["dev": "vite"])
        let cases: [(lockfile: String, install: String, start: String)] = [
            ("pnpm-lock.yaml", "pnpm install", "pnpm run dev"),
            ("yarn.lock", "yarn install", "yarn run dev"),
            ("bun.lock", "bun install", "bun run dev"),
            ("bun.lockb", "bun install", "bun run dev"),
            ("package-lock.json", "npm install", "npm run dev")
        ]
        for item in cases {
            let repo = try fixture(["package.json": scripts, item.lockfile: ""])
            let plan = repo.detect()
            XCTAssertEqual(plan.setting.install, item.install, item.lockfile)
            XCTAssertEqual(plan.setting.start, item.start, item.lockfile)
        }
    }

    func testAWorkspaceMemberUsesTheLockfileOfTheRoot() throws {
        let repo = try fixture([
            "package.json": RunFixture.package(scripts: ["test": "vitest"]),
            "pnpm-lock.yaml": "",
            "apps/web/package.json": RunFixture.package(scripts: ["dev": "next dev"])
        ])
        let plan = repo.detect("web-react")
        XCTAssertEqual(plan.setting.folder, "apps/web")
        XCTAssertEqual(plan.setting.start, "pnpm run dev")
    }

    func testThePackageManagerFieldDecidesWithoutALockfile() throws {
        let repo = try fixture(["package.json": RunFixture.package(scripts: ["dev": "vite"], manager: "yarn@4.1.0")])
        XCTAssertEqual(repo.detect().setting.start, "yarn run dev")
    }

    func testAnAppInASubfolderIsFound() throws {
        let repo = try fixture([
            "package.json": RunFixture.package(scripts: ["test": "node --test", "check:rules": "node rules.mjs"]),
            "site/package.json": RunFixture.package(scripts: ["dev": "vite", "build": "vite build"]),
            "site/index.html": "<html></html>"
        ])
        let plan = repo.detect("web-react")
        XCTAssertEqual(plan.kind, .webDevServer)
        XCTAssertEqual(plan.setting.folder, "site")
        XCTAssertEqual(plan.workingDirectory.path, repo.root.appendingPathComponent("site").path)
        XCTAssertEqual(plan.folderLabel, "site/")
    }

    func testAPreviewScriptBuildsFirst() throws {
        let repo = try fixture(["package.json": RunFixture.package(scripts: ["build": "vite build", "preview": "vite preview"])])
        let plan = repo.detect()
        XCTAssertEqual(plan.setting.build, "npm run build")
        XCTAssertEqual(plan.setting.start, "npm run preview")
        XCTAssertEqual(plan.stages, [.install, .build, .start])
    }

    func testADevScriptWinsOverStartAndPreview() throws {
        let repo = try fixture(["package.json": RunFixture.package(scripts: ["preview": "vite preview", "start": "node server.js", "dev": "vite"])])
        XCTAssertEqual(repo.detect().setting.start, "npm run dev")
    }

    func testScriptsNamedForOnePartAreFound() throws {
        let repo = try fixture(["package.json": RunFixture.package(scripts: ["dev:worker": "wrangler dev", "dev:web": "vite", "test": "vitest"])])
        let plan = repo.detect()
        XCTAssertEqual(plan.kind, .webDevServer)
        XCTAssertEqual(plan.setting.start, "npm run dev:web")
        XCTAssertEqual(
            Set(repo.candidates().map(\.setting.start)), ["npm run dev:web", "npm run dev:worker"],
            "the other script is offered as a second choice")
    }

    func testAScriptNameThatIsNotAPlainWordIsNotRun() throws {
        let repo = try fixture(["package.json": RunFixture.package(scripts: ["dev; rm -rf ~": "vite", "dev:$(id)": "vite"])])
        XCTAssertEqual(repo.detect().kind, .sourceOnly)
    }

    func testAStaticPageIsPreviewedWithoutACommand() throws {
        let repo = try fixture(["public/index.html": "<html></html>"])
        let plan = repo.detect("web-react")
        XCTAssertEqual(plan.kind, .localHTML)
        XCTAssertEqual(plan.setting.folder, "public")
        XCTAssertEqual(plan.setting.page, "index.html")
        XCTAssertEqual(plan.entryFileURL?.path, repo.root.appendingPathComponent("public/index.html").path)
        XCTAssertEqual(plan.stages, [])
        XCTAssertEqual(plan.displayCommand, "Preview index.html")
    }

    func testARunnableAppWinsOverAStaticPage() throws {
        let repo = try fixture([
            "mockups/index.html": "<html></html>",
            "site/package.json": RunFixture.package(scripts: ["dev": "vite"])
        ])
        let found = repo.candidates("web-react")
        XCTAssertEqual(found.first?.setting.folder, "site")
        XCTAssertEqual(found.map(\.setting.folder), ["site", "mockups"])
    }

    // MARK: - Native apps

    func testASwiftHostTwoFoldersDownBuildsThenStarts() throws {
        let repo = try fixture(["workspace.ferro": "name = \"demo\"", "hosts/macos-swiftui/Package.swift": RunFixture.swiftPackage])
        let plan = repo.detect("macos-swiftui")
        XCTAssertEqual(plan.kind, .swiftExecutable)
        XCTAssertEqual(plan.setting.folder, "hosts/macos-swiftui")
        XCTAssertEqual(plan.setting.install, "")
        XCTAssertEqual(plan.setting.build, "swift build --product DemoApp")
        XCTAssertEqual(plan.setting.start, "swift run --skip-build DemoApp")
        XCTAssertEqual(plan.stages, [.build, .start])
    }

    func testTheAppExecutableComesBeforeACommandLineTool() throws {
        let manifest = """
        let package = Package(
            name: "Studio",
            products: [
                .executable(name: "studio-cli", targets: ["StudioCli"]),
                .executable(name: "Studio", targets: ["Studio"]),
                .library(name: "StudioKit", targets: ["StudioKit"])
            ],
            targets: [.executableTarget(name: "StudioCli"), .executableTarget(name: "Studio"), .target(name: "StudioKit")]
        )
        """
        let repo = try fixture(["Package.swift": manifest])
        XCTAssertEqual(repo.detect("macos-swiftui").setting.start, "swift run --skip-build Studio")
        XCTAssertEqual(
            repo.candidates("macos-swiftui").map(\.setting.start),
            ["swift run --skip-build Studio", "swift run --skip-build studio-cli"])
    }

    func testASwiftLibraryIsNotAnApp() throws {
        let repo = try fixture(["Package.swift": "let package = Package(name: \"Kit\", targets: [.target(name: \"Kit\")])"])
        XCTAssertEqual(repo.detect("macos-swiftui").kind, .sourceOnly)
    }

    func testAnXcodeProjectBuildsThenOpensItsApp() throws {
        let repo = try fixture(folders: ["Demo.xcodeproj"])
        let plan = repo.detect("macos-swiftui")
        XCTAssertEqual(plan.kind, .nativeApp)
        XCTAssertEqual(plan.setting.folder, "")
        XCTAssertEqual(
            plan.setting.build,
            "xcodebuild -project Demo.xcodeproj -scheme Demo -configuration Debug -derivedDataPath .build/app-designer build")
        XCTAssertEqual(plan.setting.start, ".build/app-designer/Build/Products/Debug/Demo.app/Contents/MacOS/Demo")
    }

    func testAnXcodeWorkspaceWinsOverItsProject() throws {
        let repo = try fixture(folders: ["Demo.xcodeproj", "Demo.xcworkspace"])
        XCTAssertTrue(repo.detect("macos-swiftui").setting.build.hasPrefix("xcodebuild -workspace Demo.xcworkspace -scheme Demo "))
    }

    func testAnXcodeNameWithSpacesIsQuoted() throws {
        let repo = try fixture(folders: ["My App.xcodeproj"])
        let plan = repo.detect("macos-swiftui")
        XCTAssertTrue(plan.setting.build.hasPrefix("xcodebuild -project 'My App.xcodeproj' -scheme 'My App' "), plan.setting.build)
        XCTAssertEqual(plan.setting.start, "'.build/app-designer/Build/Products/Debug/My App.app/Contents/MacOS/My App'")
    }

    func testAFerroWorkspaceRunsWithFerro() throws {
        let repo = try fixture(["workspace.ferro": "name = \"app\""])
        let plan = repo.detect("ferro-ui")
        XCTAssertEqual(plan.kind, .ferroExecutable)
        XCTAssertEqual(plan.setting.start, "ferro run")
    }

    // MARK: - Choosing between candidates

    func testThePlatformDecidesBetweenAWebAndANativeApp() throws {
        let repo = try fixture([
            "site/package.json": RunFixture.package(scripts: ["dev": "vite"]),
            "mac/Package.swift": RunFixture.swiftPackage
        ])
        XCTAssertEqual(repo.detect("web-react").setting.folder, "site")
        XCTAssertEqual(repo.detect("tailwind-v4").setting.folder, "site")
        XCTAssertEqual(repo.detect("macos-swiftui").setting.folder, "mac")
        XCTAssertEqual(Set(repo.candidates("macos-swiftui").map(\.setting.folder)), ["site", "mac"])
    }

    func testDependencyAndOutputFoldersAreNotSearched() throws {
        let dev = RunFixture.package(scripts: ["dev": "vite"])
        let repo = try fixture([
            "node_modules/vite/package.json": dev,
            "dist/index.html": "<html></html>",
            "coverage/lcov-report/index.html": "<html></html>",
            "templates/site/package.json": dev,
            "examples/basic/package.json": dev,
            ".cache/app/package.json": dev
        ])
        XCTAssertEqual(repo.detect("web-react").kind, .sourceOnly)
        XCTAssertEqual(repo.candidates("web-react"), [])
    }

    func testFoldersDeeperThanTwoLevelsAreNotSearched() throws {
        let repo = try fixture(["a/b/c/package.json": RunFixture.package(scripts: ["dev": "vite"])])
        XCTAssertEqual(repo.detect().kind, .sourceOnly)
    }

    func testARepositoryWithNothingToRunIsSourceOnly() throws {
        let repo = try fixture(["README.md": "# docs", "package.json": RunFixture.package(scripts: ["test": "vitest"])])
        let plan = repo.detect()
        XCTAssertEqual(plan.kind, .sourceOnly)
        XCTAssertEqual(plan.stages, [])
        XCTAssertEqual(plan.setting.start, "")
    }

    func testTheSameFilesAlwaysGiveTheSameOrder() throws {
        let dev = RunFixture.package(scripts: ["dev": "vite"])
        let repo = try fixture(["web/package.json": dev, "site/package.json": dev, "ui/package.json": dev])
        let first = repo.candidates("web-react").map(\.setting.folder)
        XCTAssertEqual(first, ["site", "ui", "web"])
        for _ in 0..<5 { XCTAssertEqual(repo.candidates("web-react").map(\.setting.folder), first) }
    }

    // MARK: - Install

    func testInstallRunsOnlyWithoutNodeModules() throws {
        let repo = try fixture(["site/package.json": RunFixture.package(scripts: ["dev": "vite"])])
        let plan = repo.detect()
        XCTAssertNil(plan.satisfiedInstallMarker())
        try FileManager.default.createDirectory(at: repo.root.appendingPathComponent("site/node_modules"), withIntermediateDirectories: true)
        XCTAssertEqual(plan.satisfiedInstallMarker(), "node_modules")
    }

    func testNodeModulesOfTheWorkspaceRootCount() throws {
        let repo = try fixture(["apps/web/package.json": RunFixture.package(scripts: ["dev": "vite"])], folders: ["node_modules"])
        XCTAssertEqual(repo.detect().satisfiedInstallMarker(), "node_modules")
    }

    func testAnInstallCommandOfAnotherToolAlwaysRuns() throws {
        let repo = try fixture(folders: ["node_modules"])
        let plan = RepoRunPlan(
            setting: RepoRunSetting(kind: .webDevServer, install: "bundle install", start: "bin/dev"), checkoutURL: repo.root, isSaved: true)
        XCTAssertNil(plan.satisfiedInstallMarker())
    }
}

final class RunSettingTests: XCTestCase {
    private var repo: RunFixture!

    override func setUpWithError() throws {
        repo = try RunFixture(["site/index.html": "<html></html>", "site/package.json": RunFixture.package(scripts: ["dev": "vite"])])
    }

    override func tearDown() { repo.cleanUp() }

    private func problem(_ setting: RepoRunSetting) -> RunSettingProblem? {
        do {
            _ = try setting.validated(in: repo.root)
            return nil
        } catch {
            return error as? RunSettingProblem
        }
    }

    func testAValidSettingIsTrimmed() throws {
        let setting = RepoRunSetting(kind: .webDevServer, folder: " /site/ ", install: " npm ci ", start: "npm run dev\n", page: " http://localhost:4000/app ")
        XCTAssertEqual(
            try setting.validated(in: repo.root),
            RepoRunSetting(kind: .webDevServer, folder: "site", install: "npm ci", start: "npm run dev", page: "http://localhost:4000/app"))
    }

    func testAFolderOutsideTheCheckoutIsRefused() throws {
        XCTAssertEqual(problem(RepoRunSetting(kind: .webDevServer, folder: "../elsewhere", start: "npm run dev")), .folderOutsideCheckout)
        XCTAssertEqual(problem(RepoRunSetting(kind: .webDevServer, folder: "site/../../x", start: "npm run dev")), .folderOutsideCheckout)

        let outside = try RunFixture(["package.json": "{}"])
        defer { outside.cleanUp() }
        try FileManager.default.createSymbolicLink(at: repo.root.appendingPathComponent("link"), withDestinationURL: outside.root)
        XCTAssertEqual(problem(RepoRunSetting(kind: .webDevServer, folder: "link", start: "npm run dev")), .folderOutsideCheckout)
    }

    func testAMissingFolderIsRefused() {
        XCTAssertEqual(problem(RepoRunSetting(kind: .webDevServer, folder: "web", start: "npm run dev")), .folderMissing("web"))
    }

    func testAnAppNeedsAStartCommand() {
        XCTAssertEqual(problem(RepoRunSetting(kind: .webDevServer, folder: "site", start: "  ")), .startMissing)
        XCTAssertEqual(problem(RepoRunSetting(kind: .nativeApp, start: "")), .startMissing)
    }

    func testAPageOutsideThisMacIsRefused() {
        XCTAssertEqual(problem(RepoRunSetting(kind: .webDevServer, start: "npm run dev", page: "https://example.com/")), .pageNotLocal)
        XCTAssertEqual(problem(RepoRunSetting(kind: .webDevServer, start: "npm run dev", page: "localhost:3000")), .pageNotLocal)
        XCTAssertNil(problem(RepoRunSetting(kind: .webDevServer, start: "npm run dev", page: "http://127.0.0.1:8787/")))
    }

    func testAStaticPageMustBeAFileInTheFolder() {
        XCTAssertNil(problem(RepoRunSetting(kind: .localHTML, folder: "site", page: "index.html")))
        XCTAssertEqual(problem(RepoRunSetting(kind: .localHTML, folder: "site", page: "missing.html")), .pageFileMissing("missing.html"))
        XCTAssertEqual(problem(RepoRunSetting(kind: .localHTML, folder: "site", page: "../site/index.html")), .pageFileMissing("../site/index.html"))
        XCTAssertEqual(problem(RepoRunSetting(kind: .localHTML, folder: "site", page: "")), .pageFileMissing(""))
    }

    func testANativeAppHasNoPage() throws {
        let saved = try RepoRunSetting(kind: .nativeApp, start: "make run", page: "http://localhost:1/").validated(in: repo.root)
        XCTAssertEqual(saved.page, "")
    }

    func testEveryProblemSaysWhatToChange() {
        let problems: [RunSettingProblem] = [.folderOutsideCheckout, .folderMissing("web"), .startMissing, .pageNotLocal, .pageFileMissing("a.html")]
        for item in problems {
            let text = item.errorDescription ?? ""
            XCTAssertFalse(text.isEmpty)
            XCTAssertTrue(text.hasSuffix("."), text)
        }
        XCTAssertTrue(RunSettingProblem.folderMissing("web").errorDescription?.contains("web") == true)
    }

    func testASavedSettingBecomesThePlan() throws {
        let setting = RepoRunSetting(kind: .webDevServer, folder: "site", build: "npm run build", start: "npm run preview", page: "http://localhost:4173/")
        let plan = RepoRunPlan(setting: setting, checkoutURL: repo.root, isSaved: true)
        XCTAssertTrue(plan.isSaved)
        XCTAssertEqual(plan.stages, [.build, .start])
        XCTAssertEqual(plan.fixedPageURL?.absoluteString, "http://localhost:4173/")
        XCTAssertEqual(plan.displayCommand, "npm run preview")
        XCTAssertEqual(plan.title, "npm run preview · site/")
    }

    func testASettingSurvivesTheProjectFile() throws {
        let setting = RepoRunSetting(kind: .swiftExecutable, folder: "mac", build: "swift build", start: "swift run --skip-build App")
        var linked = LinkedRepo(fullName: "example-org/app", platformTarget: "macos-swiftui", syncPath: "")
        linked.runSetting = setting
        let project = GitHubProject(id: "p", name: "P", designSystemId: "ferro-core", repos: [linked], previewSource: "example-org/app")
        let decoded = try JSONDecoder().decode(GitHubProject.self, from: JSONEncoder().encode(project))
        XCTAssertEqual(decoded.repos.first?.runSetting, setting)
        XCTAssertEqual(decoded.previewSource, "example-org/app")
    }

    func testAProjectFileFromBeforeRunSettingsStillLoads() throws {
        let old = #"{"id":"p","name":"P","designSystemId":"ferro-core","repos":[{"fullName":"o/r","platformTarget":"web-react","syncPath":"","syncStatus":"In Sync","syncMode":"pr"}]}"#
        let project = try JSONDecoder().decode(GitHubProject.self, from: Data(old.utf8))
        XCTAssertNil(project.previewSource)
        XCTAssertNil(project.repos.first?.runSetting)
    }
}

final class RunProcessTests: XCTestCase {
    func testEachStageRunsInALoginShellInTheFolder() throws {
        let repo = try RunFixture(folders: ["site"])
        defer { repo.cleanUp() }
        let setting = RepoRunSetting(kind: .webDevServer, folder: "site", install: "npm install", start: "npm run dev")
        let plan = RepoRunPlan(setting: setting, checkoutURL: repo.root, isSaved: false)
        let process = plan.process(for: .install, environment: ["BROWSER": "none"])
        XCTAssertEqual(process.executable, "/bin/zsh")
        XCTAssertEqual(process.args, ["-lc", "npm install"])
        XCTAssertEqual(process.displayCommand, "npm install")
        XCTAssertEqual(process.workingDirectory.path, repo.root.appendingPathComponent("site").path)
        XCTAssertEqual(process.environment, ["BROWSER": "none"])
        XCTAssertEqual(plan.process(for: .start, environment: [:]).args, ["-lc", "npm run dev"])
    }

    func testToolFoldersJoinThePathAndTheBrowserStaysClosed() {
        let present: Set<String> = ["/opt/homebrew/bin", "/Users/sam/.bun/bin", "/Users/sam/.nvm/versions/node/v22.3.0/bin"]
        let environment = RunEnvironment.make(
            base: ["PATH": "/usr/bin:/bin", "HOME": "/Users/sam"],
            folderExists: { present.contains($0) },
            nodeVersions: { $0 == "/Users/sam/.nvm/versions/node" ? ["v18.0.0", "v22.3.0", "v9.9.9"] : [] })
        XCTAssertEqual(
            environment["PATH"],
            "/usr/bin:/bin:/opt/homebrew/bin:/Users/sam/.bun/bin:/Users/sam/.nvm/versions/node/v22.3.0/bin")
        XCTAssertEqual(environment["BROWSER"], "none")
        XCTAssertEqual(environment["NO_COLOR"], "1")
        XCTAssertEqual(environment["FORCE_COLOR"], "0")
    }

    func testAFolderAlreadyOnThePathIsNotAddedTwice() {
        let environment = RunEnvironment.make(
            base: ["PATH": "/opt/homebrew/bin:/usr/bin", "HOME": "/Users/sam"], folderExists: { _ in true }, nodeVersions: { _ in [] })
        XCTAssertEqual(environment["PATH"]?.components(separatedBy: ":").filter { $0 == "/opt/homebrew/bin" }.count, 1)
    }

    func testColorCodesAreRemovedFromLogLines() {
        XCTAssertEqual(RunLog.clean("\u{1B}[32m➜\u{1B}[39m  Local:   http://localhost:\u{1B}[1m5173\u{1B}[22m/"), "➜  Local:   http://localhost:5173/")
        XCTAssertEqual(RunLog.clean("plain"), "plain")
        XCTAssertEqual(RunLog.clean("50%\r100%"), "100%", "a progress line keeps its last state")
    }

    func testTheLocalAddressIsReadThroughColorCodes() {
        let line = RunLog.clean("  Local: http://localhost:\u{1B}[1m5173\u{1B}[22m/")
        XCTAssertEqual(LiveRepoCommandDetector.extractLocalURL(from: line)?.absoluteString, "http://localhost:5173/")
    }

    func testTheEnvironmentReachesTheProcessAndEveryLineArrivesBeforeTheExit() async throws {
        let repo = try RunFixture()
        defer { repo.cleanUp() }
        final class Lines: @unchecked Sendable {
            private let lock = NSLock()
            private var items: [String] = []
            func add(_ line: String) { lock.withLock { items.append(line) } }
            var all: [String] { lock.withLock { items } }
        }
        let lines = Lines()
        let command = DetectedRunCommand(
            kind: .webDevServer, executable: "/bin/sh", args: ["-c", "echo \"browser=$BROWSER\"; echo last; exit 7"],
            displayCommand: "probe", workingDirectory: repo.root, environment: ["BROWSER": "none"])
        let code = try await LiveRepoSessionManager().runToExit(command: command, onLog: { lines.add($0) })
        XCTAssertEqual(code, 7)
        XCTAssertEqual(lines.all, ["browser=none", "last"])
    }
}

final class PreviewViewportFitTests: XCTestCase {
    func testAWidePaneShowsTheViewportAtFullSize() {
        XCTAssertEqual(CritiqueViewport.split820.fit(availableWidth: 1200), PreviewViewportFit(frameWidth: 820, zoom: 1))
        XCTAssertEqual(CritiqueViewport.desktop1440.fit(availableWidth: 1800), PreviewViewportFit(frameWidth: 1440, zoom: 1))
    }

    func testANarrowPaneScalesThePageSoItStillLaysOutAtTheViewportWidth() {
        let fit = CritiqueViewport.desktop1440.fit(availableWidth: 720)
        XCTAssertEqual(fit.frameWidth, 720)
        XCTAssertEqual(fit.zoom, 0.5)
        XCTAssertEqual(fit.pageWidth, 1440)
        XCTAssertEqual(fit.label(for: .desktop1440), "1440px at 50%")
        XCTAssertEqual(CritiqueViewport.compact390.fit(availableWidth: 720).label(for: .compact390), "390px")
    }

    func testAPaneWithNoWidthYetDoesNotDivideByZero() {
        let fit = CritiqueViewport.desktop1440.fit(availableWidth: 0)
        XCTAssertGreaterThan(fit.zoom, 0)
        XCTAssertGreaterThan(fit.frameWidth, 0)
    }
}
