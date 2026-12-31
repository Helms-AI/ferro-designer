import XCTest
@testable import FerroDesignerKit

/// Deleting a project asks first, and the question says what is removed and what is kept.
final class ProjectDeletionNoticeTests: XCTestCase {
    private func project(repos: Int) -> GitHubProject {
        GitHubProject(id: "demo", name: "Demo", designSystemId: "ferro-core", repos: (0..<repos).map {
            LinkedRepo(fullName: "acme/site-\($0)", platformTarget: "web-react", syncPath: "tokens.css", localPath: nil)
        })
    }

    func testAProjectWithoutRepositories() {
        XCTAssertEqual(
            project(repos: 0).deletionNotice,
            "The project is removed from Ferro Designer. Its design system is kept."
        )
    }

    func testTheNoticeCountsTheLinksAndNamesWhatIsKept() {
        XCTAssertEqual(
            project(repos: 1).deletionNotice,
            "The project and its link to 1 repository are removed from Ferro Designer. The repository, its local checkout and the design system are kept."
        )
        XCTAssertEqual(
            project(repos: 3).deletionNotice,
            "The project and its links to 3 repositories are removed from Ferro Designer. The repositories, their local checkouts and the design system are kept."
        )
    }
}
