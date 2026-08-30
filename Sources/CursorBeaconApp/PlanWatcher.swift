import CursorBeaconCore
import Foundation

final class PlanWatcher {
    private var sources: [DispatchSourceFileSystemObject] = []
    private let queue = DispatchQueue(label: "app.cursorbeacon.plans")
    private let onPlans: ([PlanDocument]) -> Void
    private var extraRoots: [String] = []
    private var watchedPaths: Set<String> = []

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

    /// Directory kqueue misses in-place writes to `*.plan.md`. Call from the 1s tick.
    func poll() {
        queue.async { [weak self] in
            self?.emitScan(rewatchIfPathsChanged: true)
        }
    }

    func stop() {
        queue.sync {
            cancelWatches()
        }
    }

    private func rescanAndWatch() {
        emitScan(forceRewatch: true)
    }

    private func emitScan(rewatchIfPathsChanged: Bool = false, forceRewatch: Bool = false) {
        let documents = scan()
        let urls = planFileURLs()
        let paths = Set(urls.map(\.path))
        DispatchQueue.main.async { self.onPlans(documents) }
        if forceRewatch || (rewatchIfPathsChanged && paths != watchedPaths) {
            restartWatches(directories: watchedDirectories(), files: urls)
            watchedPaths = paths
        }
    }

    private func watchedDirectories() -> [URL] {
        var dirs = [BeaconPaths.userPlans]
        dirs.append(contentsOf: extraRoots.map(BeaconPaths.workspacePlans(root:)))
        return dirs.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func planFileURLs() -> [URL] {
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
        return urls
    }

    private func scan() -> [PlanDocument] {
        planFileURLs().compactMap(PlanParser.parseFile(at:))
    }

    private func restartWatches(directories: [URL], files: [URL]) {
        cancelWatches()
        for directory in directories {
            watch(url: directory, mask: [.write, .extend, .delete, .rename, .attrib])
        }
        for file in files {
            watch(url: file, mask: [.write, .extend, .delete, .rename, .attrib])
        }
    }

    private func watch(url: URL, mask: DispatchSource.FileSystemEvent) {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: mask,
            queue: queue
        )
        source.setEventHandler { [weak self] in
            self?.emitScan(forceRewatch: true)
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
        watchedPaths.removeAll()
    }
}
