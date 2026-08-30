import AppKit
import CursorBeaconCore
import SwiftUI

struct MenuBarLabel: View {
    let snapshot: BeaconSnapshot

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            if snapshot.sessions.count > 1 {
                Text("\(snapshot.sessions.count)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
            } else if let plan = snapshot.plan, snapshot.light != .idle {
                Text(plan.fractionText)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
            }
        }
    }

    private var color: Color {
        switch snapshot.light {
        case .needsYou: return Color(red: 0.88, green: 0.19, blue: 0.19)
        case .running: return Color(red: 0.96, green: 0.62, blue: 0.04)
        case .done: return Color(red: 0.18, green: 0.62, blue: 0.27)
        case .idle: return Color.secondary.opacity(0.5)
        }
    }
}

struct MenuContent: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(model.snapshot.label)
                .font(.headline)
            if model.snapshot.sessions.count > 1 {
                ForEach(model.snapshot.sessions) { session in
                    Button("\(session.light.label) · \(session.displayTitle)") {
                        model.activate(session: session)
                    }
                }
            } else if let plan = model.snapshot.plan {
                Text("\(plan.name) · \(plan.fractionText)")
                if let current = plan.currentTodo {
                    Text(current).foregroundStyle(.secondary)
                }
            } else {
                Text("没有活动 Plan").foregroundStyle(.secondary)
            }
            if let message = model.statusMessage {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: 280, alignment: .leading)

        Divider()

        Button(model.hudVisible ? "隐藏悬浮灯" : "显示悬浮灯") {
            model.toggleHUD()
        }
        Button("回到 Cursor") {
            model.activateCursor()
        }
        Button("清除状态") {
            model.clearStatus()
        }

        Divider()

        Toggle("红灯系统通知", isOn: $model.notifyOnRed)
        Toggle("绿灯完成提示音", isOn: $model.soundOnGreen)

        Divider()

        if model.hooksInstalled {
            Button("卸载 Cursor Hooks") {
                model.uninstallHooks()
            }
        } else {
            Button("安装 Cursor Hooks") {
                model.installHooks()
            }
        }

        Divider()

        Button("退出 Cursor Beacon") {
            NSApplication.shared.terminate(nil)
        }
    }
}
