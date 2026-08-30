# 调研：为什么现成项目不够

日期：2026-08-30。结论服务本仓库的范围，不是对那些项目的评价。

## 1. 你的场景和它们的场景不是同一个

你要的是：**Cursor 桌面版全屏跑 Plan / Agent 时，在另一个 macOS 窗口里看见进度和「要不要回去」。**

GitHub 上能搜到的「AI 红绿灯」几乎都在解决：**多个终端里的 Claude Code / Codex 跑完没有。**

| 项目 | 形态 | 主要数据源 | 和 Cursor 桌面 Plan 的关系 |
| --- | --- | --- | --- |
| [Agent Signal Bar](https://github.com/guan-ops/Agent-Signal-Bar) | 菜单栏 + 桌面灯 | Codex 本地 session、可选 Claude hook | 不读 `~/.cursor/plans`，也不走 Cursor IDE hooks |
| [agent-signaller](https://github.com/Jasjah/agent-signaller) | 每会话一个点 | Claude / Codex 官方 hook，点一下跳终端 tab | 为终端会话设计；Cursor 全屏聊天不是 tty |
| [ClaudeGlance](https://github.com/MJYKIM99/ClaudeGlance) | 悬浮 HUD | Claude / Codex hook + Codex JSONL | 同上 |
| [claude-monitor](https://github.com/brb-dreaming/claude-monitor) | 悬浮面板 | Claude / Codex hook | README 写明 VS Code / Cursor **终端**不能跳转；不是 IDE Agent |

它们的灯语甚至和日常红绿灯相反（常见：红=工作中，绿=做完）。可以借鉴交互，**不能当 Cursor Plan 监控器来用。**

## 2. Cursor 实际能提供什么

官方没有「查询当前 Agent / Plan 状态」的 API。2026 年能用的公开面：

### 2.1 Hooks（官方，稳）

文档：[cursor.com/docs/hooks](https://cursor.com/docs/hooks)

和本产品相关的事件：

| 事件 | 对我们的用处 |
| --- | --- |
| `beforeSubmitPrompt` | 用户按了发送 → 进入进行中 |
| `preToolUse` | 每个工具前；`AskQuestion` 可映射「要你介入」 |
| `postToolUseFailure` | 失败 / 超时 / 权限拒绝 |
| `afterAgentThought` | 还在想（噪音较大） |
| `stop` | `completed` / `aborted` / `error` |
| `sessionEnd` | 聊天关了，避免状态假死 |

所有 hook 都带 `conversation_id`、`workspace_roots`，部分带 `transcript_path`。  
用户级配置：`~/.cursor/hooks.json`，对所有项目生效。这是 Beacon 该装的位置。

限制：

- hook 是「事件推送」，不是「现在是什么状态」的查询
- **没有**「Plan 等你点 Build」事件
- **没有**「Cursor 原生允许命令弹窗出现了」事件
- `stop=completed` 只表示这一轮模型停了，可能是做完，也可能是写完计划在等你

### 2.2 Plan 文件（官方产物，可监视）

Plan 默认写在 `~/.cursor/plans/*.plan.md`，也可「Save to workspace」到项目 `.cursor/plans/`。

Frontmatter 里有结构化 todo，例如：

```yaml
todos:
  - id: tests
    content: 单测护栏
    status: in_progress   # pending | in_progress | completed
```

这是 **Plan 进度的第一数据源**，不依赖 hook。Agent 改 todo 时 Cursor 会写回这个文件（本机已观察到真实文件使用该格式）。

限制：纯 Agent 聊天若不用 Plan / TodoWrite，这里是空的。

### 2.3 其他本地文件（v1 不用）

| 路径 | 内容 | 为何不当主源 |
| --- | --- | --- |
| `~/.cursor/projects/<id>/agent-transcripts/` | JSONL 对话 | 路径和格式随版本变；有全文，隐私差 |
| `~/.cursor/chats/**/store.db` | 聊天元数据 / blob | 私有、可能 protobuf，一升级就碎 |
| CLI `statusLine` | 仅 Cursor CLI | 你的场景是 IDE 全屏，不是 CLI |

以后若 hook 不够用，可以加只读 transcript 当增强，不进 v1。

## 3. 产品切口

Cursor Beacon 的差异化不是「更好看的灯」，而是：

1. **Cursor IDE 原生**（用户级 hooks），不是终端 Agent
2. **Plan todo 进度**作为一等公民
3. 灯语按日常习惯：红=叫你回来，黄=在跑，绿=跑完

先把这一条垂直场景做完整，再考虑要不要兼容 Claude Code。
