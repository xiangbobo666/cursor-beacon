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
| `agent_thinking` | running | `afterAgentThought` |
| `plan_todo_active` | running | plan 文件有 `in_progress` |
| `ask_question` | needs_you | `preToolUse` + `AskQuestion` |
| `awaiting_plan_build` | needs_you | 推断：plan 新写完 + 最近 `stop=completed` + 无 `in_progress` |
| `turn_failed` | needs_you | `stop=error` 或 `postToolUseFailure` |
| `turn_aborted` | needs_you | `stop=aborted` |
| `turn_completed` | done | `stop=completed` 且没有更强的红/黄 |
| `plan_all_done` | done | 活动 plan 的 todo 全是 `completed` |
| `stale` | idle | 超过 `idle_after_seconds` 没有新事件 |

## 优先级

同会话、跨会话都用同一条规则。菜单栏圆点取所有会话里最高优先级；悬浮灯每个会话一行。

1. `needs_you`
2. `running`
3. `done`
4. `idle`

绿不能盖红。黄不能盖红。新的黄可以盖已经冷却的绿。

## 冷却

- `done` 保持 `done_hold_seconds`（建议 30）后 → `idle`
- `needs_you` **不自动变暗**，直到：你回到 Cursor 并出现新的 `prompt_submitted`，或你在菜单里「清除」
- `running` 若 `stale_running_seconds`（建议 180）没有任何 hook / plan 更新 → `idle`，避免 Cursor 崩溃后黄灯假死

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
