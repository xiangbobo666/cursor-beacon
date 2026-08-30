import Combine
import CursorBeaconCore
import Foundation

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var snapshot: BeaconSnapshot
    @Published var hudVisible: Bool {
        didSet {
            SettingsStore.hudVisible = hudVisible
            hudController?.setVisible(hudVisible)
        }
    }
    @Published var notifyOnRed: Bool {
        didSet { SettingsStore.notifyOnRed = notifyOnRed }
    }
    @Published var soundOnGreen: Bool {
        didSet { SettingsStore.soundOnGreen = soundOnGreen }
    }
    @Published private(set) var hooksInstalled: Bool
    @Published var statusMessage: String?

    private let engine = StatusEngine()
    private var inboxReader: InboxReader?
    private var planWatcher: PlanWatcher?
    private var timer: Timer?
    private var hudController: HUDController?
    private var lastLight: Light = .idle
    private var started = false
    private var latestPlans: [PlanDocument] = []

    init() {
        hudVisible = SettingsStore.hudVisible
        notifyOnRed = SettingsStore.notifyOnRed
        soundOnGreen = SettingsStore.soundOnGreen
        hooksInstalled = HookService.isInstalled()
        snapshot = BeaconSnapshot(
            ts: "",
            light: .idle,
            reason: "stale",
            label: Light.idle.label
        )
    }

    func start() {
        guard !started else { return }
        started = true
        Notifier.requestPermission()
        _ = try? BeaconPaths.ensureBeaconRoot()
        hooksInstalled = HookService.isInstalled()

        let hud = HUDController(model: self)
        hudController = hud
        hud.setVisible(hudVisible)

        inboxReader = InboxReader { [weak self] events in
            self?.handle(events: events)
        }
        inboxReader?.start(replaySince: Date().addingTimeInterval(-300))

        planWatcher = PlanWatcher { [weak self] documents in
            self?.handle(plans: documents)
        }
        planWatcher?.start()

        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
        publish()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        inboxReader?.stop()
        planWatcher?.stop()
        hudController?.setVisible(false)
    }

    func toggleHUD() {
        hudVisible.toggle()
    }

    func clearStatus() {
        engine.clear(dismissing: latestPlans)
        publish()
    }

    func installHooks() {
        do {
            try HookService.install()
            hooksInstalled = HookService.isInstalled()
            statusMessage = hooksInstalled ? "已安装用户级 Hooks" : "安装后未检测到条目"
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func uninstallHooks() {
        do {
            try HookService.uninstall()
            hooksInstalled = HookService.isInstalled()
            statusMessage = "已移除 Beacon Hooks"
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func activateCursor() {
        _ = CursorActivator.activate()
    }

    func activate(session: SessionSnapshot) {
        _ = CursorActivator.activate(workspaceHint: session.workspaceName)
    }

    private func handle(events: [BeaconEvent]) {
        for event in events {
            engine.apply(event)
        }
        if !latestPlans.isEmpty {
            engine.apply(plans: latestPlans)
        }
        if !engine.knownWorkspaceRoots.isEmpty {
            planWatcher?.updateRoots(engine.knownWorkspaceRoots)
        }
        publish()
    }

    private func handle(plans: [PlanDocument]) {
        latestPlans = plans
        engine.apply(plans: plans)
        publish()
    }

    private func tick() {
        planWatcher?.poll()
        engine.tick()
        if !latestPlans.isEmpty {
            engine.apply(plans: latestPlans)
        }
        publish()
    }

    private func publish() {
        let next = engine.snapshot()
        if next.light != lastLight {
            Notifier.lightChanged(from: lastLight, to: next.light, snapshot: next)
            lastLight = next.light
        }
        snapshot = next
        hudController?.refresh()
        if let data = try? BeaconEventCodec.encodeSnapshot(next) {
            try? data.write(to: BeaconPaths.snapshot, options: .atomic)
        }
    }
}
