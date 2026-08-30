import XCTest
@testable import CursorBeaconCore

final class PlanParserTests: XCTestCase {
    func testParsesSampleFixture() throws {
        let url = fixtureURL("fixtures/plans/sample.plan.md")
        let document = try XCTUnwrap(PlanParser.parseFile(at: url))

        XCTAssertEqual(document.name, "Example Feature")
        XCTAssertEqual(document.todos.count, 3)
        XCTAssertEqual(document.todos[0].status, .completed)
        XCTAssertEqual(document.todos[1].status, .inProgress)
        XCTAssertEqual(document.todos[1].content, "Implement StatusEngine priority")
        XCTAssertEqual(document.progress.completed, 1)
        XCTAssertEqual(document.progress.total, 3)
        XCTAssertEqual(document.progress.currentTodo, "Implement StatusEngine priority")
        XCTAssertFalse(document.isAwaitingBuild)
    }

    func testUnknownStatusBecomesPending() {
        let markdown = """
        ---
        name: Odd
        todos:
          - id: a
            content: Mystery
            status: blocked
        ---
        """
        let document = PlanParser.parse(markdown: markdown, path: "/tmp/odd.plan.md", modifiedAt: Date())
        XCTAssertEqual(document?.todos.first?.status, .pending)
    }

    func testSelectsNewestIncompletePlan() {
        let older = PlanDocument(
            path: "/a.plan.md",
            name: "Old",
            todos: [PlanTodo(id: "1", content: "x", status: .inProgress)],
            modifiedAt: Date(timeIntervalSince1970: 1)
        )
        let newer = PlanDocument(
            path: "/b.plan.md",
            name: "New",
            todos: [PlanTodo(id: "1", content: "y", status: .pending)],
            modifiedAt: Date(timeIntervalSince1970: 9)
        )
        let done = PlanDocument(
            path: "/c.plan.md",
            name: "Done",
            todos: [PlanTodo(id: "1", content: "z", status: .completed)],
            modifiedAt: Date(timeIntervalSince1970: 99)
        )
        let active = PlanStore.selectActive(from: [older, newer, done])
        XCTAssertEqual(active?.name, "New")
    }

    func testAwaitingBuildWhenAllPending() {
        let markdown = """
        ---
        name: Fresh Plan
        todos:
          - id: a
            content: First
            status: pending
          - id: b
            content: Second
            status: pending
        ---
        """
        let document = PlanParser.parse(markdown: markdown, path: "/tmp/fresh.plan.md", modifiedAt: Date())
        XCTAssertEqual(document?.isAwaitingBuild, true)
        XCTAssertEqual(document?.progress.currentTodo, "First")
    }

    func testBodyHorizontalRuleDoesNotDropWorkspaceMentions() {
        let markdown = """
        ---
        name: Stage 5 Harness
        overview: Fake Planner loop
        todos:
          - id: protocol-state-context
            content: add protocol
            status: in_progress
        isProject: false
        ---

        See [doc/Genesis_Harness_Staged_Delivery.md](doc/Genesis_Harness_Staged_Delivery.md).

        ---

        Later section about models.
        """
        let document = PlanParser.parse(markdown: markdown, path: "/tmp/stage_5.plan.md", modifiedAt: Date())
        XCTAssertTrue(document?.searchText.lowercased().contains("genesis") == true)
        XCTAssertEqual(document?.progress.inProgressCount, 1)
    }

    func testMissingFrontmatterReturnsNil() {
        XCTAssertNil(PlanParser.parse(markdown: "# just markdown", path: "/tmp/x.md", modifiedAt: Date()))
    }

    private func fixtureURL(_ relative: String) -> URL {
        URL(fileURLWithPath: #file)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent(relative)
    }
}
