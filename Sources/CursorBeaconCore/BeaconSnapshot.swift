import Foundation

public enum Light: String, Codable, Sendable {
    case idle
    case running
    case done
    case needsYou = "needs_you"

    public var rank: Int {
        switch self {
        case .needsYou: return 3
        case .running: return 2
        case .done: return 1
        case .idle: return 0
        }
    }

    public var label: String {
        switch self {
        case .idle: return "空闲"
        case .running: return "进行中"
        case .done: return "已完成"
        case .needsYou: return "需要你介入"
        }
    }
}

public struct PlanProgress: Codable, Equatable, Sendable {
    public var path: String
    public var name: String
    public var completed: Int
    public var total: Int
    public var inProgressCount: Int
    public var currentTodo: String?

    public init(
        path: String,
        name: String,
        completed: Int,
        total: Int,
        inProgressCount: Int,
        currentTodo: String?
    ) {
        self.path = path
        self.name = name
        self.completed = completed
        self.total = total
        self.inProgressCount = inProgressCount
        self.currentTodo = currentTodo
    }

    enum CodingKeys: String, CodingKey {
        case path
        case name
        case completed
        case total
        case inProgressCount = "in_progress_count"
        case currentTodo = "current_todo"
    }

    public var hasInProgress: Bool {
        inProgressCount > 0
    }

    public var isAllComplete: Bool {
        total > 0 && completed == total
    }

    public var fractionText: String {
        "\(completed)/\(total)"
    }
}

public struct BeaconSnapshot: Codable, Equatable, Sendable {
    public var schema: String
    public var ts: String
    public var light: Light
    public var reason: String
    public var label: String
    public var conversationID: String?
    public var plan: PlanProgress?
    public var sessions: [SessionSnapshot]

    public init(
        schema: String = "cursor-beacon.snapshot.v1",
        ts: String,
        light: Light,
        reason: String,
        label: String,
        conversationID: String? = nil,
        plan: PlanProgress? = nil,
        sessions: [SessionSnapshot] = []
    ) {
        self.schema = schema
        self.ts = ts
        self.light = light
        self.reason = reason
        self.label = label
        self.conversationID = conversationID
        self.plan = plan
        self.sessions = sessions
    }

    enum CodingKeys: String, CodingKey {
        case schema
        case ts
        case light
        case reason
        case label
        case conversationID = "conversation_id"
        case plan
        case sessions
    }
}

public struct SessionSnapshot: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var light: Light
    public var reason: String
    public var label: String
    public var conversationID: String?
    public var workspaceName: String?
    public var plan: PlanProgress?

    public init(
        id: String,
        light: Light,
        reason: String,
        label: String,
        conversationID: String? = nil,
        workspaceName: String? = nil,
        plan: PlanProgress? = nil
    ) {
        self.id = id
        self.light = light
        self.reason = reason
        self.label = label
        self.conversationID = conversationID
        self.workspaceName = workspaceName
        self.plan = plan
    }

    enum CodingKeys: String, CodingKey {
        case id
        case light
        case reason
        case label
        case conversationID = "conversation_id"
        case workspaceName = "workspace_name"
        case plan
    }

    public var displayTitle: String {
        if let workspaceName, Self.isDisplayableWorkspaceName(workspaceName) {
            return workspaceName
        }
        if let plan {
            return plan.name
        }
        return label
    }

    public var displaySubtitle: String? {
        if let plan {
            if displayTitle == plan.name {
                return plan.fractionText
            }
            return "\(plan.name) · \(plan.fractionText)"
        }
        return label == displayTitle ? nil : label
    }

    public var displayDetail: String? {
        plan?.currentTodo
    }

    public static func isDisplayableWorkspaceName(_ name: String) -> Bool {
        let blocked: Set<String> = [
            BeaconPaths.home.lastPathComponent.lowercased(),
            "users",
            "home",
            "desktop",
            "documents",
            "downloads",
            "workspace",
            "project",
            "source",
            "repo",
            "code",
        ]
        return !blocked.contains(name.lowercased())
    }
}
