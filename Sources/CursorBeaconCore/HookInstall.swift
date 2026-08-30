import Foundation

public enum HookInstall {
    public static let publisherFileName = "cursor-beacon-publish.py"
    public static let commandToken = "cursor-beacon-publish.py"

    public static let defaultCommand = "/usr/bin/python3 ./hooks/cursor-beacon-publish.py"

    public static let subscribedEvents = [
        "beforeSubmitPrompt",
        "preToolUse",
        "postToolUseFailure",
        "afterAgentThought",
        "afterAgentResponse",
        "afterFileEdit",
        "afterShellExecution",
        "afterMCPExecution",
        "subagentStart",
        "stop",
        "sessionEnd",
    ]

    public static func merge(
        existingJSON: Data?,
        command: String
    ) throws -> Data {
        let root = try readRoot(existingJSON)
        var hooks = (root["hooks"] as? [String: Any]) ?? [:]

        for event in subscribedEvents {
            var entries = normalizedEntries(hooks[event])
            entries.removeAll { isBeacon($0) }
            entries.append(["command": command])
            hooks[event] = entries
        }

        var next = root
        next["version"] = root["version"] ?? 1
        next["hooks"] = hooks
        return try prettyJSON(next)
    }

    public static func uninstall(existingJSON: Data) throws -> Data {
        let root = try readRoot(existingJSON)
        var hooks = (root["hooks"] as? [String: Any]) ?? [:]

        for key in Array(hooks.keys) {
            let remaining = normalizedEntries(hooks[key]).filter { !isBeacon($0) }
            if remaining.isEmpty {
                hooks.removeValue(forKey: key)
            } else {
                hooks[key] = remaining
            }
        }

        var next = root
        next["hooks"] = hooks
        return try prettyJSON(next)
    }

    public static func isInstalled(existingJSON: Data?) -> Bool {
        guard let existingJSON, let root = try? readRoot(existingJSON) else {
            return false
        }
        let hooks = (root["hooks"] as? [String: Any]) ?? [:]
        return hooks.values.contains { entry in
            normalizedEntries(entry).contains(where: isBeacon)
        }
    }

    public static func isBeacon(_ entry: [String: Any]) -> Bool {
        guard let command = entry["command"] as? String else {
            return false
        }
        return command.contains(commandToken)
    }

    private static func readRoot(_ data: Data?) throws -> [String: Any] {
        guard let data, !data.isEmpty else {
            return ["version": 1, "hooks": [String: Any]()]
        }
        let object = try JSONSerialization.jsonObject(with: data)
        guard let root = object as? [String: Any] else {
            throw HookInstallError.invalidJSON
        }
        return root
    }

    private static func normalizedEntries(_ value: Any?) -> [[String: Any]] {
        if let entries = value as? [[String: Any]] {
            return entries
        }
        if let entry = value as? [String: Any] {
            return [entry]
        }
        return []
    }

    private static func prettyJSON(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    }
}

public enum HookInstallError: Error {
    case invalidJSON
}
