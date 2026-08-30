import AppKit
import SwiftUI

@MainActor
final class HUDController: NSObject, NSWindowDelegate {
    private let panel: NSPanel
    private unowned let model: AppModel

    init(model: AppModel) {
        self.model = model
        let host = NSHostingController(rootView: HUDView(model: model))
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 90),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.panel = panel
        super.init()

        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isMovableByWindowBackground = true
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.contentViewController = host
        panel.delegate = self
        host.view.wantsLayer = true
        host.view.layer?.backgroundColor = NSColor.clear.cgColor

        if let origin = SettingsStore.hudOrigin, isOriginOnScreen(origin) {
            panel.setFrameOrigin(origin)
        } else {
            placeDefault()
        }
    }

    func setVisible(_ visible: Bool) {
        if visible {
            panel.orderFrontRegardless()
        } else {
            panel.orderOut(nil)
        }
    }

    func refresh() {
        guard let view = panel.contentViewController?.view else { return }
        view.layoutSubtreeIfNeeded()
        let size = view.fittingSize
        var frame = panel.frame
        let next = NSSize(width: max(size.width, 280), height: max(size.height, 64))
        if abs(frame.size.width - next.width) > 2 || abs(frame.size.height - next.height) > 2 {
            frame.size = next
            panel.setFrame(frame, display: true)
        }
    }

    func windowDidMove(_ notification: Notification) {
        SettingsStore.hudOrigin = panel.frame.origin
    }

    private func placeDefault() {
        guard let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: visible.maxX - 360, y: visible.maxY - 120))
    }

    private func isOriginOnScreen(_ origin: CGPoint) -> Bool {
        NSScreen.screens.contains { screen in
            screen.visibleFrame.insetBy(dx: -40, dy: -40).contains(origin)
        }
    }
}
