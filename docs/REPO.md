# 仓库约定

目标：以后推 GitHub 时，别人能在一天内看懂、改状态机、不碰到 hook 安装器。

## 目录（文档阶段 + 实现后）

```text
cursor-beacon/
├── README.md                 # 中文（默认）
├── README.en.md              # English
├── LICENSE
├── CONTRIBUTING.md
├── AGENTS.md                 # 给以后在本仓库里干活的 Agent
├── docs/                     # 人读的决策，代码不能当唯一文档
│   ├── REQUIREMENTS.md       # 产品权威
│   ├── STATUS-MODEL.md
│   ├── ARCHITECTURE.md
│   ├── RESEARCH.md
│   ├── OPEN-QUESTIONS.md
│   └── REPO.md
├── protocol/                 # 跨语言契约
│   ├── event.schema.json
│   └── snapshot.schema.json
├── fixtures/                 # 真实脱敏的 plan / hook 样例
├── app/                      # Info.plist + AppIcon.png（build-app.sh 打成 .app）
├── scripts/build-app.sh      # 产出 dist/CursorBeacon.app 与 zip
```

`docs/`、`protocol/`、`fixtures/`、`hooks/`、`Sources/` 都已在第一版落地。改灯语先改文档和 `StatusEngine`。

## 文档规则

- 改用户能看见的行为：先改 `REQUIREMENTS.md` 或 `STATUS-MODEL.md`，再改代码
- 架构取舍写成短 ADR，追加到 `docs/adr/`（实现期再建），不要只留在聊天记录里
- 用户可见文档用中文；`protocol/*.json` 的字段名用英文

## 代码规则（实现期生效）

- StatusEngine 零 AppKit / 零网络
- Hook publisher 只用标准库，不 `pip install`
- 安装 hooks.json 必须有「已有第三方 hook」的测试夹具
- 不把 `~/.cursor/`、`~/.cursor-beacon/`、真实 transcript 提交进 git
- 不解析 Cursor 的 `store.db` 作为 v1 功能

## 提交信息

约定式，英文或中文均可，一种风格用到底：

- `docs: ...` 需求 / 架构
- `feat: ...` 用户可感知功能
- `fix: ...`
- `test: ...`
- `chore: ...`

## 发布

`./scripts/build-app.sh` 产出 `dist/CursorBeacon.app` 和 `dist/CursorBeacon-macos.zip`。`.app` 不进 git，zip 挂到 GitHub Release。签名、公证、Homebrew 仍是以后再说。
