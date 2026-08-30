import CursorBeaconCore
import Foundation

enum HookService {
    static func locateHooksDirectory() -> URL? {
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("hooks"),
           FileManager.default.fileExists(atPath: bundled.appendingPathComponent("publish.py").path) {
            return bundled
        }

        var dir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        for _ in 0..<8 {
            let publish = dir.appendingPathComponent("hooks/publish.py")
            if FileManager.default.fileExists(atPath: publish.path) {
                return dir.appendingPathComponent("hooks")
            }
            dir.deleteLastPathComponent()
        }

        if let executable = Bundle.main.executableURL {
            var cursor = executable.deletingLastPathComponent()
            for _ in 0..<8 {
                let publish = cursor.appendingPathComponent("hooks/publish.py")
                if FileManager.default.fileExists(atPath: publish.path) {
                    return cursor.appendingPathComponent("hooks")
                }
                cursor.deleteLastPathComponent()
            }
        }
        return nil
    }

    static func isInstalled() -> Bool {
        let url = BeaconPaths.userHooksJSON
        guard let data = try? Data(contentsOf: url) else {
            return false
        }
        return HookInstall.isInstalled(existingJSON: data)
    }

    static func install() throws {
        guard let hooksDir = locateHooksDirectory() else {
            throw HookServiceError.hooksMissing
        }
        try runInstaller(arguments: [
            "--install",
            "--publisher", hooksDir.appendingPathComponent("publish.py").path,
            "--dest", BeaconPaths.installedPublisher.path,
            "--hooks-json", BeaconPaths.userHooksJSON.path,
            "--command", HookInstall.defaultCommand,
        ])
    }

    static func uninstall() throws {
        let fallbackPublisher = locateHooksDirectory()?.appendingPathComponent("install.py")
        let installer = fallbackPublisher ?? BeaconPaths.installedPublisher
        _ = installer
        try runInstaller(arguments: [
            "--uninstall",
            "--dest", BeaconPaths.installedPublisher.path,
            "--hooks-json", BeaconPaths.userHooksJSON.path,
        ])
    }

    private static func runInstaller(arguments: [String]) throws {
        guard let hooksDir = locateHooksDirectory() else {
            throw HookServiceError.hooksMissing
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = [hooksDir.appendingPathComponent("install.py").path] + arguments
        let err = Pipe()
        process.standardError = err
        process.standardOutput = Pipe()
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            let message = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw HookServiceError.commandFailed(message)
        }
    }
}

enum HookServiceError: LocalizedError {
    case hooksMissing
    case commandFailed(String)

    var errorDescription: String? {
        switch self {
        case .hooksMissing:
            return "找不到 hooks/publish.py，请从仓库根目录运行或使用打包后的 App。"
        case .commandFailed(let message):
            return message.isEmpty ? "安装 hook 失败" : message
        }
    }
}
