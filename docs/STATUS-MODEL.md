# 状态模型

StatusEngine 是唯一决策点。Hook 和 Plan 文件只产事件，不直接改 UI。

## 对外四态

```text
idle        暗/灰     没有需要关心的任务
running     黄        进行中
done        绿        已完成
needs_you   红        需要你介入
```

## 对内原因（可进日志，默认不进灯面）

| reason | 默认映射 | 来源 |
| --- | --- | --- |
| `prompt_submitted` | running | `beforeSubmitPrompt` |
| `tool_started` | running | `preToolUse`（普通工具） |
| `agent_thinking` | running | `afterAgentThought`（本轮尚未 `stop`） |
| `plan_todo_active` | running | plan 有 `in_progress` **且本轮还没 stop**；无 conversation 的 plan 行全是 `pending` 时也用黄，避免 idle 被滤掉 |
| `ask_question` | needs_you | `preToolUse` + `AskQuestion` |
| `awaiting_plan_build` | needs_you | 推断：plan 新写完 + 最近 `stop=completed` + 无 `in_progress` |
| `turn_failed` | needs_you | `stop=error` 或 `postToolUseFailure` |
| `turn_aborted` | needs_you | `stop=aborted` |
| `turn_completed` | done | `stop=completed` 或 `afterAgentResponse`。灯色以这一轮结束为准，不因 plan 里残留的 `in_progress` 继续亮黄 |
| `plan_all_done` | done | 活动 plan 的 todo 全是 `completed`。**必须从黄降到绿**（force），不能因为 `running` 优先级更高而钉在黄灯上 |
| `stale` | idle | 超过 `idle_after_seconds` 没有新事件 |

Cursor 经常不及时把 todo 写成 `completed`（后一步已完成、前一步仍 `in_progress` 也很常见）。因此：

- **灯色跟 hook**：`stop=completed` / `afterAgentResponse` → 绿。残留的 `in_progress` 只影响进度数字，不能把已经结束的一轮钉在黄灯上。
- **进度跟 plan 文件**：`4/6` 和当前步骤标题仍读 markdown。文件没写完，数字可以暂时落后，但灯必须反映「这一轮停了」。
- **`afterAgentThought` 不能复活已 stop 的会话**。收尾阶段的 thought / response 事件不得把绿灯打回黄灯。
- **`afterAgentResponse` 不是进行中**：它发生在模型写完回复之后，按本轮结束处理。
- **`plan_all_done` 必须从黄降到绿**：todo 全部 `completed` 时强制切到 `done`。AskQuestion / 失败的红灯仍不冲掉。

## 优先级

菜单栏圆点仍取所有会话里最高灯色：红 > 黄 > 绿 > 暗。绿不能盖红，黄不能盖红。

悬浮灯每一行是一个会话，**排序与圆点不同**：

1. 先全部 `needs_you`
2. 其余按最近一次 hook / plan 更新时间倒序

这样刚做完变绿的当前聊天会排在上面，不会被另一个仓库里过期的黄灯（例如别人的 Plan 还停在 `in_progress`）挡住。

一份 plan **只绑一个会话**，而且跟的是 **conversation**，不是工作区。同一仓库新开一个聊天、没有改这份 plan 文件时，禁止把上一份 `Stage 3 · 6/6` 贴到新行上：

- 先按工作区路径 / 计划正文匹配候选会话
- 已挂着这份 plan 的会话优先留着（粘性）。它已经 `done`/`idle` 时，**不要**只因为另有一个还在跑就转交；只有新会话开始之后 plan 文件被写过（mtime ≥ 该会话首次 hook），才认为是这个新聊天在续写计划
- 没有粘性时：只有 plan 的 mtime 不早于该会话开始，才允许认领。磁盘上留下的旧文件不能认领
- 全部 `completed` 的 plan 不得认领到从未挂过它的会话。本会话新提交一条 prompt 时，摘掉已经勾完的进度，避免下一问还挂着上一份 `6/6`
- 否则在可认领的候选里挑灯色更紧急、再比最近 hook 时间的那一个
- 没选中的会话必须摘掉 plan，只保留自己的灯色
- `~/.cursor/plans/` 匹配不上任何会话时：字典里**一个 hook 会话都没有**（没装 hook）才单独占一行。只要见过聊天——哪怕已经 `idle`——磁盘上留下的旧 `in_progress`（例如 Stage 2 的 `visual-gate`）**不得**再造假行。别的任务跑完变暗之后，也不能把 `5/6` 抬回来。只有这份文件是某次会话开始之后才写的，才允许以计划名单独成行
- unmatched 只对**已经展示过的**那份文件，勾完触发一次 `plan_all_done` 绿灯；没上过 HUD 的 completed 文件仍不造行
- 无 conversation 的新鲜 plan 行：`pending` / `in_progress` 用黄（不要红，以免菜单栏盖过旁边真正在跑的会话）；`idle` 不占灯面

## 冷却

- `done` 保持 `done_hold_seconds`（建议 30）后 → `idle`
- `needs_you` **不自动变暗**，直到：你回到 Cursor 并出现新的 `prompt_submitted`，或你在菜单里「清除」
- `running` 若 `stale_running_seconds`（建议 180）没有任何 **hook** 更新 → `idle`，避免 Cursor 崩溃后黄灯假死。plan 文件轮询刷新不得重置这条超时。
- 菜单「清除状态」：立刻清空 HUD，并记住当前各 plan 的进度指纹。之后每秒扫盘时，**同一份没改过的计划不得再占一行**（这是「点了清除还停着 Stage 2 · 5/6」的原因）。todo 有变化才重新出现。
- `idle` 会话即使 plan 未勾完也不显示。没有 Agent 在跑的过期计划不占灯面。

## Plan 进度：必须显示，但不是第五盏灯

有活动 Plan 时，HUD **必须**同时显示灯色和进度，不能只亮灯。进度来自 plan 文件的 todos，不另发明第五种灯色：`3/6` 是黄灯上的数字，不是第四种颜色。

```text
plan_id
plan_name
todos_completed
todos_total
current_todo_id
current_todo_text
```

没有活动 plan（普通 Agent 聊天、todos 为空）时，整块进度隐藏，灯仍按 hook 三态工作。

## 事件信封（publisher → App）

权威 schema：[`protocol/event.schema.json`](../protocol/event.schema.json)。字段大意：

```json
{
  "schema": "cursor-beacon.event.v1",
  "ts": "2026-08-30T10:21:03.512Z",
  "source": "hook|plan",
  "conversation_id": "optional",
  "workspace_roots": [],
  "hook_event": "preToolUse",
  "tool_name": "AskQuestion",
  "stop_status": null,
  "hint": "ask_question"
}
```

App 重放事件应得到同一灯态。这是单测的契约。
