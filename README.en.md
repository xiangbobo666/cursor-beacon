# Cursor Beacon

[中文](README.md) | **English**

A macOS floating beacon that shows Cursor task status even when you leave the full-screen IDE.

- **Yellow**: in progress
- **Green**: done
- **Red**: needs you (question, waiting for confirmation, error, or interrupted)
- **Plan progress** (always shown when a plan exists): `Stage 2 Controller · 3/6` plus the current step title

Progress is read from `~/.cursor/plans/*.plan.md` and does not depend on hooks. Hooks drive the light color.

## Requirements

- macOS 13+
- Xcode Command Line Tools (`swift`)
- Python 3 (the system one is fine)

## Install (macOS app)

macOS 13+. Download `CursorBeacon-macos.zip` from [Releases](https://github.com/xiangbobo666/cursor-beacon/releases), unzip it, and drag `CursorBeacon.app` into Applications. If the first launch says the app is unsigned, allow it in System Settings → Privacy & Security.

A small dot appears in the menu bar. The floating beacon starts in the top-right corner and can be dragged. Click the beacon, or **Bring Cursor to Front** in the menu, to focus Cursor.

Build from source:

```bash
cd cursor-beacon
./scripts/build-app.sh
open dist/CursorBeacon.app
```

Or run the binary during development:

```bash
swift run CursorBeacon
```

## Install Cursor Hooks (required for the full three-state light)

Without hooks you only get Plan progress. Yellow / green / red need user-level Hooks:

```bash
./scripts/setup-local.sh
```

Or use the menu bar item **Install Cursor Hooks**. This merges the publisher into `~/.cursor/hooks.json` and does not overwrite hooks you already have. Cursor reloads them automatically.

Install hooks only:

```bash
python3 hooks/install.py --install
```

Uninstall:

```bash
python3 hooks/install.py --uninstall
```

Without hooks, the beacon still shows `3/6` and the current step whenever a Plan file exists locally. With hooks it can reliably tell in-progress / done / needs you apart.

## Try the light without opening Cursor

```bash
python3 scripts/simulate-event.py running
python3 scripts/simulate-event.py needs_you
python3 scripts/simulate-event.py done
```

## Tests

```bash
swift run CoreProbe
python3 -m unittest discover -s hooks/tests -v
python3 scripts/verify-three-states.py
# With a full Xcode install you can also run:
swift test
```

## Docs

| Doc | What it covers |
| --- | --- |
| [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md) | Product requirements |
| [docs/STATUS-MODEL.md](docs/STATUS-MODEL.md) | Status machine |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Architecture |
| [docs/RESEARCH.md](docs/RESEARCH.md) | Why not reuse an existing traffic-light tool |
| [docs/OPEN-QUESTIONS.md](docs/OPEN-QUESTIONS.md) | Decided vs still-open questions |
| [docs/REPO.md](docs/REPO.md) | Repo conventions |

## License

MIT. See [LICENSE](LICENSE).
