import Foundation

public enum EventSource: String, Codable, Sendable {
    case hook
    case plan
}

public enum StopStatus: String, Codable, Sendable {
    case completed
    case aborted
    case error
}

public enum EventHint: String, Codable, Sendable {
    case promptSubmitted = "prompt_submitted"
    case toolStarted = "tool_started"
    case agentThinking = "agent_thinking"
    case askQuestion = "ask_question"
    case turnCompleted = "turn_completed"
    case turnFailed = "turn_failed"
    case turnAborted = "turn_aborted"
    case sessionEnded = "session_ended"
    case planChanged = "plan_changed"
}

public struct BeaconEvent: Codable, Equatable, Sendable {
    public var schema: String
    public var ts: String
    public var source: EventSource
    public var conversationID: String?
    public var generationID: String?
    public var workspaceRoots: [String]
    public var hookEvent: String?
    public var toolName: String?
    public var stopStatus: StopStatus?
    public var hint: EventHint?
    public var planPath: String?

    public init(
        schema: String = "cursor-beacon.event.v1",
        ts: String,
        source: EventSource,
        conversationID: String? = nil,
        generationID: String? = nil,
        workspaceRoots: [String] = [],
        hookEvent: String? = nil,
        toolName: String? = nil,
        stopStatus: StopStatus? = nil,
        hint: EventHint? = nil,
        planPath: String? = nil
    ) {
        self.schema = schema
        self.ts = ts
        self.source = source
        self.conversationID = conversationID
        self.generationID = generationID
        self.workspaceRoots = workspaceRoots
        self.hookEvent = hookEvent
        self.toolName = toolName
        self.stopStatus = stopStatus
        self.hint = hint
        self.planPath = planPath
    }

    enum CodingKeys: String, CodingKey {
        case schema
        case ts
        case source
        case conversationID = "conversation_id"
        case generationID = "generation_id"
        case workspaceRoots = "workspace_roots"
        case hookEvent = "hook_event"
        case toolName = "tool_name"
        case stopStatus = "stop_status"
        case hint
        case planPath = "plan_path"
    }

    public var timestamp: Date {
        ISO8601.parse(ts) ?? Date.distantPast
    }

    public var resolvedHint: EventHint? {
        if let hint {
            return hint
        }
        return Self.inferHint(hookEvent: hookEvent, toolName: toolName, stopStatus: stopStatus)
    }

    public static func inferHint(
        hookEvent: String?,
        toolName: String?,
        stopStatus: StopStatus?
    ) -> EventHint? {
        switch hookEvent {
        case "beforeSubmitPrompt", "before_submit_prompt":
            return .promptSubmitted
        case "afterAgentThought", "after_agent_thought":
            return .agentThinking
        case "sessionEnd", "session_end":
            return .sessionEnded
        case "preToolUse", "pre_tool_use":
            return isNeedsYou(toolName) ? .askQuestion : .toolStarted
        case "afterAgentResponse", "after_agent_response":
            return .turnCompleted
        case "afterFileEdit", "after_file_edit",
             "afterShellExecution", "afterMCPExecution",
             "subagentStart",
             "beforeShellExecution", "beforeMCPExecution":
            return .toolStarted
        case "postToolUseFailure", "post_tool_use_failure":
            return .turnFailed
        case "stop":
            switch stopStatus {
            case .error: return .turnFailed
            case .aborted: return .turnAborted
            case .completed, .none: return .turnCompleted
            }
        default:
            return nil
        }
    }

    public static func isNeedsYou(_ toolName: String?) -> Bool {
        guard let toolName else { return false }
        let key = toolName.replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "_", with: "")
            .lowercased()
        return key == "askquestion" || key == "switchmode"
    }
}
