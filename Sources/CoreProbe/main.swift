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

let twin = StatusEngine()
twin.apply(event(.turnCompleted, stop: .completed, conversationID: "gen-old", workspace: "/tmp/Genesis+Harness"))
twin.apply(event(.promptSubmitted, conversationID: "gen-new", workspace: "/tmp/Genesis+Harness"))
twin.apply(plans: [globalPlan])
let twinPlanRows = twin.snapshot().sessions.filter { $0.plan?.name == "Stage 2 Controller" }
check(twinPlanRows.count == 1, "same project two sessions share one plan row")
check(twinPlanRows.first?.conversationID == "gen-new", "running session owns the plan")
check(twin.snapshot().sessions.first { $0.conversationID == "gen-old" }?.plan == nil, "finished twin session has no plan copy")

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

if failed > 0 {
    fputs("\(failed) check(s) failed\n", stderr)
    exit(1)
}

print("CoreProbe passed")
