# Agent 指南

本仓库是 **Cursor Beacon**：macOS 上给 Cursor 桌面版用的悬浮状态灯。第一版已经在实现中。

权威顺序：

1. `docs/REQUIREMENTS.md` — 做什么
2. `docs/STATUS-MODEL.md` — 灯怎么变
3. `Sources/CursorBeaconCore` — 状态机与 Plan 解析（无 AppKit）
4. `hooks/` — publisher / 安装器
5. `Sources/CursorBeaconApp` — 菜单栏、悬浮灯、通知

## 硬约束

- 只针对 Cursor IDE，不要擅自加 Claude Code / Codex
- 不要解析 `store.db` 或用 Accessibility 扒窗
- Hook 必须失败放行，不能卡住用户的 Agent
- 事件默认不写 prompt / thinking / 文件内容
- 安装 `~/.cursor/hooks.json` 必须合并，禁止整文件覆盖

## 改需求时

用户改口径（灯色、是否要通知、是否多会话）时：同步改 REQUIREMENTS、STATUS-MODEL、OPEN-QUESTIONS 和 StatusEngine，不要只改一处。
