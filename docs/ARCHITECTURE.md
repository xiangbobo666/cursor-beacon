# 架构草案

第一版已按此切分落地。Core 在 `Sources/CursorBeaconCore`，App 在 `Sources/CursorBeaconApp`，hook 在 `hooks/`。

## 模块

```text
┌─────────────────────────────────────────────┐
│ Cursor IDE                                  │
│  ~/.cursor/hooks.json  →  hooks/publish.py  │
│  ~/.cursor/plans/*.plan.md                  │
│  <workspace>/.cursor/plans/*.plan.md        │
└───────────────┬───────────────┬─────────────┘
                │ events        │ file events
                ▼               ▼
        ~/.cursor-beacon/inbox   FSEvents
                │               │
                └───────┬───────┘
                        ▼
              CursorBeacon.app
              ├── InboxReader
              ├── PlanWatcher
              ├── StatusEngine     ← 纯逻辑，可单测
              ├── HUDWindow
              └── Notifier
```

三层，禁止 UI 直接读 hook JSON：

| 层 | 目录（拟定） | 职责 |
| --- | --- | --- |
| Publisher | `hooks/` | 读 stdin，写一条 event，立刻退出 |
| Engine | `Sources/CursorBeaconCore/` | 归并、冷却、plan 解析 |
| App | `Sources/CursorBeaconApp/` | 窗、菜单、通知、安装器 |

## 进程边界

- **Hook 进程**：Cursor 每事件拉起一次。必须短、无网络、失败放行。建议 Python 3 标准库，或极小的 Swift 可执行文件。超时目标 < 200 ms。
- **App 进程**：常驻。inbox 用 DispatchSource 盯文件。plan 文件除了盯目录，还要 **每秒扫一遍** `*.plan.md`：macOS 对目录 fd 的 kqueue 在 Cursor 就地改 frontmatter 时经常不响，这是进度「做完了窗不更新」的主因之一。这不是忙等，和 1 秒 tick 共用。
- **传输**：v1 用 `~/.cursor-beacon/inbox.jsonl` 追加写入 + `current.json` 快照。以后若觉得延迟或锁竞争再换 Unix socket。先选文件，调试和测试都简单。

`~/.cursor-beacon/` 属于用户本机状态，**不要**放进这个 git 仓库。

## Plan 解析

Cursor 的 plan 文件长这样（真实格式，2026-08 已确认）：

```markdown
---
name: Stage 2 Controller
overview: ...
todos:
  - id: tests
    content: 单测护栏；集成测 pick-lift
    status: in_progress
  - id: visual-gate
    content: 开可交互窗口演示
    status: pending
isProject: false
---
```

解析器只吃 frontmatter。正文 markdown 不参与状态。`status` 只认 `pending` | `in_progress` | `completed`，其余当 `pending` 并打日志。

监视路径：

1. `~/.cursor/plans/*.plan.md`
2. 每个已打开 workspace 的 `.cursor/plans/*.plan.md`（workspace 列表来自最近 hook 的 `workspace_roots`）

「活动 plan」= 能匹配到某会话工作区（路径前缀或计划正文提到工作区名）且 todos 未全部 completed 的文件。**同一文件只挂一个 conversation**：同项目两个 session 只允许一行带进度。新 session 不能因为同仓库就继承上一份计划；只有该聊天开始之后文件被写过，才允许认领。匹配不上的全局 plan（`~/.cursor/plans/`）仅在从未见过 hook 会话时单独成行（不装 hook 仍能看见进度）；只要见过聊天（含已 idle），过期的 `in_progress` 不得再造假行，别的任务结束后也不能抬回来。全部 completed 的 plan 只用来触发一次 `plan_all_done`，且不得贴到从未执行过它的会话。未选中的会话必须摘掉旧 plan。

## Hook 安装

安装器是 App 或 `scripts/install-hooks.py` 的同一套逻辑：

1. 读 `~/.cursor/hooks.json`；没有就按 Cursor schema `version: 1` 新建
2. 在需要的事件数组里追加 Beacon 条目，用稳定标记识别：`"command"` 指向我们的 publisher，或带 `"cursor-beacon"` 注释字段（若 Cursor 丢未知字段，就靠 command 路径识别）
3. 不删除、不改写别人的 command
4. 卸载按 command 路径精确删除

v1 订阅的事件（宁多勿少，publisher 自己过滤）：

- `beforeSubmitPrompt`
- `preToolUse`
- `postToolUseFailure`
- `afterAgentThought`（可关，减噪音）
- `stop`
- `sessionEnd`

不订阅 `afterAgentResponse` 的全文，避免把对话写进磁盘。

## 为什么用 Swift，不用 Electron

悬浮窗要：全部 Space、无 Dock、始终置顶、拖拽、菜单栏、功耗低。SwiftUI + `NSPanel` 是 macOS 上最稳的路。Electron 能做，但体积和「又一个菜单栏 Chromium」不适合这个产品。

Core 逻辑（状态机、YAML frontmatter、hook 合并）尽量不碰 AppKit，方便单测。若 Swift 解析 YAML 嫌重，plan 解析可以用一小段 Python 测同份 fixture，再在 Swift 复刻；以 `protocol/` 和 `fixtures/` 为共同契约。

## 测试金字塔

```text
hooks/tests          publisher 不丢字段、失败放行
Core 单测            StatusEngine、plan 解析、冷却
安装器单测           合并 / 卸载 hooks.json
手动验收             docs/REQUIREMENTS.md §9
```

没有「必须开着 Cursor 才能 CI」。GitHub Actions：`macos-latest` 编 App + 跑测试。

## 版本与兼容

- 事件：`cursor-beacon.event.v1`，多字段忽略
- 快照：`cursor-beacon.snapshot.v1`
- Cursor 升级后 hook 字段改名：publisher 做适配，Engine 只认我们的信封

## 安全

- Publisher 不读源码、不读 `.env`
- Inbox 权限 `0700`
- App 不申请辅助功能 / 屏幕录制（v1）
- 点击「回到 Cursor」只用 `NSRunningApplication.activate`
