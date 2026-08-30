import CursorBeaconCore
import Foundation

final class InboxReader {
    private var source: DispatchSourceFileSystemObject?
    private var directorySource: DispatchSourceFileSystemObject?
    private var offset: UInt64 = 0
    private var fileDescriptor: Int32 = -1
    private let queue = DispatchQueue(label: "app.cursorbeacon.inbox")
    private let onEvents: ([BeaconEvent]) -> Void

    init(onEvents: @escaping ([BeaconEvent]) -> Void) {
        self.onEvents = onEvents
    }

    func start(replaySince: Date) {
        queue.async { [weak self] in
            self?.openAndWatch(replaySince: replaySince)
        }
    }

    func stop() {
        queue.sync {
            source?.cancel()
            directorySource?.cancel()
            source = nil
            directorySource = nil
            if fileDescriptor >= 0 {
                close(fileDescriptor)
                fileDescriptor = -1
            }
        }
    }

    private func openAndWatch(replaySince: Date) {
        do {
            try BeaconPaths.ensureBeaconRoot()
            let inbox = BeaconPaths.inbox
            if !FileManager.default.fileExists(atPath: inbox.path) {
                FileManager.default.createFile(atPath: inbox.path, contents: Data())
            }
            replay(since: replaySince)
            watchFile()
            watchDirectory()
        } catch {
            return
        }
    }

    private func replay(since: Date) {
        guard let handle = try? FileHandle(forReadingFrom: BeaconPaths.inbox) else { return }
        defer { try? handle.close() }
        let data = handle.readDataToEndOfFile()
        offset = UInt64(data.count)
        let events = decodeLines(data).filter { $0.timestamp >= since }
        if !events.isEmpty {
            DispatchQueue.main.async { self.onEvents(events) }
        }
    }

    private func watchFile() {
        source?.cancel()
        if fileDescriptor >= 0 {
            close(fileDescriptor)
        }
        fileDescriptor = open(BeaconPaths.inbox.path, O_EVTONLY)
        guard fileDescriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fileDescriptor,
            eventMask: [.write, .extend, .delete, .rename],
            queue: queue
        )
        source.setEventHandler { [weak self] in
            self?.handleFileEvent()
        }
        source.setCancelHandler { [weak self] in
            if let fd = self?.fileDescriptor, fd >= 0 {
                close(fd)
                self?.fileDescriptor = -1
            }
        }
        self.source = source
        source.resume()
    }

    private func watchDirectory() {
        directorySource?.cancel()
        let fd = open(BeaconPaths.beaconRoot.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .extend],
            queue: queue
        )
        source.setEventHandler { [weak self] in
            if !FileManager.default.fileExists(atPath: BeaconPaths.inbox.path) {
                FileManager.default.createFile(atPath: BeaconPaths.inbox.path, contents: Data())
                self?.offset = 0
                self?.watchFile()
            }
        }
        source.setCancelHandler {
            close(fd)
        }
        directorySource = source
        source.resume()
    }

    private func handleFileEvent() {
        guard let handle = try? FileHandle(forReadingFrom: BeaconPaths.inbox) else { return }
        defer { try? handle.close() }
        let size = (try? FileManager.default.attributesOfItem(atPath: BeaconPaths.inbox.path)[.size] as? NSNumber)?.uint64Value ?? 0
        if size < offset {
            offset = 0
        }
        do {
            try handle.seek(toOffset: offset)
        } catch {
            return
        }
        let data = handle.readDataToEndOfFile()
        offset += UInt64(data.count)
        let events = decodeLines(data)
        if !events.isEmpty {
            DispatchQueue.main.async { self.onEvents(events) }
        }
    }

    private func decodeLines(_ data: Data) -> [BeaconEvent] {
        guard let text = String(data: data, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline).compactMap { line in
            try? BeaconEventCodec.decodeEvent(line: String(line))
        }
    }
}
