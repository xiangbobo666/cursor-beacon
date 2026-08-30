import Foundation

public enum BeaconPaths {
    public static var home: URL {
        FileManager.default.homeDirectoryForCurrentUser
    }

    public static var beaconRoot: URL {
        home.appendingPathComponent(".cursor-beacon")
    }

    public static var inbox: URL {
        beaconRoot.appendingPathComponent("inbox.jsonl")
    }

    public static var snapshot: URL {
        beaconRoot.appendingPathComponent("current.json")
    }

    public static var userPlans: URL {
        home.appendingPathComponent(".cursor/plans")
    }

    public static var userHooksJSON: URL {
        home.appendingPathComponent(".cursor/hooks.json")
    }

    public static var installedPublisher: URL {
        home.appendingPathComponent(".cursor/hooks/cursor-beacon-publish.py")
    }

    @discardableResult
    public static func ensureBeaconRoot() throws -> URL {
        let root = beaconRoot
        try FileManager.default.createDirectory(
            at: root,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        return root
    }

    public static func workspacePlans(root: String) -> URL {
        URL(fileURLWithPath: root).appendingPathComponent(".cursor/plans")
    }
}
