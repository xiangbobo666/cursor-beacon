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

    func testStopWhilePlanInProgressBecomesDone() {
        let engine = StatusEngine()
        engine.apply(event(hint: .promptSubmitted))
        engine.apply(plan: samplePlan(statuses: [.completed, .inProgress, .pending]))
        engine.apply(event(hint: .turnCompleted, stop: .completed))
        XCTAssertEqual(engine.snapshot().light, .done)
        XCTAssertEqual(engine.snapshot().reason, "turn_completed")
        XCTAssertEqual(engine.snapshot().plan?.completed, 1)
        XCTAssertEqual(engine.snapshot().plan?.fractionText, "1/3")
    }

    func testThoughtAfterStopDoesNotResurrectRunning() {
        let engine = StatusEngine()
        engine.apply(event(hint: .promptSubmitted))
        engine.apply(event(hint: .turnCompleted, stop: .completed))
        engine.apply(event(hint: .agentThinking))
        XCTAssertEqual(engine.snapshot().light, .done)
    }

    func testAfterAgentResponseCompletesTurn() {
        XCTAssertEqual(
            BeaconEvent.inferHint(hookEvent: "afterAgentResponse", toolName: nil, stopStatus: nil),
            .turnCompleted
        )
        let engine = StatusEngine()
        engine.apply(event(hint: .promptSubmitted))
        engine.apply(
            BeaconEvent(
                ts: ISO8601.string(from: Date()),
                source: .hook,
                conversationID: "conv-1",
                workspaceRoots: ["/tmp/project"],
                hookEvent: "afterAgentResponse"
            )
        )
        XCTAssertEqual(engine.snapshot().light, .done)
    }

    func testPlanCompletionIsApplied() {
        let engine = StatusEngine()
        engine.apply(event(hint: .promptSubmitted))
        engine.apply(plan: samplePlan(statuses: [.completed, .inProgress, .pending]))
        engine.apply(plan: samplePlan(statuses: [.completed, .completed, .completed]))
        XCTAssertEqual(engine.snapshot().light, .done)
        XCTAssertEqual(engine.snapshot().reason, "plan_all_done")
        XCTAssertEqual(engine.snapshot().plan?.fractionText, "3/3")
    }

    func testRecentDoneOutranksStaleRunningInHUDOrder() {
        var now = Date(timeIntervalSince1970: 5_000)
        let engine = StatusEngine() { now }
        engine.apply(event(hint: .agentThinking, ts: now, conversation: "old", workspace: "/tmp/Genesis+Harness"))
        now = now.addingTimeInterval(10)
        engine.apply(event(hint: .turnCompleted, stop: .completed, ts: now, conversation: "new", workspace: "/tmp/cursor-beacon"))
        let snapshot = engine.snapshot(at: now)
        XCTAssertEqual(snapshot.light, .running)
        XCTAssertEqual(snapshot.sessions.first?.conversationID, "new")
        XCTAssertEqual(snapshot.sessions.first?.light, .done)
    }

    func testSameProjectSessionsDoNotShareOnePlan() {
        var now = Date(timeIntervalSince1970: 8_000)
        let engine = StatusEngine { now }
        engine.apply(event(hint: .promptSubmitted, ts: now, conversation: "gen-old", workspace: "/tmp/Genesis+Harness"))
        let plan = genesisPlan(modifiedAt: now, statuses: [.completed, .inProgress])
        engine.apply(plans: [plan])
        now = now.addingTimeInterval(5)
        engine.apply(event(hint: .promptSubmitted, ts: now, conversation: "gen-new", workspace: "/tmp/Genesis+Harness"))
        engine.apply(plans: [plan])
        let snapshot = engine.snapshot(at: now)
        let withPlan = snapshot.sessions.filter { $0.plan?.name == "Stage 2 Controller" }
        XCTAssertEqual(withPlan.count, 1)
        XCTAssertEqual(withPlan.first?.conversationID, "gen-old")
        XCTAssertNil(snapshot.sessions.first { $0.conversationID == "gen-new" }?.plan)
    }

    func testNewSessionDoesNotInheritPreviousPlan() {
        var now = Date(timeIntervalSince1970: 9_000)
        let engine = StatusEngine { now }
        engine.apply(event(hint: .promptSubmitted, ts: now, conversation: "gen-old", workspace: "/tmp/Genesis+Harness"))
        let plan = genesisPlan(
            name: "Stage 3 World Evaluator",
            modifiedAt: now,
            statuses: [.completed, .completed, .completed, .completed, .completed, .completed]
        )
        engine.apply(plans: [plan])
        engine.apply(event(hint: .turnCompleted, stop: .completed, ts: now, conversation: "gen-old", workspace: "/tmp/Genesis+Harness"))
        now = now.addingTimeInterval(30)
        engine.apply(event(hint: .promptSubmitted, ts: now, conversation: "gen-new", workspace: "/tmp/Genesis+Harness"))
        engine.apply(plans: [plan])
        let snapshot = engine.snapshot(at: now)
        XCTAssertNil(snapshot.sessions.first { $0.conversationID == "gen-new" }?.plan)
        XCTAssertFalse(snapshot.sessions.contains { $0.plan?.name == "Stage 3 World Evaluator" && $0.conversationID == "gen-new" })
    }

    func testStaleUnmatchedPlanDoesNotOccupyHUDWhileSessionRuns() {
        var now = Date(timeIntervalSince1970: 12_000)
        let engine = StatusEngine { now }
        let leftover = genesisPlan(modifiedAt: now, statuses: [.completed, .completed, .completed, .completed, .inProgress, .completed])
        now = now.addingTimeInterval(3_600)
        engine.apply(event(hint: .promptSubmitted, ts: now, conversation: "fresh", workspace: "/tmp/Genesis+Harness"))
        engine.apply(plans: [leftover])
        let snapshot = engine.snapshot(at: now)
        XCTAssertEqual(snapshot.sessions.count, 1)
        XCTAssertEqual(snapshot.sessions.first?.conversationID, "fresh")
        XCTAssertNil(snapshot.sessions.first?.plan)
        XCTAssertFalse(snapshot.sessions.contains { $0.plan?.name == "Stage 2 Controller" })
    }

    func testStalePlanDoesNotReturnAfterOtherSessionGoesIdle() {
        var now = Date(timeIntervalSince1970: 14_000)
        let engine = StatusEngine(config: StatusEngineConfig(doneHold: 30, staleRunning: 180)) { now }
        let leftover = genesisPlan(
            modifiedAt: now,
            statuses: [.completed, .completed, .completed, .completed, .inProgress, .completed]
        )
        now = now.addingTimeInterval(3_600)
        engine.apply(event(hint: .promptSubmitted, ts: now, conversation: "other", workspace: "/tmp/cursor-beacon"))
        engine.apply(event(hint: .turnCompleted, stop: .completed, ts: now, conversation: "other", workspace: "/tmp/cursor-beacon"))
        engine.apply(plans: [leftover])
        XCTAssertFalse(engine.snapshot(at: now).sessions.contains { $0.plan?.name == "Stage 2 Controller" })
        now = now.addingTimeInterval(31)
        engine.tick(now: now)
        engine.apply(plans: [leftover])
        let snapshot = engine.snapshot(at: now)
        XCTAssertTrue(snapshot.sessions.isEmpty)
        XCTAssertFalse(snapshot.sessions.contains { $0.plan?.name == "Stage 2 Controller" })
        XCTAssertNil(snapshot.plan)
    }

    func testNoHookStillShowsLeftoverIncompletePlan() {
        let engine = StatusEngine()
        engine.apply(plans: [genesisPlan(modifiedAt: Date(timeIntervalSince1970: 1), statuses: [.completed, .inProgress])])
        XCTAssertEqual(engine.snapshot().plan?.name, "Stage 2 Controller")
        XCTAssertEqual(engine.snapshot().plan?.fractionText, "1/2")
    }

    func testFreshUnmatchedPlanCanStandAloneBesideLiveSession() {
        let now = Date(timeIntervalSince1970: 13_000)
        let engine = StatusEngine { now }
        engine.apply(event(hint: .promptSubmitted, ts: now, conversation: "other", workspace: "/tmp/unrelated-app"))
        let fresh = PlanDocument(
            path: "/Users/someone/.cursor/plans/brand_new.plan.md",
            name: "Brand New",
            todos: [
                PlanTodo(id: "a", content: "one", status: .pending),
                PlanTodo(id: "b", content: "two", status: .pending),
            ],
            modifiedAt: now.addingTimeInterval(1),
            overview: "something else",
            searchText: "Brand New something else"
        )
        engine.apply(plans: [fresh])
        let snapshot = engine.snapshot(at: now)
        let brandNew = snapshot.sessions.first { $0.plan?.name == "Brand New" }
        XCTAssertNotNil(brandNew)
        XCTAssertEqual(brandNew?.light, .running)
        XCTAssertEqual(snapshot.sessions.first { $0.conversationID == "other" }?.light, .running)
        XCTAssertNil(snapshot.sessions.first { $0.conversationID == "other" }?.plan)
        XCTAssertEqual(snapshot.light, .running)
    }

    func testGenericWorkspaceFolderIsNotUsedAsTitle() {
        let session = SessionSnapshot(
            id: "c1",
            light: .done,
            reason: "turn_completed",
            label: "已完成",
            conversationID: "c1",
            workspaceName: "workspace"
        )
        XCTAssertEqual(session.displayTitle, "已完成")
        XCTAssertNil(session.displaySubtitle)
    }

    func testNewSessionTakesPlanOnlyAfterItWritesTheFile() {
        var now = Date(timeIntervalSince1970: 10_000)
        let engine = StatusEngine { now }
        engine.apply(event(hint: .promptSubmitted, ts: now, conversation: "gen-old", workspace: "/tmp/Genesis+Harness"))
        let original = genesisPlan(modifiedAt: now, statuses: [.completed, .inProgress])
        engine.apply(plans: [original])
        engine.apply(event(hint: .turnCompleted, stop: .completed, ts: now, conversation: "gen-old", workspace: "/tmp/Genesis+Harness"))
        now = now.addingTimeInterval(20)
        engine.apply(event(hint: .promptSubmitted, ts: now, conversation: "gen-new", workspace: "/tmp/Genesis+Harness"))
        let rewritten = genesisPlan(modifiedAt: now, statuses: [.completed, .completed, .inProgress])
        engine.apply(plans: [rewritten])
        let snapshot = engine.snapshot(at: now)
        XCTAssertEqual(snapshot.sessions.first { $0.conversationID == "gen-new" }?.plan?.fractionText, "2/3")
        XCTAssertNil(snapshot.sessions.first { $0.conversationID == "gen-old" }?.plan)
    }

    func testCompletedPlanDoesNotFollowNextPromptInSameSession() {
        var now = Date(timeIntervalSince1970: 11_000)
        let engine = StatusEngine { now }
        engine.apply(event(hint: .promptSubmitted, ts: now, conversation: "gen", workspace: "/tmp/Genesis+Harness"))
        engine.apply(plans: [genesisPlan(name: "Stage 3 World Evaluator", modifiedAt: now, statuses: [.completed, .inProgress])])
        now = now.addingTimeInterval(2)
        let finished = genesisPlan(name: "Stage 3 World Evaluator", modifiedAt: now, statuses: [.completed, .completed])
        engine.apply(plans: [finished])
        XCTAssertEqual(engine.snapshot(at: now).plan?.fractionText, "2/2")
        now = now.addingTimeInterval(5)
        engine.apply(event(hint: .promptSubmitted, ts: now, conversation: "gen", workspace: "/tmp/Genesis+Harness"))
        engine.apply(plans: [finished])
        XCTAssertNil(engine.snapshot(at: now).plan)
        XCTAssertEqual(engine.snapshot(at: now).light, .running)
    }

    func testGlobalPlanDoesNotBindToUnrelatedWorkspace() {
        let engine = StatusEngine()
        engine.apply(event(hint: .promptSubmitted, conversation: "beacon", workspace: "/tmp/cursor-beacon"))
        engine.apply(event(hint: .promptSubmitted, conversation: "gen", workspace: "/tmp/Genesis+Harness"))
        engine.apply(plans: [genesisPlan(modifiedAt: Date(), statuses: [.completed, .inProgress])])
        let snapshot = engine.snapshot()
        let beacon = snapshot.sessions.first { $0.conversationID == "beacon" }
        let genesis = snapshot.sessions.first { $0.conversationID == "gen" }
        XCTAssertNil(beacon?.plan)
        XCTAssertEqual(genesis?.plan?.name, "Stage 2 Controller")
    }

    func testFreshPlanAfterStopNeedsYou() {
        let engine = StatusEngine()
        engine.apply(event(hint: .turnCompleted, stop: .completed))
        engine.apply(plan: samplePlan(statuses: [.pending, .pending]))
        XCTAssertEqual(engine.snapshot().light, .needsYou)
        XCTAssertEqual(engine.snapshot().reason, "awaiting_plan_build")
        XCTAssertEqual(engine.snapshot().plan?.fractionText, "0/2")
    }

    func testNoHookPlanAllDoneGoesGreen() {
        let engine = StatusEngine()
        engine.apply(plan: samplePlan(statuses: [.completed, .inProgress]))
        XCTAssertEqual(engine.snapshot().light, .running)
        engine.apply(plan: samplePlan(statuses: [.completed, .completed]))
        XCTAssertEqual(engine.snapshot().light, .done)
        XCTAssertEqual(engine.snapshot().reason, "plan_all_done")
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

    func testClearDoesNotResurrectUnchangedPlan() {
        let engine = StatusEngine()
        let plan = samplePlan(statuses: [.completed, .inProgress, .pending])
        engine.apply(plan: plan)
        XCTAssertEqual(engine.snapshot().light, .running)
        engine.clear(dismissing: [plan])
        engine.apply(plans: [plan])
        XCTAssertEqual(engine.snapshot().light, .idle)
        XCTAssertTrue(engine.snapshot().sessions.isEmpty)

        let updated = samplePlan(statuses: [.completed, .completed, .inProgress])
        engine.apply(plans: [updated])
        XCTAssertEqual(engine.snapshot().light, .running)
        XCTAssertEqual(engine.snapshot().plan?.fractionText, "2/3")
    }

    func testIdleIncompletePlanIsHidden() {
        var now = Date(timeIntervalSince1970: 1_000)
        let engine = StatusEngine(config: StatusEngineConfig(doneHold: 1, staleRunning: 1)) { now }
        engine.apply(plan: samplePlan(statuses: [.completed, .inProgress]))
        XCTAssertEqual(engine.snapshot(at: now).light, .running)
        now = now.addingTimeInterval(2)
        engine.tick(now: now)
        XCTAssertEqual(engine.snapshot(at: now).light, .idle)
        XCTAssertTrue(engine.snapshot(at: now).sessions.isEmpty)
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
        ts: Date = Date(),
        conversation: String = "conv-1",
        workspace: String = "/tmp/project"
    ) -> BeaconEvent {
        BeaconEvent(
            ts: ISO8601.string(from: ts),
            source: .hook,
            conversationID: conversation,
            workspaceRoots: [workspace],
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

    private func genesisPlan(
        name: String = "Stage 2 Controller",
        modifiedAt: Date,
        statuses: [PlanTodoStatus]
    ) -> PlanDocument {
        let todos = statuses.enumerated().map { index, status in
            PlanTodo(id: "t\(index)", content: "Step \(index)", status: status)
        }
        return PlanDocument(
            path: "/Users/someone/.cursor/plans/\(name.lowercased().replacingOccurrences(of: " ", with: "_")).plan.md",
            name: name,
            todos: todos,
            modifiedAt: modifiedAt,
            overview: "Genesis pick-lift",
            searchText: "\(name) Genesis+Harness genesis_harness pick-lift"
        )
    }
}
