# Cursor Beacon

**中文** | [English](README.en.md)

离开全屏 Cursor 也能看见任务状态的 macOS 悬浮信标。

- **黄灯**：进行中
- **绿灯**：已完成
- **红灯**：需要你介入（提问、等确认、报错、被打断）
- **Plan 进度**（有计划时必显示）：`Stage 2 Controller · 3/6` + 当前这一步标题

进度读 `~/.cursor/plans/*.plan.md`，不依赖 hook。hook 负责灯色。

## 要求

- macOS 13+
- Xcode Command Line Tools（`swift`）
- Python 3（系统自带即可）

## 安装（macOS App）

macOS 13+。从 [Releases](https://github.com/xiangbobo666/cursor-beacon/releases) 下载 `CursorBeacon-macos.zip`，解压后把 `CursorBeacon.app` 拖到「应用程序」。第一次打开若提示未签名，到系统设置 → 隐私与安全性里允许。

菜单栏会出现一颗小圆点。悬浮灯默认真在右上角，可拖动。点灯或菜单里的「回到 Cursor」会把 Cursor 拉到前台。

从源码打包：

```bash
cd cursor-beacon
./scripts/build-app.sh
open dist/CursorBeacon.app
```

开发时直接跑二进制也可以：

```bash
swift run CursorBeacon
```

## 安装 Cursor Hooks（完整三态必需）

不装 hook 只能看 Plan 进度。要黄/绿/红三态，需要用户级 Hooks：

```bash
./scripts/setup-local.sh
```

或菜单栏 → **安装 Cursor Hooks**。会把 publisher 合并进 `~/.cursor/hooks.json`，不覆盖你已有的 hook。Cursor 会自动重载。

只装 hook：

```bash
python3 hooks/install.py --install
```

卸载：

```bash
python3 hooks/install.py --uninstall
```

不装 hook 时，只要本机有 Plan 文件，灯上仍会显示 `3/6` 和当前步骤。装了之后才能可靠区分进行中 / 已完成 / 要你介入。

## 不打开 Cursor 时怎么试灯

```bash
python3 scripts/simulate-event.py running
python3 scripts/simulate-event.py needs_you
python3 scripts/simulate-event.py done
```

## 测试

```bash
swift run CoreProbe
python3 -m unittest discover -s hooks/tests -v
python3 scripts/verify-three-states.py
# 有完整 Xcode 时还可以：
swift test
```

## 文档

| 文档 | 用途 |
| --- | --- |
| [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md) | 产品需求 |
| [docs/STATUS-MODEL.md](docs/STATUS-MODEL.md) | 状态机 |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | 架构 |
| [docs/RESEARCH.md](docs/RESEARCH.md) | 为何不复用现成红绿灯 |
| [docs/OPEN-QUESTIONS.md](docs/OPEN-QUESTIONS.md) | 已拍板 / 仍开放的问题 |
| [docs/REPO.md](docs/REPO.md) | 仓库约定 |

## 许可

MIT。见 [LICENSE](LICENSE)。
