import XCTest
@testable import FerroDesignerKit

/// Reading a checkout to see whether the site keeps its components in folders named after the
/// tiers of atomic design, and which components it has in each.
final class AtomicLayoutTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("atomic-layout-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func write(_ path: String, _ text: String = "export {};\n") throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func names(_ layout: AtomicLayout?, _ tier: ComponentTier) -> [String] {
        layout?.components(in: tier).map(\.name) ?? []
    }

    func testASiteWithTierFoldersIsAtomic() throws {
        try write("src/atoms/ThemeSwitch.tsx")
        try write("src/atoms/StatusTag.tsx")
        try write("src/molecules/ProjectCard.tsx")
        try write("src/organisms/SiteHeader.tsx")
        try write("src/pages/HomePage.tsx")
        try write("src/styles/base.css", "")
        try write("src/App.tsx")

        let layout = try XCTUnwrap(AtomicLayout.detect(in: root))

        XCTAssertEqual(layout.parent, "src")
        XCTAssertEqual(layout.folders, [.atom: "src/atoms", .molecule: "src/molecules", .organism: "src/organisms", .page: "src/pages"])
        XCTAssertEqual(layout.components.map(\.path), [
            "src/atoms/StatusTag.tsx", "src/atoms/ThemeSwitch.tsx", "src/molecules/ProjectCard.tsx",
            "src/organisms/SiteHeader.tsx", "src/pages/HomePage.tsx"
        ], "By tier from the smallest, then by name")
        XCTAssertEqual(names(layout, .atom), ["StatusTag", "ThemeSwitch"])
        XCTAssertEqual(layout.components.map(\.tier), [.atom, .atom, .molecule, .organism, .page])
        XCTAssertFalse(layout.components.contains(where: \.isFromDesignSystem))
    }

    func testATierTheSiteHasNoFolderForGoesNextToTheOthers() throws {
        try write("src/atoms/Tag.tsx")
        try write("src/molecules/Card.tsx")

        let layout = try XCTUnwrap(AtomicLayout.detect(in: root))

        XCTAssertNil(layout.folders[.template])
        XCTAssertEqual(layout.folder(for: .template), "src/templates")
        XCTAssertEqual(layout.folder(for: .atom), "src/atoms")
    }

    func testPagesAloneOrOneTierAreNotAtomicDesign() throws {
        try write("src/pages/index.tsx")
        try write("src/components/Button.tsx")
        XCTAssertNil(AtomicLayout.detect(in: root), "Many sites have a pages folder")

        try write("src/atoms/Tag.tsx")
        XCTAssertNil(AtomicLayout.detect(in: root), "One tier folder can be a coincidence")

        try write("src/organisms/Header.tsx")
        XCTAssertNotNil(AtomicLayout.detect(in: root))
    }

    func testTheTierFoldersCanBeInAComponentsFolderWithPagesBesideIt() throws {
        try write("src/components/atoms/Tag.tsx")
        try write("src/components/molecules/Card.tsx")
        try write("src/pages/Home.tsx")
        try write("src/templates/Landing.tsx")

        let layout = try XCTUnwrap(AtomicLayout.detect(in: root))

        XCTAssertEqual(layout.parent, "src/components")
        XCTAssertEqual(layout.folders[.page], "src/pages")
        XCTAssertEqual(layout.folders[.template], "src/templates")
        XCTAssertEqual(layout.folder(for: .organism), "src/components/organisms")
        XCTAssertEqual(names(layout, .page), ["Home"])
    }

    func testAComponentCanHaveItsOwnFolder() throws {
        try write("components/atoms/Button/index.tsx")
        try write("components/atoms/Button/Button.module.css", "")
        try write("components/atoms/Badge/Badge.vue")
        try write("components/atoms/notes/readme.md", "")
        try write("components/molecules/search-field.svelte")

        let layout = try XCTUnwrap(AtomicLayout.detect(in: root))

        XCTAssertEqual(layout.parent, "components")
        XCTAssertEqual(layout.components.map(\.path), [
            "components/atoms/Badge/Badge.vue", "components/atoms/Button/index.tsx", "components/molecules/search-field.svelte"
        ])
        XCTAssertEqual(layout.components.map(\.name), ["Badge", "Button", "SearchField"], "A name code can use")
    }

    func testTestsStoriesStylesAndHelpersAreNotComponents() throws {
        try write("src/atoms/Button.tsx")
        try write("src/atoms/Button.test.tsx")
        try write("src/atoms/Button.spec.tsx")
        try write("src/atoms/Button.stories.tsx")
        try write("src/atoms/Button.module.css", "")
        try write("src/atoms/Button.d.ts")
        try write("src/atoms/index.ts")
        try write("src/atoms/helpers.ts")
        try write("src/atoms/Icon.ts")
        try write("src/atoms/.DS_Store", "")
        try write("src/atoms/__tests__/Button.tsx")
        try write("src/molecules/Card.jsx")

        let layout = try XCTUnwrap(AtomicLayout.detect(in: root))

        XCTAssertEqual(names(layout, .atom), ["Button", "Icon"], "A plain script counts when it is named like a component")
        XCTAssertEqual(names(layout, .molecule), ["Card"])
    }

    func testTheFoldersKeepTheSitesOwnSpelling() throws {
        try write("app/Atoms/Tag.tsx")
        try write("app/Molecules/Card.tsx")

        let layout = try XCTUnwrap(AtomicLayout.detect(in: root))

        XCTAssertEqual(layout.folders, [.atom: "app/Atoms", .molecule: "app/Molecules"])
    }

    func testTheAppCanBeInAFolderOfTheRepository() throws {
        try write("apps/site/src/atoms/Tag.tsx")
        try write("apps/site/src/molecules/Card.tsx")

        XCTAssertNil(AtomicLayout.detect(in: root))
        let layout = try XCTUnwrap(AtomicLayout.detect(in: root, appFolder: "apps/site"))
        XCTAssertEqual(layout.parent, "apps/site/src")
        XCTAssertEqual(layout.components.map(\.path), ["apps/site/src/atoms/Tag.tsx", "apps/site/src/molecules/Card.tsx"])
    }

    func testAFileTheAppWroteIsNotTheSitesOwn() throws {
        try write("src/atoms/Tag.tsx")
        try write("src/molecules/Card.tsx", "// Written by Ferro Designer from the Ferro Web design system. Change the component there, not here.\nexport {};\n")
        try write("src/molecules/card.html", "<!-- Written by Ferro Designer from the Ferro Web design system. Change the component there, not here.\n -->\n")

        let layout = try XCTUnwrap(AtomicLayout.detect(in: root))

        XCTAssertEqual(layout.components.map(\.isFromDesignSystem), [false, true, true])
        XCTAssertEqual(layout.sitesOwn("Tag", in: .atom)?.path, "src/atoms/Tag.tsx")
        XCTAssertNil(layout.sitesOwn("Card", in: .molecule), "The app wrote both files")
        XCTAssertNil(layout.sitesOwn("Tag", in: .molecule), "The site has it in another tier")
    }

    func testTheTiersHaveFolderNamesAndLabels() {
        XCTAssertEqual(ComponentTier.allCases.map(\.folderName), ["atoms", "molecules", "organisms", "templates", "pages"])
        XCTAssertEqual(ComponentTier.allCases.map(\.pluralLabel), ["Atoms", "Molecules", "Organisms", "Templates", "Pages"])
    }
}
