import CursorBeaconCore
import SwiftUI

struct HUDView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let snapshot = model.snapshot
        VStack(spacing: 0) {
            header
            if snapshot.sessions.isEmpty {
                SessionRowView(
                    title: snapshot.label,
                    subtitle: nil,
                    detail: "没有活动会话",
                    light: .idle,
                    onActivate: { model.activateCursor() }
                )
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            } else {
                VStack(spacing: 6) {
                    ForEach(snapshot.sessions) { session in
                        SessionRowView(
                            title: session.displayTitle,
                            subtitle: session.displaySubtitle,
                            detail: session.displayDetail,
                            light: session.light,
                            onActivate: { model.activate(session: session) }
                        )
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
        }
        .frame(minWidth: 280, maxWidth: 360)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        )
    }

    private var header: some View {
        HStack(spacing: 8) {
            WindowDragHandle()
                .frame(maxWidth: .infinity, minHeight: 22, maxHeight: 22)
                .help("按住这条横杠拖动窗口")
            Button {
                model.hudVisible = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.borderless)
            .help("隐藏悬浮灯")
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }
}

struct SessionRowView: View {
    let title: String
    let subtitle: String?
    let detail: String?
    let light: Light
    var onActivate: () -> Void

    var body: some View {
        Button(action: onActivate) {
            HStack(alignment: .top, spacing: 8) {
                TrafficLightsView(light: light)
                    .padding(.top, 3)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if let detail {
                        Text(detail)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .help("点击回到这个 Cursor 窗口")
    }
}

struct TrafficLightsView: View {
    let light: Light

    var body: some View {
        HStack(spacing: 4) {
            lamp(color: Color(red: 0.88, green: 0.19, blue: 0.19), on: light == .needsYou)
            lamp(color: Color(red: 0.96, green: 0.62, blue: 0.04), on: light == .running)
            lamp(color: Color(red: 0.18, green: 0.62, blue: 0.27), on: light == .done)
        }
        .help("红＝需要你介入　黄＝进行中　绿＝已完成")
    }

    private func lamp(color: Color, on: Bool) -> some View {
        Circle()
            .fill(color.opacity(on ? 1 : 0.22))
            .frame(width: 8, height: 8)
            .overlay(
                Circle().strokeBorder(Color.primary.opacity(0.2), lineWidth: 0.5)
            )
    }
}
