import Foundation

public struct StatusEngineConfig: Equatable, Sendable {
    public var doneHold: TimeInterval
    public var staleRunning: TimeInterval

    public init(doneHold: TimeInterval = 30, staleRunning: TimeInterval = 180) {
        self.doneHold = doneHold
        self.staleRunning = staleRunning
    }
}

public final class StatusEngine: @unchecked Sendable {
    private let config: StatusEngineConfig
    private let clock: () -> Date
    private var sessions: [String: SessionState] = [:]
    private var lastSessionID: String?
    private var dismissedPlans: [String: String] = [:]

    public init(config: StatusEngineConfig = StatusEngineConfig(), now: @escaping () -> Date = Date.init) {
        self.config = config
        self.clock = now
    }

    public var knownWorkspaceRoots: [String] {
        Array(Set(sessions.values.flatMap(\.workspaceRoots))).sorted()
    }

    public func apply(_ event: BeaconEvent) {
        let now = event.timestamp == .distantPast ? clock() : event.timestamp
        let id = sessionID(for: event)
        lastSessionID = id
        var session = sessions[id] ?? SessionState(id: id, conversationID: event.conversationID)
        session.apply(event, at: now)
        sessions[id] = session
    }

    public func apply(plan document: PlanDocument) {
        let now = clock()
        let targets = resolvePlanTargets(document)
        if targets.isEmpty, let fallback = lastSessionID, var session = sessions[fallback] {
            if sessionCanClaim(session, document: document, allowClockSlack: true) {
                session.apply(plan: document, at: now)
                sessions[fallback] = session
                return
            }
        }
        apply(plans: [document])
    }

    public func apply(plans documents: [PlanDocument]) {
        let now = clock()
        let ranked = documents.sorted { lhs, rhs in
            if lhs.progress.hasInProgress != rhs.progress.hasInProgress {
                return lhs.progress.hasInProgress
            }
            if lhs.progress.isAllComplete != rhs.progress.isAllComplete {
                return !lhs.progress.isAllComplete
            }
            return lhs.modifiedAt > rhs.modifiedAt
        }

        var chosen: [String: PlanDocument] = [:]
        var unmatchedIDs: Set<String> = []
        for document in ranked {
            guard document.progress.total > 0 else { continue }
            if isDismissed(document) {
                continue
            }
            let targets = resolvePlanTargets(document)
            if targets.isEmpty {
                let id = "plan:\(document.path)"
                if document.progress.isAllComplete {
                    // Leftover 6/6 must not invent a row. A plan already on the HUD
                    // may complete in place and flash plan_all_done once.
                    guard sessions[id] != nil else { continue }
                } else {
                    guard shouldSurfaceUnmatchedPlan(document) else { continue }
                }
                unmatchedIDs.insert(id)
                var session = sessions[id] ?? SessionState(id: id)
                session.apply(plan: document, at: now)
                sessions[id] = session
                continue
            }
            for id in targets {
                if let existing = chosen[id], plan(existing, isBetterThan: document) {
                    continue
                }
                chosen[id] = document
            }
        }

        for (id, document) in chosen {
            guard var session = sessions[id] else { continue }
            session.apply(plan: document, at: now)
            sessions[id] = session
        }

        let boundPaths = Set(chosen.values.map(\.path))
        for key in Array(sessions.keys) {
            if unmatchedIDs.contains(key) {
                if let path = sessions[key]?.plan?.path, boundPaths.contains(path) {
                    sessions.removeValue(forKey: key)
                }
                continue
            }
            if key.hasPrefix("plan:") {
                sessions.removeValue(forKey: key)
                continue
            }
            guard var session = sessions[key], session.plan != nil else { continue }
            if chosen[key] == nil {
                session.dropPlan(at: now)
                sessions[key] = session
            }
        }
    }

    public func tick(now supplied: Date? = nil) {
        let now = supplied ?? clock()
        for key in Array(sessions.keys) {
            guard var session = sessions[key] else { continue }
            session.tick(now: now, config: config)
            sessions[key] = session
        }
    }

    public func clear(dismissing documents: [PlanDocument] = []) {
        for session in sessions.values {
            if let plan = session.plan, plan.total > 0 {
                dismissedPlans[plan.path] = planToken(plan)
            }
        }
        for document in documents where document.progress.total > 0 {
            dismissedPlans[document.path] = planToken(document.progress)
        }
        sessions.removeAll()
        lastSessionID = nil
    }

    public func snapshot(at supplied: Date? = nil) -> BeaconSnapshot {
        let now = supplied ?? clock()
        let visible = sessions.values
            .filter { session in
                session.light != .idle
            }
            .sorted { lhs, rhs in
                let leftNeeds = lhs.light == .needsYou
                let rightNeeds = rhs.light == .needsYou
                if leftNeeds != rightNeeds {
                    return leftNeeds
                }
                if lhs.lastEventAt != rhs.lastEventAt {
                    return lhs.lastEventAt > rhs.lastEventAt
                }
                return lhs.light.rank > rhs.light.rank
            }

        let primary = visible.first
        let light = visible.map(\.light).max(by: { $0.rank < $1.rank }) ?? .idle
        return BeaconSnapshot(
            ts: ISO8601.string(from: now),
            light: light,
            reason: primary?.reason ?? "stale",
            label: aggregateLabel(light: light, count: visible.count),
            conversationID: primary?.conversationID,
            plan: primary?.plan,
            sessions: visible.map(\.snapshot)
        )
    }

    private func aggregateLabel(light: Light, count: Int) -> String {
        if count > 1 {
            return "\(light.label) · \(count) 个会话"
        }
        return light.label
    }

    private func sessionID(for event: BeaconEvent) -> String {
        if let id = event.conversationID, !id.isEmpty {
            return id
        }
        return lastSessionID ?? "local"
    }

    private func resolvePlanTargets(_ document: PlanDocument) -> [String] {
        var ids = workspaceMatchingSessionIDs(for: document)
        if ids.isEmpty {
            ids = contentMatchingSessionIDs(for: document)
        }
        guard let owner = pickPlanOwner(from: ids, document: document) else {
            return []
        }
        return [owner]
    }

    private func pickPlanOwner(from ids: [String], document: PlanDocument) -> String? {
        let candidates = ids.compactMap { sessions[$0] }
        guard !candidates.isEmpty else { return nil }

        if let sticky = candidates.first(where: { $0.plan?.path == document.path }) {
            if sticky.light == .done || sticky.light == .idle {
                let writers = candidates.filter { session in
                    session.id != sticky.id && sessionCanClaim(session, document: document, allowClockSlack: false)
                }
                let activeWriters = writers.filter { $0.light == .running || $0.light == .needsYou }
                let pool = activeWriters.isEmpty ? writers.filter { $0.light != .idle } : activeWriters
                if let other = pool.max(by: { $0.lastEventAt < $1.lastEventAt }) {
                    return other.id
                }
            }
            return sticky.id
        }

        let eligible = candidates.filter { sessionCanClaim($0, document: document, allowClockSlack: true) }
        guard !eligible.isEmpty else { return nil }
        let active = eligible.filter { $0.light == .running || $0.light == .needsYou }
        let pool = active.isEmpty ? eligible : active
        return pool.max { lhs, rhs in
            if lhs.light.rank != rhs.light.rank {
                return lhs.light.rank < rhs.light.rank
            }
            return lhs.lastEventAt < rhs.lastEventAt
        }?.id
    }

    /// Unmatched leftover files must not become fake HUD rows once we have
    /// seen a real Cursor session — including after that chat goes idle.
    /// "No live sessions" is not no-hook mode; otherwise Stage 2 · 5/6
    /// pops back the moment another task finishes. No-hook (zero hook
    /// sessions in the dict) still shows file-based progress.
    private func shouldSurfaceUnmatchedPlan(_ document: PlanDocument) -> Bool {
        let hookSessions = sessions.values.filter { session in
            !session.id.hasPrefix("plan:")
        }
        if hookSessions.isEmpty {
            return true
        }
        return hookSessions.contains { session in
            let started = session.startedAt == .distantPast ? session.lastEventAt : session.startedAt
            guard started != .distantPast else { return false }
            return document.modifiedAt >= started.addingTimeInterval(-2)
        }
    }

    /// A chat may take a plan it does not already own only if this turn could
    /// have written the file. Leftover markdown from a previous conversation
    /// must not follow a brand-new session in the same workspace.
    private func sessionCanClaim(_ session: SessionState, document: PlanDocument, allowClockSlack: Bool) -> Bool {
        if session.plan?.path == document.path {
            return true
        }
        if document.progress.isAllComplete {
            return false
        }
        let started = session.startedAt == .distantPast ? session.lastEventAt : session.startedAt
        guard started != .distantPast else {
            return true
        }
        let slack: TimeInterval = allowClockSlack ? 2 : 0
        return document.modifiedAt >= started.addingTimeInterval(-slack)
    }

    private func isDismissed(_ document: PlanDocument) -> Bool {
        guard let token = dismissedPlans[document.path] else { return false }
        if token != planToken(document.progress) {
            dismissedPlans.removeValue(forKey: document.path)
            return false
        }
        return true
    }

    private func planToken(_ plan: PlanProgress) -> String {
        "\(plan.completed)/\(plan.total)|\(plan.inProgressCount)|\(plan.currentTodo ?? "")"
    }

    private func plan(_ lhs: PlanDocument, isBetterThan rhs: PlanDocument) -> Bool {
        if lhs.progress.hasInProgress != rhs.progress.hasInProgress {
            return lhs.progress.hasInProgress
        }
        if lhs.progress.isAllComplete != rhs.progress.isAllComplete {
            return !lhs.progress.isAllComplete
        }
        return lhs.modifiedAt >= rhs.modifiedAt
    }

    private func workspaceMatchingSessionIDs(for document: PlanDocument) -> [String] {
        sessions.values.compactMap { session in
            session.workspaceRoots.contains { root in
                isUsableWorkspaceRoot(root) && document.path.hasPrefix(root)
            } ? session.id : nil
        }
    }

    private func contentMatchingSessionIDs(for document: PlanDocument) -> [String] {
        sessions.values.compactMap { session in
            guard let name = session.workspaceName, isUsableWorkspaceName(name) else {
                return nil
            }
            return planMentions(workspaceName: name, document: document) ? session.id : nil
        }
    }

    private func isUsableWorkspaceRoot(_ root: String) -> Bool {
        let url = URL(fileURLWithPath: root).standardizedFileURL
        let home = BeaconPaths.home.standardizedFileURL
        if url.path == home.path || url.path == "/" {
            return false
        }
        if url.path == home.appendingPathComponent(".cursor").path {
            return false
        }
        return isUsableWorkspaceName(url.lastPathComponent)
    }

    private func isUsableWorkspaceName(_ name: String) -> Bool {
        let blocked: Set<String> = [
            BeaconPaths.home.lastPathComponent.lowercased(),
            "users",
            "home",
            "desktop",
            "documents",
            "downloads",
        ]
        return !blocked.contains(name.lowercased())
    }

    private func planMentions(workspaceName: String, document: PlanDocument) -> Bool {
        let generic: Set<String> = ["workspace", "project", "source", "repo", "code"]
        if generic.contains(workspaceName.lowercased()) {
            return false
        }
        let haystack = document.searchText.lowercased()
        let folder = workspaceName.lowercased()
        if haystack.contains(folder) {
            return true
        }
        let parts = folder.split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
            .filter { $0.count > 2 && isUsableWorkspaceName($0) && !generic.contains($0) }
        return parts.count >= 2 && parts.allSatisfy { haystack.contains($0) }
    }
}

public enum BeaconEventCodec {
    private static let decoder = JSONDecoder()
    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    public static func decodeEvent(_ data: Data) throws -> BeaconEvent {
        try decoder.decode(BeaconEvent.self, from: data)
    }

    public static func decodeEvent(line: String) throws -> BeaconEvent {
        guard let data = line.data(using: .utf8) else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "invalid utf8"))
        }
        return try decodeEvent(data)
    }

    public static func encodeSnapshot(_ snapshot: BeaconSnapshot) throws -> Data {
        try encoder.encode(snapshot)
    }
}
