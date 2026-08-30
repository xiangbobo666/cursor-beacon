import XCTest
@testable import CursorBeaconCore

final class StatusEngineTests: XCTestCase {
    func testPriorityNeedsYouBeatsRunningAndDone() {
        let engine = StatusEngine()
        engine.apply(event(hint: .promptSubmitted))
        XCTAssertEqual(engine.snapshot().light, .running)

        engine.apply(event(hint: .askQuestion, tool: "AskQuestion"))
        XCTAssertEqual(engine.snapshot().light, .needsYou)

        engine.apply(event(hint: .toolStarted, tool: "Read"))
        XCTAssertEqual(engine.snapshot().light, .running)
    }

    func testTurnCompletedBecomesDone() {
        let engine = StatusEngine()
        engine.apply(event(hint: .promptSubmitted))
        engine.apply(event(hint: .turnCompleted, stop: .completed))
        XCTAssertEqual(engine.snapshot().light, .done)
        XCTAssertEqual(engine.snapshot().label, "已完成")
    }

    func testTurnFailedIsNeedsYou() {
        let engine = StatusEngine()
        engine.apply(event(hint: .promptSubmitted))
        engine.apply(event(hint: .turnFailed, stop: .error))
        XCTAssertEqual(engine.snapshot().light, .needsYou)
        XCTAssertEqual(engine.snapshot().reason, "turn_failed")
    }

    func testPlanProgressStaysOnSnapshot() {
        let engine = StatusEngine()
        engine.apply(plan: samplePlan(statuses: [.completed, .inProgress, .pending]))
        let snapshot = engine.snapshot()
        XCTAssertEqual(snapshot.light, .running)
        XCTAssertEqual(snapshot.plan?.fractionText, "1/3")
        XCTAssertEqual(snapshot.plan?.currentTodo, "Step 1")
        XCTAssertEqual(snapshot.reason, "plan_todo_active")
    }

    func testStopWhilePlanInProgressStaysRunning() {
        let engine = StatusEngine()
        engine.apply(plan: samplePlan(statuses: [.completed, .inProgress, .pending]))
        engine.apply(event(hint: .turnCompleted, stop: .completed))
        XCTAssertEqual(engine.snapshot().light, .running)
        XCTAssertEqual(engine.snapshot().plan?.completed, 1)
    }

    func testFreshPlanAfterStopNeedsYou() {
        let engine = StatusEngine()
        engine.apply(event(hint: .turnCompleted, stop: .completed))
        engine.apply(plan: samplePlan(statuses: [.pending, .pending]))
        XCTAssertEqual(engine.snapshot().light, .needsYou)
        XCTAssertEqual(engine.snapshot().reason, "awaiting_plan_build")
        XCTAssertEqual(engine.snapshot().plan?.fractionText, "0/2")
    }

    func testPlanAllDoneBecomesGreen() {
        let engine = StatusEngine()
        engine.apply(event(hint: .turnCompleted, stop: .completed))
        engine.apply(plan: samplePlan(statuses: [.completed, .completed]))
        XCTAssertEqual(engine.snapshot().light, .done)
        XCTAssertEqual(engine.snapshot().plan?.fractionText, "2/2")
    }

    func testDoneCoolsToIdle() {
        var now = Date(timeIntervalSince1970: 1_000)
        let engine = StatusEngine(config: StatusEngineConfig(doneHold: 30, staleRunning: 180)) { now }
        engine.apply(event(hint: .turnCompleted, stop: .completed, ts: now))
        XCTAssertEqual(engine.snapshot(at: now).light, .done)
        now = now.addingTimeInterval(29)
        engine.tick(now: now)
        XCTAssertEqual(engine.snapshot(at: now).light, .done)
        now = now.addingTimeInterval(2)
        engine.tick(now: now)
        XCTAssertEqual(engine.snapshot(at: now).light, .idle)
    }

    func testNeedsYouDoesNotAutoClear() {
        var now = Date(timeIntervalSince1970: 1_000)
        let engine = StatusEngine(config: StatusEngineConfig(doneHold: 1, staleRunning: 1)) { now }
        engine.apply(event(hint: .askQuestion, tool: "AskQuestion", ts: now))
        now = now.addingTimeInterval(60)
        engine.tick(now: now)
        XCTAssertEqual(engine.snapshot(at: now).light, .needsYou)
    }

    func testClearResets() {
        let engine = StatusEngine()
        engine.apply(event(hint: .askQuestion, tool: "AskQuestion"))
        engine.apply(plan: samplePlan(statuses: [.inProgress]))
        engine.clear()
        XCTAssertEqual(engine.snapshot().light, .idle)
        XCTAssertNil(engine.snapshot().plan)
    }

    func testInferHintFromRawHookEvent() {
        let event = BeaconEvent(
            ts: ISO8601.string(from: Date()),
            source: .hook,
            hookEvent: "preToolUse",
            toolName: "AskQuestion"
        )
        XCTAssertEqual(event.resolvedHint, .askQuestion)
    }

    private func event(
        hint: EventHint,
        tool: String? = nil,
        stop: StopStatus? = nil,
        ts: Date = Date()
    ) -> BeaconEvent {
        BeaconEvent(
            ts: ISO8601.string(from: ts),
            source: .hook,
            conversationID: "conv-1",
            workspaceRoots: ["/tmp/project"],
            hookEvent: "test",
            toolName: tool,
            stopStatus: stop,
            hint: hint
        )
    }

    private func samplePlan(statuses: [PlanTodoStatus]) -> PlanDocument {
        let todos = statuses.enumerated().map { index, status in
            PlanTodo(id: "t\(index)", content: "Step \(index)", status: status)
        }
        return PlanDocument(path: "/tmp/sample.plan.md", name: "Example Feature", todos: todos, modifiedAt: Date())
    }
}
