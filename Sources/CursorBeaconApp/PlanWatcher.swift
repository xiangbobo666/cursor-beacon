import CursorBeaconCore
import Foundation

final class PlanWatcher {
    private var sources: [DispatchSourceFileSystemObject] = []
    private var descriptors: [Int32] = []
    private let queue = DispatchQueue(label: "app.cursorbeacon.plans")
    private let onPlans: ([PlanDocument]) -> Void
    private var extraRoots: [String] = []

    init(onPlans: @escaping ([PlanDocument]) -> Void) {
        self.onPlans = onPlans
    }

    func start(extraRoots: [String] = []) {
        queue.async { [weak self] in
            self?.extraRoots = extraRoots
            self?.rescanAndWatch()
        }
    }

    func updateRoots(_ roots: [String]) {
        queue.async { [weak self] in
            guard let self else { return }
            if self.extraRoots != roots {
                self.extraRoots = roots
                self.rescanAndWatch()
            }
        }
    }

    func stop() {
        queue.sync {
            cancelWatches()
        }
    }

    private func rescanAndWatch() {
        cancelWatches()
        let documents = scan()
        DispatchQueue.main.async { self.onPlans(documents) }
        for directory in watchedDirectories() {
            watch(directory: directory)
        }
    }

    private func watchedDirectories() -> [URL] {
        var dirs = [BeaconPaths.userPlans]
        dirs.append(contentsOf: extraRoots.map(BeaconPaths.workspacePlans(root:)))
        return dirs.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func scan() -> [PlanDocument] {
        var urls: [URL] = []
        let fm = FileManager.default
        for directory in [BeaconPaths.userPlans] + extraRoots.map(BeaconPaths.workspacePlans(root:)) {
            guard let found = try? fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            urls.append(contentsOf: found.filter { $0.path.hasSuffix(".plan.md") })
        }
        return urls.compactMap(PlanParser.parseFile(at:))
    }

    private func watch(directory: URL) {
        let fd = open(directory.path, O_EVTONLY)
        guard fd >= 0 else { return }
        descriptors.append(fd)
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .extend, .delete, .rename],
            queue: queue
        )
        source.setEventHandler { [weak self] in
            guard let self else { return }
            let documents = self.scan()
            DispatchQueue.main.async { self.onPlans(documents) }
        }
        source.setCancelHandler {
            close(fd)
        }
        sources.append(source)
        source.resume()
    }

    private func cancelWatches() {
        sources.forEach { $0.cancel() }
        sources.removeAll()
        descriptors.removeAll()
    }
}
