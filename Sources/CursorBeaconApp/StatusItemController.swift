import AppKit
import Combine
import CursorBeaconCore

@MainActor
final class StatusItemController: NSObject, NSMenuDelegate {
    private let model: AppModel
    private let item: NSStatusItem
    private var cancellable: AnyCancellable?

    init(model: AppModel) {
        self.model = model
        self.item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        item.isVisible = true
        item.button?.imagePosition = .imageLeading
        item.button?.imageHugsTitle = true
        item.button?.setAccessibilityTitle("Cursor Beacon")
        item.button?.toolTip = "Cursor Beacon"

        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu

        cancellable = model.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.refreshButton() }
            }
        refreshButton()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu(menu)
    }

    private func refreshButton() {
        item.isVisible = true
        let snapshot = model.snapshot
        let button = item.button
        button?.image = Self.makeIcon(light: snapshot.light)
        button?.image?.isTemplate = snapshot.light == .idle
        button?.appearsDisabled = false
        button?.title = badge(for: snapshot)
        button?.toolTip = tooltip(for: snapshot)
        item.length = NSStatusItem.variableLength
    }

    private func badge(for snapshot: BeaconSnapshot) -> String {
        if snapshot.sessions.count > 1 {
            return " \(snapshot.sessions.count)"
        }
        if let plan = snapshot.plan, snapshot.light != .idle {
            return " \(plan.fractionText)"
        }
        return ""
    }

    private func tooltip(for snapshot: BeaconSnapshot) -> String {
        if let plan = snapshot.plan, snapshot.light != .idle {
            return "Cursor Beacon · \(snapshot.label) · \(plan.name) \(plan.fractionText)"
        }
        return "Cursor Beacon · \(snapshot.label)"
    }

    private func rebuildMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        let snapshot = model.snapshot

        addDisabled(menu, snapshot.label)
        if snapshot.sessions.count > 1 {
            for session in snapshot.sessions {
                let item = NSMenuItem(
                    title: "\(session.light.label) · \(session.displayTitle)",
                    action: #selector(activateSession(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = session.id
                menu.addItem(item)
            }
        } else if let plan = snapshot.plan, snapshot.light != .idle {
            addDisabled(menu, "\(plan.name) · \(plan.fractionText)")
            if let current = plan.currentTodo {
                addDisabled(menu, current)
            }
        } else {
            addDisabled(menu, "没有活动 Plan")
        }
        if let message = model.statusMessage {
            addDisabled(menu, message)
        }

        menu.addItem(.separator())
        addAction(menu, model.hudVisible ? "隐藏悬浮灯" : "显示悬浮灯", #selector(toggleHUD))
        addAction(menu, "回到 Cursor", #selector(activateCursor))
        addAction(menu, "清除状态", #selector(clearStatus))

        menu.addItem(.separator())
        addToggle(menu, "红灯系统通知", model.notifyOnRed, #selector(toggleNotify))
        addToggle(menu, "绿灯完成提示音", model.soundOnGreen, #selector(toggleSound))

        menu.addItem(.separator())
        if model.hooksInstalled {
            addAction(menu, "卸载 Cursor Hooks", #selector(uninstallHooks))
        } else {
            addAction(menu, "安装 Cursor Hooks", #selector(installHooks))
        }

        menu.addItem(.separator())
        addAction(menu, "退出 Cursor Beacon", #selector(quit))
    }

    private func addDisabled(_ menu: NSMenu, _ title: String) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
    }

    private func addAction(_ menu: NSMenu, _ title: String, _ selector: Selector) {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
    }

    private func addToggle(_ menu: NSMenu, _ title: String, _ on: Bool, _ selector: Selector) {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        item.target = self
        item.state = on ? .on : .off
        menu.addItem(item)
    }

    @objc private func toggleHUD() { model.toggleHUD() }
    @objc private func activateCursor() { model.activateCursor() }
    @objc private func clearStatus() { model.clearStatus() }
    @objc private func toggleNotify() { model.notifyOnRed.toggle() }
    @objc private func toggleSound() { model.soundOnGreen.toggle() }
    @objc private func installHooks() { model.installHooks() }
    @objc private func uninstallHooks() { model.uninstallHooks() }
    @objc private func quit() { NSApplication.shared.terminate(nil) }

    @objc private func activateSession(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let session = model.snapshot.sessions.first(where: { $0.id == id }) else {
            model.activateCursor()
            return
        }
        model.activate(session: session)
    }

    private static func makeIcon(light: Light) -> NSImage {
        let size: CGFloat = 18
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let inset = rect.insetBy(dx: 3.5, dy: 3.5)
            let fill: NSColor
            switch light {
            case .needsYou: fill = NSColor(calibratedRed: 0.90, green: 0.20, blue: 0.20, alpha: 1)
            case .running: fill = NSColor(calibratedRed: 0.98, green: 0.66, blue: 0.08, alpha: 1)
            case .done: fill = NSColor(calibratedRed: 0.20, green: 0.70, blue: 0.30, alpha: 1)
            case .idle: fill = NSColor.labelColor
            }
            fill.setFill()
            NSBezierPath(ovalIn: inset).fill()
            if light != .idle {
                NSColor.black.withAlphaComponent(0.35).setStroke()
                let ring = NSBezierPath(ovalIn: inset.insetBy(dx: 0.4, dy: 0.4))
                ring.lineWidth = 1
                ring.stroke()
            }
            return true
        }
        image.isTemplate = light == .idle
        return image
    }
}
