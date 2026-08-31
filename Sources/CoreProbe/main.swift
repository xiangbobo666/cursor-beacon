import CursorBeaconCore
import Foundation

@discardableResult
func expect(_ condition: Bool, _ message: String) -> Bool {
    if !condition {
        fputs("FAIL \(message)\n", stderr)
        return false
    }
    fputs("ok \(message)\n", stdout)
    return true
}

func iso(_ date: Date = Date()) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.string(from: date)
}

func event(
    _ hint: EventHint,
    tool: String? = nil,
    stop: StopStatus? = nil,
    at: Date = Date(),
    conversationID: String = "conv-1",
    workspace: String = "/tmp/project"
) -> BeaconEvent {
    BeaconEvent(
        ts: iso(at),
        source: .hook,
        conversationID: conversationID,
        workspaceRoots: [workspace],
        hookEvent: "test",
        toolName: tool,
        stopStatus: stop,
        hint: hint
    )
}

func samplePlan(_ statuses: [PlanTodoStatus]) -> PlanDocument {
    let todos = statuses.enumerated().map { index, status in
        PlanTodo(id: "t\(index)", content: "Step \(index)", status: status)
    }
    return PlanDocument(path: "/tmp/sample.plan.md", name: "Example Feature", todos: todos, modifiedAt: Date())
}

func repoRoot() -> URL {
    URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
}

var failed = 0

func check(_ condition: Bool, _ message: String) {
    if !expect(condition, message) {
        failed += 1
    }
}

let fixture = repoRoot().appendingPathComponent("fixtures/plans/sample.plan.md")
if let document = PlanParser.parseFile(at: fixture) {
    check(document.name == "Example Feature", "parse name")
    check(document.todos.count == 3, "parse todo count")
    check(document.progress.completed == 1, "parse completed")
    check(document.progress.currentTodo == "Implement StatusEngine priority", "parse current todo")
} else {
    check(false, "parse sample fixture")
}

let engine = StatusEngine()
engine.apply(event(.promptSubmitted))
check(engine.snapshot().light == .running, "prompt -> running")
engine.apply(event(.askQuestion, tool: "AskQuestion"))
check(engine.snapshot().light == .needsYou, "ask -> needs_you")
let switchHint = BeaconEvent.inferHint(hookEvent: "preToolUse", toolName: "SwitchMode", stopStatus: nil)
check(switchHint == .askQuestion, "SwitchMode infers needs_you")
let fileHint = BeaconEvent.inferHint(hookEvent: "afterFileEdit", toolName: nil, stopStatus: nil)
check(fileHint == .toolStarted, "afterFileEdit infers running")
engine.apply(event(.toolStarted, tool: "Read"))
check(engine.snapshot().light == .running, "later tool clears ask")

let doneEngine = StatusEngine()
doneEngine.apply(event(.turnCompleted, stop: .completed))
check(doneEngine.snapshot().light == .done, "stop completed -> done")

let failEngine = StatusEngine()
failEngine.apply(event(.turnFailed, stop: .error))
check(failEngine.snapshot().light == .needsYou, "stop error -> needs_you")

let planEngine = StatusEngine()
planEngine.apply(event(.promptSubmitted))
planEngine.apply(plan: samplePlan([.completed, .inProgress, .pending]))
check(planEngine.snapshot().light == .running, "in_progress plan -> running")
check(planEngine.snapshot().plan?.fractionText == "1/3", "plan fraction")
planEngine.apply(event(.turnCompleted, stop: .completed))
check(planEngine.snapshot().light == .done, "stop while todos remain -> done")
let responseHint = BeaconEvent.inferHint(hookEvent: "afterAgentResponse", toolName: nil, stopStatus: nil)
check(responseHint == .turnCompleted, "afterAgentResponse infers done")

let completeEngine = StatusEngine()
completeEngine.apply(event(.promptSubmitted))
completeEngine.apply(plan: samplePlan([.completed, .inProgress, .pending]))
completeEngine.apply(plan: samplePlan([.completed, .completed, .completed]))
check(completeEngine.snapshot().light == .done, "plan all complete -> done")
check(completeEngine.snapshot().reason == "plan_all_done", "plan all complete reason")
check(completeEngine.snapshot().plan?.fractionText == "3/3", "plan all complete fraction")

let noHookDone = StatusEngine()
noHookDone.apply(plan: samplePlan([.completed, .inProgress]))
check(noHookDone.snapshot().light == .running, "no-hook in_progress -> running")
noHookDone.apply(plan: samplePlan([.completed, .completed]))
check(noHookDone.snapshot().light == .done, "no-hook plan all complete -> done")
check(noHookDone.snapshot().reason == "plan_all_done", "no-hook plan all complete reason")

let buildEngine = StatusEngine()
buildEngine.apply(event(.turnCompleted, stop: .completed))
buildEngine.apply(plan: samplePlan([.pending, .pending]))
check(buildEngine.snapshot().light == .needsYou, "fresh plan after stop -> needs_you")
check(buildEngine.snapshot().reason == "awaiting_plan_build", "awaiting build reason")

var now = Date(timeIntervalSince1970: 1_000)
let cool = StatusEngine(config: StatusEngineConfig(doneHold: 30, staleRunning: 180)) { now }
cool.apply(event(.turnCompleted, stop: .completed, at: now))
now = now.addingTimeInterval(31)
cool.tick(now: now)
check(cool.snapshot(at: now).light == .idle, "done cools to idle")

let stuck = StatusEngine(config: StatusEngineConfig(doneHold: 1, staleRunning: 1)) { now }
stuck.apply(event(.askQuestion, tool: "AskQuestion", at: now))
now = now.addingTimeInterval(60)
stuck.tick(now: now)
check(stuck.snapshot(at: now).light == .needsYou, "needs_you does not auto-clear")

let multi = StatusEngine()
multi.apply(event(.promptSubmitted, conversationID: "a", workspace: "/tmp/alpha"))
multi.apply(event(.askQuestion, tool: "AskQuestion", conversationID: "b", workspace: "/tmp/beta"))
check(multi.snapshot().sessions.count == 2, "two sessions tracked")
check(multi.snapshot().light == .needsYou, "aggregate follows reddest session")
check(multi.snapshot().sessions.contains(where: { $0.workspaceName == "alpha" && $0.light == .running }), "alpha stays yellow")
check(multi.snapshot().sessions.contains(where: { $0.workspaceName == "beta" && $0.light == .needsYou }), "beta is red")

let bound = StatusEngine()
bound.apply(event(.promptSubmitted, conversationID: "gen", workspace: "/tmp/work/Genesis+Harness"))
bound.apply(event(.toolStarted, conversationID: "ws", workspace: "/tmp/work/workspace"))
let globalPlan = PlanDocument(
    path: BeaconPaths.userPlans.appendingPathComponent("stage_2.plan.md").path,
    name: "Stage 2 Controller",
    todos: [
        PlanTodo(id: "a", content: "done", status: .completed),
        PlanTodo(id: "b", content: "开可交互窗口演示", status: .inProgress),
    ],
    modifiedAt: Date(),
    overview: "Genesis pick-lift",
    searchText: "Stage 2 Controller Genesis+Harness genesis_harness pick-lift"
)
let finishedPlan = PlanDocument(
    path: BeaconPaths.userPlans.appendingPathComponent("stage_1.plan.md").path,
    name: "Stage 1 Scene",
    todos: [
        PlanTodo(id: "a", content: "packaging", status: .completed),
        PlanTodo(id: "b", content: "scene", status: .completed),
    ],
    modifiedAt: Date(),
    overview: "genesis-harness scene",
    searchText: "Stage 1 Scene genesis-harness"
)
bound.apply(plans: [finishedPlan, globalPlan])
check(bound.snapshot().sessions.contains(where: { $0.displayTitle == "Genesis+Harness" && $0.plan?.name == "Stage 2 Controller" }), "global plan binds to Genesis+Harness")
check(bound.snapshot().sessions.contains(where: { $0.plan?.fractionText == "1/2" }), "in-progress plan fraction shows")
check(!bound.snapshot().sessions.contains(where: { $0.displayTitle == BeaconPaths.home.lastPathComponent }), "does not invent home-folder session")
check(!bound.snapshot().sessions.contains(where: { $0.plan?.name == "Stage 1 Scene" }), "completed leftover plan is not a fake row")

let twinNow = Date(timeIntervalSince1970: 20_000)
let twin = StatusEngine { twinNow }
twin.apply(event(.promptSubmitted, at: twinNow, conversationID: "gen-old", workspace: "/tmp/Genesis+Harness"))
let twinPlan = PlanDocument(
    path: BeaconPaths.userPlans.appendingPathComponent("stage_2.plan.md").path,
    name: "Stage 2 Controller",
    todos: [
        PlanTodo(id: "a", content: "done", status: .completed),
        PlanTodo(id: "b", content: "开可交互窗口演示", status: .inProgress),
    ],
    modifiedAt: twinNow,
    overview: "Genesis pick-lift",
    searchText: "Stage 2 Controller Genesis+Harness genesis_harness pick-lift"
)
twin.apply(plans: [twinPlan])
twin.apply(event(.turnCompleted, stop: .completed, at: twinNow, conversationID: "gen-old", workspace: "/tmp/Genesis+Harness"))
let twinLater = twinNow.addingTimeInterval(15)
twin.apply(event(.promptSubmitted, at: twinLater, conversationID: "gen-new", workspace: "/tmp/Genesis+Harness"))
twin.apply(plans: [twinPlan])
let twinSnapshot = twin.snapshot(at: twinLater)
let twinPlanRows = twinSnapshot.sessions.filter { $0.plan?.name == "Stage 2 Controller" }
check(twinPlanRows.count <= 1, "same project two sessions share one plan row")
check(twinSnapshot.sessions.first { $0.conversationID == "gen-new" }?.plan == nil, "new session does not inherit leftover plan")
check(twinPlanRows.first?.conversationID != "gen-new", "running new session does not steal unchanged plan")

var leftoverNow = Date(timeIntervalSince1970: 40_000)
let leftoverEngine = StatusEngine { leftoverNow }
let staleStage2 = PlanDocument(
    path: BeaconPaths.userPlans.appendingPathComponent("stage_2.plan.md").path,
    name: "Stage 2 Controller",
    todos: [
        PlanTodo(id: "a", content: "done", status: .completed),
        PlanTodo(id: "visual-gate", content: "开可交互窗口演示 pick-lift，等用户亲眼确认效果", status: .inProgress),
    ],
    modifiedAt: leftoverNow,
    overview: "Genesis pick-lift",
    searchText: "Stage 2 Controller Genesis+Harness genesis_harness pick-lift"
)
leftoverNow = leftoverNow.addingTimeInterval(3_600)
leftoverEngine.apply(event(.promptSubmitted, at: leftoverNow, conversationID: "fresh", workspace: "/tmp/Genesis+Harness"))
leftoverEngine.apply(plans: [staleStage2])
let leftoverSnap = leftoverEngine.snapshot(at: leftoverNow)
check(leftoverSnap.sessions.count == 1, "stale Stage 2 does not add a fake row")
check(leftoverSnap.sessions.first?.conversationID == "fresh", "only the live chat remains")
check(leftoverSnap.plan == nil, "stale unmatched Stage 2 is hidden while a chat runs")
check(!leftoverSnap.sessions.contains(where: { $0.plan?.name == "Stage 2 Controller" }), "Stage 2 leftover is not on HUD")

let freshNow = Date(timeIntervalSince1970: 13_000)
let freshEngine = StatusEngine { freshNow }
freshEngine.apply(event(.promptSubmitted, at: freshNow, conversationID: "other", workspace: "/tmp/unrelated-app"))
let brandNew = PlanDocument(
    path: "/Users/someone/.cursor/plans/brand_new.plan.md",
    name: "Brand New",
    todos: [
        PlanTodo(id: "a", content: "one", status: .pending),
        PlanTodo(id: "b", content: "two", status: .pending),
    ],
    modifiedAt: freshNow.addingTimeInterval(1),
    overview: "something else",
    searchText: "Brand New something else"
)
freshEngine.apply(plans: [brandNew])
let freshSnap = freshEngine.snapshot(at: freshNow)
check(freshSnap.sessions.contains(where: { $0.plan?.name == "Brand New" && $0.light == .running }), "fresh unmatched pending plan stands alone")
check(freshSnap.sessions.first { $0.conversationID == "other" }?.plan == nil, "fresh unmatched plan does not bind to unrelated chat")
check(freshSnap.light == .running, "fresh unmatched beside running stays yellow")

var afterDone = Date(timeIntervalSince1970: 50_000)
let afterEngine = StatusEngine(config: StatusEngineConfig(doneHold: 30, staleRunning: 180)) { afterDone }
let staleAfter = PlanDocument(
    path: BeaconPaths.userPlans.appendingPathComponent("stage_2.plan.md").path,
    name: "Stage 2 Controller",
    todos: [
        PlanTodo(id: "a", content: "done", status: .completed),
        PlanTodo(id: "visual-gate", content: "开可交互窗口演示 pick-lift，等用户亲眼确认效果", status: .inProgress),
    ],
    modifiedAt: afterDone,
    overview: "Genesis pick-lift",
    searchText: "Stage 2 Controller Genesis+Harness genesis_harness pick-lift"
)
afterDone = afterDone.addingTimeInterval(3_600)
afterEngine.apply(event(.promptSubmitted, at: afterDone, conversationID: "other", workspace: "/tmp/cursor-beacon"))
afterEngine.apply(event(.turnCompleted, stop: .completed, at: afterDone, conversationID: "other", workspace: "/tmp/cursor-beacon"))
afterEngine.apply(plans: [staleAfter])
afterDone = afterDone.addingTimeInterval(31)
afterEngine.tick(now: afterDone)
afterEngine.apply(plans: [staleAfter])
let afterSnap = afterEngine.snapshot(at: afterDone)
check(afterSnap.sessions.isEmpty, "HUD empty after the other task cools to idle")
check(afterSnap.plan == nil, "stale Stage 2 does not return after another task finishes")

var stageNow = Date(timeIntervalSince1970: 30_000)
let stage = StatusEngine { stageNow }
stage.apply(event(.promptSubmitted, at: stageNow, conversationID: "old", workspace: "/tmp/Genesis+Harness"))
let stage3 = PlanDocument(
    path: BeaconPaths.userPlans.appendingPathComponent("stage_3.plan.md").path,
    name: "Stage 3 World Evaluator",
    todos: (1...6).map { PlanTodo(id: "t\($0)", content: "Step \($0)", status: .completed) },
    modifiedAt: stageNow,
    overview: "Genesis evaluator",
    searchText: "Stage 3 World Evaluator Genesis+Harness genesis_harness"
)
stage.apply(plans: [stage3])
stage.apply(event(.turnCompleted, stop: .completed, at: stageNow, conversationID: "old", workspace: "/tmp/Genesis+Harness"))
stageNow = stageNow.addingTimeInterval(45)
stage.apply(event(.promptSubmitted, at: stageNow, conversationID: "fresh", workspace: "/tmp/Genesis+Harness"))
stage.apply(plans: [stage3])
check(stage.snapshot(at: stageNow).sessions.first { $0.conversationID == "fresh" }?.plan == nil, "completed Stage 3 does not follow a new chat")

let follow = StatusEngine { stageNow }
follow.apply(event(.promptSubmitted, at: stageNow, conversationID: "same", workspace: "/tmp/Genesis+Harness"))
let stage3Running = PlanDocument(
    path: stage3.path,
    name: stage3.name,
    todos: [
        PlanTodo(id: "t1", content: "Step 1", status: .completed),
        PlanTodo(id: "t2", content: "Step 2", status: .completed),
        PlanTodo(id: "t3", content: "Step 3", status: .completed),
        PlanTodo(id: "t4", content: "Step 4", status: .completed),
        PlanTodo(id: "t5", content: "Step 5", status: .completed),
        PlanTodo(id: "t6", content: "Step 6", status: .inProgress),
    ],
    modifiedAt: stageNow,
    overview: stage3.overview,
    searchText: stage3.searchText
)
follow.apply(plans: [stage3Running])
let stage3Done = PlanDocument(
    path: stage3.path,
    name: stage3.name,
    todos: stage3.todos,
    modifiedAt: stageNow.addingTimeInterval(1),
    overview: stage3.overview,
    searchText: stage3.searchText
)
follow.apply(plans: [stage3Done])
check(follow.snapshot(at: stageNow).plan?.fractionText == "6/6", "same session shows just-finished plan")
stageNow = stageNow.addingTimeInterval(5)
follow.apply(event(.promptSubmitted, at: stageNow, conversationID: "same", workspace: "/tmp/Genesis+Harness"))
follow.apply(plans: [stage3Done])
check(follow.snapshot(at: stageNow).plan == nil, "next prompt in same session drops completed plan")
check(follow.snapshot(at: stageNow).light == .running, "next prompt is running without leftover 6/6")

do {
    let existing = """
    {"version":1,"hooks":{"stop":[{"command":"./hooks/other.sh"}]}}
    """.data(using: .utf8)
    let merged = try HookInstall.merge(existingJSON: existing, command: "./hooks/cursor-beacon-publish.py")
    let root = try JSONSerialization.jsonObject(with: merged) as? [String: Any]
    let hooks = root?["hooks"] as? [String: Any]
    let stop = hooks?["stop"] as? [[String: Any]]
    check(stop?.count == 2, "hook merge keeps foreign entry")
    let removed = try HookInstall.uninstall(existingJSON: merged)
    let after = try JSONSerialization.jsonObject(with: removed) as? [String: Any]
    let stopAfter = (after?["hooks"] as? [String: Any])?["stop"] as? [[String: Any]]
    check(stopAfter?.count == 1, "hook uninstall keeps foreign entry")
} catch {
    check(false, "hook install JSON: \(error)")
}

let dismiss = StatusEngine()
let leftover = samplePlan([.completed, .inProgress, .pending])
dismiss.apply(plan: leftover)
dismiss.clear(dismissing: [leftover])
dismiss.apply(plans: [leftover])
check(dismiss.snapshot().light == .idle, "cleared plan does not come back unchanged")
check(dismiss.snapshot().sessions.isEmpty, "cleared HUD has no leftover rows")

let hrPlanMarkdown = """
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
if let hrPlan = PlanParser.parse(markdown: hrPlanMarkdown, path: "/tmp/stage_5.plan.md", modifiedAt: Date()) {
    check(hrPlan.searchText.lowercased().contains("genesis"), "body --- rule keeps genesis in searchText")
    let bindNow = Date(timeIntervalSince1970: 60_000)
    let bind = StatusEngine { bindNow }
    bind.apply(event(.promptSubmitted, at: bindNow, conversationID: "gen", workspace: "/tmp/work/Genesis+Harness"))
    bind.apply(plans: [hrPlan])
    check(bind.snapshot(at: bindNow).sessions.first { $0.conversationID == "gen" }?.plan?.name == "Stage 5 Harness", "Stage 5 binds to Genesis+Harness")
    check(!bind.snapshot(at: bindNow).sessions.contains(where: { $0.id.hasPrefix("plan:") && $0.plan?.name == "Stage 5 Harness" }), "Stage 5 is not a fake unmatched row")
} else {
    check(false, "parse plan with horizontal rule")
}

if failed > 0 {
    fputs("\(failed) check(s) failed\n", stderr)
    exit(1)
}

print("CoreProbe passed")
