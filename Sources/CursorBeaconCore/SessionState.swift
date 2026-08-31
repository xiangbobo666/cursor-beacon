import Foundation

struct SessionState: Equatable, Sendable {
    var id: String
    var light: Light = .idle
    var reason: String = "stale"
    var conversationID: String?
    var workspaceRoots: [String] = []
    var plan: PlanProgress?
    var startedAt = Date.distantPast
    var lastEventAt = Date.distantPast
    var lastTransitionAt = Date.distantPast
    var lastStopCompleted = false
    var awaitingPlanBuild = false

    var workspaceName: String? {
        workspaceRoots.first.map { URL(fileURLWithPath: $0).lastPathComponent }
    }

    /// File-only HUD row (`plan:<path>`), not a Cursor conversation.
    private var isPlanOnly: Bool {
        conversationID == nil && id.hasPrefix("plan:")
    }

    mutating func apply(_ event: BeaconEvent, at now: Date) {
        if startedAt == .distantPast {
            startedAt = now
        }
        lastEventAt = now
        if let id = event.conversationID, !id.isEmpty {
            conversationID = id
        }
        if !event.workspaceRoots.isEmpty {
            workspaceRoots = event.workspaceRoots
        }

        switch event.resolvedHint {
        case .promptSubmitted:
            lastStopCompleted = false
            awaitingPlanBuild = false
            if plan?.isAllComplete == true {
                plan = nil
            }
            transition(to: .running, reason: "prompt_submitted", at: now, force: true)
        case .toolStarted:
            lastStopCompleted = false
            if light == .needsYou, BeaconEvent.isNeedsYou(event.toolName) || event.toolName == nil {
                break
            }
            transition(to: .running, reason: "tool_started", at: now, force: light == .needsYou)
        case .agentThinking:
            if lastStopCompleted {
                break
            }
            if light != .needsYou {
                transition(to: .running, reason: "agent_thinking", at: now)
            }
        case .askQuestion:
            transition(to: .needsYou, reason: "ask_question", at: now, force: true)
        case .turnFailed:
            transition(to: .needsYou, reason: "turn_failed", at: now, force: true)
        case .turnAborted:
            transition(to: .needsYou, reason: "turn_aborted", at: now, force: true)
        case .turnCompleted:
            lastStopCompleted = true
            applyTurnCompleted(at: now)
        case .sessionEnded:
            transition(to: .idle, reason: "session_ended", at: now, force: true)
        case .planChanged, .none:
            break
        }
    }

    mutating func apply(plan document: PlanDocument, at now: Date) {
        if startedAt == .distantPast {
            startedAt = now
        }
        let next = document.progress
        if plan == next {
            return
        }
        plan = next
        awaitingPlanBuild = document.isAwaitingBuild && lastStopCompleted

        if next.hasInProgress {
            if lastStopCompleted {
                return
            }
            if light != .needsYou {
                transition(to: .running, reason: "plan_todo_active", at: now)
            }
            lastEventAt = now
            return
        }

        if next.isAllComplete {
            if light == .needsYou, reason != "awaiting_plan_build" {
                return
            }
            transition(to: .done, reason: "plan_all_done", at: now, force: true)
            lastEventAt = now
            return
        }

        lastEventAt = now
        if awaitingPlanBuild, light != .running {
            transition(to: .needsYou, reason: "awaiting_plan_build", at: now)
        } else if isPlanOnly, document.isAwaitingBuild, light != .needsYou {
            transition(to: .running, reason: "plan_todo_active", at: now)
        }
    }

    mutating func dropPlan(at now: Date) {
        let wasPlanDriven = reason == "plan_todo_active"
        plan = nil
        awaitingPlanBuild = false
        guard wasPlanDriven else { return }
        if lastStopCompleted {
            transition(to: .done, reason: "turn_completed", at: now, force: true)
        } else if light == .running {
            transition(to: .idle, reason: "stale", at: now, force: true)
        }
    }

    mutating func tick(now: Date, config: StatusEngineConfig) {
        switch light {
        case .done:
            if now.timeIntervalSince(lastTransitionAt) >= config.doneHold {
                transition(to: .idle, reason: "stale", at: now, force: true)
            }
        case .running:
            if now.timeIntervalSince(lastEventAt) >= config.staleRunning {
                transition(to: .idle, reason: "stale", at: now, force: true)
            }
        case .needsYou, .idle:
            break
        }
    }

    var snapshot: SessionSnapshot {
        SessionSnapshot(
            id: id,
            light: light,
            reason: reason,
            label: light.label,
            conversationID: conversationID,
            workspaceName: workspaceName,
            plan: plan.flatMap { $0.total > 0 ? $0 : nil }
        )
    }

    private mutating func applyTurnCompleted(at now: Date) {
        if light == .needsYou, reason != "awaiting_plan_build" {
            return
        }
        if awaitingPlanBuild || plan.map(\.isAllComplete) == false && plan.map({ $0.total > 0 && $0.completed == 0 }) == true {
            awaitingPlanBuild = true
            transition(to: .needsYou, reason: "awaiting_plan_build", at: now, force: true)
            return
        }
        transition(to: .done, reason: "turn_completed", at: now, force: true)
    }

    private mutating func transition(to next: Light, reason nextReason: String, at now: Date, force: Bool = false) {
        if !force, next.rank < light.rank {
            return
        }
        light = next
        reason = nextReason
        lastTransitionAt = now
    }
}
