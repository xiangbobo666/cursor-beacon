# Cursor Beacon 产品需求

状态：草案偏冻结。灯色 / 形态 / 提醒 / 技术栈已在 [OPEN-QUESTIONS.md](OPEN-QUESTIONS.md) 拍板；其余仍按推荐默认。  
范围：macOS 上的 **Cursor 桌面版**（全屏 Plan / Agent）。不做 Windows / Linux，不做 Claude Code / Codex 兼容（v1）。

## 1. 问题

Cursor 全屏执行 Plan 或 Agent 时，切到浏览器、终端、另一个桌面就看不见进度。只能来回切窗口，问自己三件事：

1. 它还在跑吗？
2. 跑完了吗？
3. 是不是卡在等我？

「卡在等我」比「跑完了」更贵：Plan 要你点 Build、Agent 在问选择题、权限弹窗、报错停下。晚发现几分钟，整段任务就空转。

## 2. 目标用户与场景

你自己是第一用户，也是仓库的默认设计对象。

主场景：

- Cursor 全屏跑一个较长的 Plan
- 你切到另一个 Space / 另一个 App 做别的事
- 余光看悬浮灯，或听到一声提醒，再决定要不要切回来

次场景：

- 普通 Agent（非 Plan）长时间跑工具
- 多个 Cursor 窗口各跑一个任务（v1 可只聚合「当前最紧急的一盏灯」，多会话是增强项）

## 3. 成功标准

坐在另一个窗口里，**不打开 Cursor**，也能在 1 秒内判断：

| 问题 | 成功时你看到什么 |
| --- | --- |
| 还在跑吗？ | 黄灯，或灯旁有「进行中」 |
| 跑到哪了？ | Plan 名 + `已完成/总数`，最好还有当前 todo 标题 |
| 要我回去吗？ | 红灯；可选声音 / 系统通知 |
| 已经结束？ | 绿灯，停留几秒后可自动变暗 |

量化门槛（实现后验收）：

- 从 Cursor 发出可观察事件，到灯变色：**≤ 500 ms**（本机，不含模型思考本身）
- Agent 正常 `stop=completed` 或 `afterAgentResponse` 之后，灯必须在 **1 s** 内变绿，即使 plan 文件里还留着 `in_progress`
- Plan todo 从 `in_progress` 变成 `completed`，灯上的分数在 **1 s** 内更新（计划文件除目录监视外每秒轮询一次：macOS 对目录的 kqueue **看不到**文件内容的就地写入）
- 不装 hook 时：至少能显示 Plan 进度（读本地 plan 文件）；装了 hook 后才能可靠区分「进行中 / 已完成 / 要你介入」
- 不上网、不上传对话内容

## 4. 状态（你要的三态 + 一盏空灯）

对外只暴露四个灯态。内部可以更细，见 [STATUS-MODEL.md](STATUS-MODEL.md)。

| 灯 | 对你说的话 | 典型原因 |
| --- | --- | --- |
| 暗 / 灰 | 没事，没在跑 | Cursor 没开 Agent，或刚结束已冷却 |
| 黄 | 进行中 | 正在想、正在调工具、Plan 正在执行 todo |
| 绿 | 已完成 | 这一轮正常结束；或当前 Plan 的 todo 全是 `completed` |
| 红 | 需要你介入 | 在问你、等你确认 Plan / 权限、出错、被中止 |

**优先级（高覆盖低）**：红 > 黄 > 绿 > 暗。  
多会话时：有一盏红就整灯红；没有红但有黄就黄。

颜色语义按普通红绿灯，不按「红=工作中」那套终端工具习惯。若你更想反过来，在开放问题里改。

## 5. 功能范围

### 5.1 v1 必须有

**悬浮窗**

- 始终浮在其他窗口之上，跟到所有 Space
- 可拖、位置记住
- 默认不占 Dock（菜单栏常驻即可）
- 菜单栏图标用 `NSStatusItem`，**空闲时也必须看得见**（描边圆点 / template image）。禁止只画一颗半透明 8px 圆，深色菜单栏上会像没启动
- 紧凑：三色灯 + 一行状态字 + 可选 Plan 进度
- 点击灯：把 Cursor 拉到前台（能做到哪个窗口就做到哪个；做不到就只 activate Cursor）

**Plan 进度（一等功能，v1 必须有）**

不装 hook 也要能看见进度：Cursor 会把 Plan 写到本地 markdown，Beacon 只读监视。

- 读 `~/.cursor/plans/*.plan.md` 和仓库内 `.cursor/plans/*.plan.md`
- 解析 frontmatter 的 `todos[].status`：`pending` / `in_progress` / `completed`
- 悬浮灯上固定三行信息（有活动 Plan 时）：
  1. 灯色 + 状态字（进行中 / 已完成 / 需要你介入）
  2. Plan 名 + `已完成/总数`（例如 `Stage 2 Controller · 3/6`）
  3. 当前步骤：优先 `in_progress` 的 `content`；没有则显示下一则 `pending`
- 菜单栏摘要同一套数字：`黄 3/6` / `红 等你` / `绿 6/6`
- 多个 plan 同时未完成时：取最近改过（mtime）的那份
- 同一工作区多个 session：一份 plan 只出现在其中一行，其它行只显示该聊天自己的灯色
- 新开的 session 不得继承上一份 plan。磁盘上还留着的 `Stage 3 · 6/6` 只属于写过它的那个 conversation；这个聊天没有改该文件时，灯上不要出现那份进度
- 已有聊天在跑时，磁盘上留下的过期 `in_progress`（例如 Stage 2 卡在 `5/6`）不得再单独占一行。别的任务结束后变暗，也不能把这份旧进度抬回来。不装 hook、没有活动会话时，仍可读文件显示进度
- 全部 todo 变为 `completed`：灯转绿，数字停在 `6/6`，按冷却时间变暗
- 没有 Plan、或文件里没有 todos：不显示进度行，灯仍走 Agent 三态

**Agent 生命周期（依赖用户级 Hook）**

- `beforeSubmitPrompt` → 进入「进行中」
- `preToolUse` / `afterAgentThought` → 维持「进行中」，可记下最近工具名。本轮已经 `stop` 之后再来的 thought **不得**把灯打回黄
- `preToolUse` 且工具是 `AskQuestion` / `SwitchMode`（等你拍板）→ 「需要你介入」
- `afterAgentResponse` → 「已完成」（回复写完，不是又开始干活）
- `stop` 且 `status=completed` → 「已完成」。plan 里未勾完的 todo 仍显示分数，但灯走完成态
- `stop` 且 `status=error` 或 `aborted` → 「需要你介入」
- `postToolUseFailure` 且不是用户主动取消 → 倾向红灯

**提醒**

- 进入红灯：系统通知（可关）
- 进入绿灯：可选更轻的一声（可关）
- 黄灯不刷通知，避免工具调用把通知打爆

**安装**

- 一键把 publisher 写进 `~/.cursor/hooks.json`（用户级，对所有项目生效）
- 已有其他 hook 时：**合并，不覆盖**
- 一键卸载，只删 Beacon 自己的条目

**隐私**

- 默认本机。事件里只留状态、计划名、todo 标题、工具名、会话 id
- 不默认写入 prompt 全文、thinking 全文、文件内容
- 调试模式才可开「保留最近 N 条原始 hook JSON」，且不进 git、不上传

### 5.2 v1 明确不做

- Windows / Linux
- 监控 Claude Code、Codex、Gemini CLI
- 云同步、账号、遥测
- 从悬浮窗里替你点 Cursor 的「允许 / 拒绝 / Build」（权限 UI 没有官方 API）
- 解析 Cursor 私有 SQLite / protobuf 当主数据源（版本一升就碎）
- 改 Cursor 源码、注入、Accessibility 扒界面（脆弱且有审核风险）

### 5.3 以后再说

- 多会话：一盏灯一个点，点一下跳回对应聊天
- 菜单栏详细面板、历史时间线
- 刘海 / 摄像头凹槽 HUD
- 从灯上批准 shell（做不到官方 API 就永远不做）
- 主题、灯板横竖、极简圆点皮肤
- Homebrew / 签名 notarize 分发

## 6. 数据从哪来（必须诚实）

Cursor **没有**「当前 Agent 状态」官方查询接口。v1 只用三条公开、相对稳的路：

```text
Cursor 用户级 Hooks  ──事件──►  ~/.cursor-beacon/inbox
~/.cursor/plans/*.plan.md  ──监视──►  PlanStore
工作区 .cursor/plans/      ──监视──►  PlanStore
                                      │
                                      ▼
                                 StatusEngine
                                      │
                                      ▼
                              悬浮窗 / 通知
```

| 来源 | 能证明什么 | 不能证明什么 |
| --- | --- | --- |
| Hooks：`beforeSubmitPrompt`、`preToolUse`、`stop` 等 | 这一轮开始了、在干活、正常结束 / 出错 / 中止 | Plan 点 Build 之前「等你审计划」——若 Agent 已 `stop`，hook 不再响 |
| Plan markdown 的 `todos` | 做到第几步、哪一步 `in_progress` | Agent 是在想还是在等你；没有 todo 的纯聊天 |
| `AskQuestion` 的 `preToolUse` | Agent 正在向你提问 | Cursor 原生权限弹窗、Plan 顶部的 Build 按钮 |
| 系统通知 + 灯变红 | 叫你回来 | 不能替你在 Cursor 里点确认 |

因此「需要你介入」在 v1 是 **尽力而为**：

1. **强信号（做得到就做）**：`AskQuestion`、`stop=error/aborted`、`postToolUseFailure`
2. **推断信号（写进规则，允许漏）**：Plan 文件刚写完、todo 全是 `pending`、且最近一次 `stop=completed` → 很像「计划写好了，等你点 Build」
3. **做不到的**：Cursor 自带的命令允许框、模式切换确认，没有 hook 就看不见

文档和 README 必须写明第 3 点，避免用户以为红灯能覆盖所有弹窗。

## 7. 界面（v1）

默认形态：小横条或小竖灯，不挡内容。

```text
  ● ● ●     进行中
  红黄绿    Stage 2 Controller · 3/6
            写集成测试
```

- 只有一盏亮（或一盏亮、另外两盏暗）
- 有活动 Plan 时进度两行必现；没有 Plan 时只留灯 + 状态字
- 右键 / 菜单栏：显示/隐藏灯、开关键盘、卸载 hook、退出
- 不造渐变皮肤、不造桌面宠物；先把状态做准

## 8. 非功能

| 项 | 要求 |
| --- | --- |
| 平台 | macOS 13+，Apple Silicon 优先；Intel 能编过最好 |
| 资源 | 空闲 CPU 可忽略；内存目标 < 80 MB |
| 启动 | 登录可选自启 |
| 失败 | hook 挂了不能拖慢 Cursor（快速写盘 / 短超时，失败放行） |
| 兼容 | Cursor hook schema 变了：publisher 版本化，App 容忍未知字段 |
| 可测 | 状态机、plan 解析、hook 合并必须有单测，不依赖开着 Cursor |
| 许可 | MIT，方便以后推 GitHub |

## 9. 验收清单（实现阶段用）

- [ ] 不装 hook：改一份 `~/.cursor/plans/*.plan.md` 的 todo，灯上分数会变
- [ ] 装 hook 后：发一条 Agent 消息，灯变黄
- [ ] Agent 正常 `stop`：灯变绿
- [ ] Agent 正常 `stop` 时 plan 仍有 `in_progress`：灯仍变绿，分数可以暂时停在 `4/6`
- [ ] 刚结束的聊天排在悬浮灯最上面，不被另一个仓库过期的黄灯挡住
- [ ] 同一仓库新开聊天、没有改 plan 文件：灯上不得出现上一份计划的进度
- [ ] Agent 调用 `AskQuestion`：灯变红，且（若开启）有通知
- [ ] 已有 `~/.cursor/hooks.json` 时安装不删别人的 hook
- [ ] 卸载后 hooks.json 里不再有 Beacon
- [ ] 关 Cursor 后，黄灯不会永远亮着（超时回暗或回绿）
- [ ] 全屏 Safari 时灯仍可见
- [ ] 拖到第二块屏，重启 App 位置还在

## 10. 和「完整产品」的关系

「功能完整」在这个仓库里的意思是：

- **主路径完整**：灯 + 三态 + Plan 进度 + 安装/卸载 + 隐私默认
- **边界写清楚**：哪些介入信号是推断、哪些做不到
- **仓库可维护**：协议、状态机、文档、测试分层，而不是一个脚本糊在一起

不是第一周就做成 Agent Signal Bar 那种皮肤商店。先把 Cursor 这条垂直场景做对，再谈皮肤和多 Agent。
