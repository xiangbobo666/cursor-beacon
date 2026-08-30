import XCTest
@testable import CursorBeaconCore

final class HookInstallTests: XCTestCase {
    func testMergesWithoutClobberingExistingHooks() throws {
        let existing = """
        {
          "version": 1,
          "hooks": {
            "stop": [
              { "command": "./hooks/someone-else.sh" }
            ]
          }
        }
        """.data(using: .utf8)

        let merged = try HookInstall.merge(
            existingJSON: existing,
            command: "./hooks/cursor-beacon-publish.py"
        )
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: merged) as? [String: Any])
        let hooks = try XCTUnwrap(root["hooks"] as? [String: Any])
        let stop = try XCTUnwrap(hooks["stop"] as? [[String: Any]])
        XCTAssertEqual(stop.count, 2)
        XCTAssertEqual(stop[0]["command"] as? String, "./hooks/someone-else.sh")
        XCTAssertTrue(HookInstall.isInstalled(existingJSON: merged))
    }

    func testUninstallRemovesOnlyBeacon() throws {
        let existing = """
        {
          "version": 1,
          "hooks": {
            "stop": [
              { "command": "./hooks/someone-else.sh" },
              { "command": "./hooks/cursor-beacon-publish.py" }
            ]
          }
        }
        """.data(using: .utf8)!

        let next = try HookInstall.uninstall(existingJSON: existing)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: next) as? [String: Any])
        let hooks = try XCTUnwrap(root["hooks"] as? [String: Any])
        let stop = try XCTUnwrap(hooks["stop"] as? [[String: Any]])
        XCTAssertEqual(stop.count, 1)
        XCTAssertEqual(stop[0]["command"] as? String, "./hooks/someone-else.sh")
        XCTAssertFalse(HookInstall.isInstalled(existingJSON: next))
    }

    func testReinstallDoesNotDuplicate() throws {
        let first = try HookInstall.merge(existingJSON: nil, command: "./hooks/cursor-beacon-publish.py")
        let second = try HookInstall.merge(existingJSON: first, command: "./hooks/cursor-beacon-publish.py")
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: second) as? [String: Any])
        let hooks = try XCTUnwrap(root["hooks"] as? [String: Any])
        let stop = try XCTUnwrap(hooks["stop"] as? [[String: Any]])
        XCTAssertEqual(stop.count, 1)
    }
}
