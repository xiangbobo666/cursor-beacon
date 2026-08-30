import Foundation

public enum PlanTodoStatus: String, Equatable, Sendable {
    case pending
    case inProgress = "in_progress"
    case completed

    public static func parse(_ raw: String) -> PlanTodoStatus {
        PlanTodoStatus(rawValue: raw.trimmingCharacters(in: .whitespacesAndNewlines)) ?? .pending
    }
}

public struct PlanTodo: Equatable, Sendable {
    public var id: String
    public var content: String
    public var status: PlanTodoStatus

    public init(id: String, content: String, status: PlanTodoStatus) {
        self.id = id
        self.content = content
        self.status = status
    }
}

public struct PlanDocument: Equatable, Sendable {
    public var path: String
    public var name: String
    public var overview: String
    public var searchText: String
    public var todos: [PlanTodo]
    public var modifiedAt: Date

    public init(
        path: String,
        name: String,
        todos: [PlanTodo],
        modifiedAt: Date,
        overview: String = "",
        searchText: String = ""
    ) {
        self.path = path
        self.name = name
        self.overview = overview
        self.searchText = searchText
        self.todos = todos
        self.modifiedAt = modifiedAt
    }

    public var progress: PlanProgress {
        let completed = todos.filter { $0.status == .completed }.count
        let inProgressCount = todos.filter { $0.status == .inProgress }.count
        let current = todos.first(where: { $0.status == .inProgress })?.content
            ?? todos.first(where: { $0.status == .pending })?.content
        return PlanProgress(
            path: path,
            name: name,
            completed: completed,
            total: todos.count,
            inProgressCount: inProgressCount,
            currentTodo: todos.isEmpty ? nil : current
        )
    }

    public var isAwaitingBuild: Bool {
        !todos.isEmpty && todos.allSatisfy { $0.status == .pending }
    }
}

public enum PlanParser {
    public static func parse(markdown: String, path: String, modifiedAt: Date) -> PlanDocument? {
        guard let frontmatter = extractFrontmatter(markdown) else {
            return nil
        }

        let fallbackName = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        let name = parseScalar(named: "name", in: frontmatter) ?? fallbackName
        let overview = parseScalar(named: "overview", in: frontmatter) ?? ""
        let todos = parseTodos(in: frontmatter)
        let body = bodyExcerpt(markdown)
        let searchText = [name, overview, body, path].joined(separator: "\n")

        return PlanDocument(
            path: path,
            name: name,
            todos: todos,
            modifiedAt: modifiedAt,
            overview: overview,
            searchText: searchText
        )
    }

    public static func parseFile(at url: URL) -> PlanDocument? {
        guard let markdown = try? String(contentsOf: url, encoding: .utf8) else {
            return nil
        }
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))
            .flatMap(\.contentModificationDate) ?? Date()
        return parse(markdown: markdown, path: url.path, modifiedAt: modified)
    }

    static func extractFrontmatter(_ markdown: String) -> String? {
        let text = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        guard text.hasPrefix("---") else {
            return nil
        }
        let rest = text.dropFirst(3)
        guard let end = rest.range(of: "\n---") else {
            return nil
        }
        return String(rest[..<end.lowerBound])
    }

    private static func bodyExcerpt(_ markdown: String) -> String {
        let text = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        guard text.hasPrefix("---") else {
            return String(text.prefix(2000))
        }
        let rest = text.dropFirst(3)
        guard let end = rest.range(of: "\n---") else {
            return String(text.prefix(2000))
        }
        // Only skip the YAML fence. A later markdown `---` rule must not
        // drop the real body — that's how Stage 5 lost "genesis" and failed
        // to bind to Genesis+Harness.
        return String(rest[end.upperBound...].prefix(2000))
    }

    private static func parseScalar(named key: String, in frontmatter: String) -> String? {
        for line in frontmatter.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let prefix = "\(key):"
            guard trimmed.hasPrefix(prefix) else { continue }
            let value = trimmed.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
            return unquote(value)
        }
        return nil
    }

    private static func parseTodos(in frontmatter: String) -> [PlanTodo] {
        var todos: [PlanTodo] = []
        var currentID: String?
        var currentContent = ""
        var currentStatus = PlanTodoStatus.pending
        var inTodos = false

        func commit() {
            guard let id = currentID else { return }
            todos.append(PlanTodo(id: id, content: currentContent, status: currentStatus))
            currentID = nil
            currentContent = ""
            currentStatus = .pending
        }

        for rawLine in frontmatter.components(separatedBy: "\n") {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed == "todos:" {
                inTodos = true
                continue
            }
            if !inTodos {
                continue
            }
            if !rawLine.hasPrefix(" ") && !rawLine.hasPrefix("\t") && !trimmed.isEmpty && !trimmed.hasPrefix("-") {
                commit()
                break
            }
            if let id = matchListField(trimmed, key: "- id") ?? matchListField(trimmed, key: "-id") {
                commit()
                currentID = id
                continue
            }
            if currentID == nil {
                continue
            }
            if let content = matchListField(trimmed, key: "content") {
                currentContent = content
            } else if let status = matchListField(trimmed, key: "status") {
                currentStatus = PlanTodoStatus.parse(status)
            }
        }
        commit()
        return todos
    }

    private static func matchListField(_ line: String, key: String) -> String? {
        let prefix = "\(key):"
        guard line.hasPrefix(prefix) else { return nil }
        return unquote(line.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces))
    }

    private static func unquote(_ value: String) -> String {
        if (value.hasPrefix("\"") && value.hasSuffix("\"")) || (value.hasPrefix("'") && value.hasSuffix("'")) {
            return String(value.dropFirst().dropLast())
        }
        return value
    }
}

public enum PlanStore {
    public static func selectActive(from documents: [PlanDocument]) -> PlanDocument? {
        let withTodos = documents.filter { !$0.todos.isEmpty }
        let incomplete = withTodos.filter { !$0.progress.isAllComplete }
        if let newest = incomplete.max(by: { $0.modifiedAt < $1.modifiedAt }) {
            return newest
        }
        return withTodos.max(by: { $0.modifiedAt < $1.modifiedAt })
    }
}
