#!/usr/bin/env python3
"""Merge or remove Cursor Beacon entries in ~/.cursor/hooks.json."""

from __future__ import annotations

import argparse
import json
import shutil
import sys
from pathlib import Path

EVENTS = [
    "beforeSubmitPrompt",
    "preToolUse",
    "postToolUseFailure",
    "afterAgentThought",
    "afterAgentResponse",
    "afterFileEdit",
    "afterShellExecution",
    "afterMCPExecution",
    "subagentStart",
    "stop",
    "sessionEnd",
]
TOKEN = "cursor-beacon-publish.py"
DEFAULT_HOOKS = Path.home() / ".cursor" / "hooks.json"
DEFAULT_DEST = Path.home() / ".cursor" / "hooks" / TOKEN
DEFAULT_COMMAND = "/usr/bin/python3 ./hooks/cursor-beacon-publish.py"


def is_beacon(entry: object) -> bool:
    return isinstance(entry, dict) and TOKEN in str(entry.get("command", ""))


def load_root(path: Path) -> dict:
    if not path.exists() or path.stat().st_size == 0:
        return {"version": 1, "hooks": {}}
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError("hooks.json must be an object")
    hooks = data.get("hooks")
    if hooks is None:
        data["hooks"] = {}
    elif not isinstance(hooks, dict):
        raise ValueError("hooks.json hooks must be an object")
    data.setdefault("version", 1)
    return data


def as_entries(value: object) -> list:
    if isinstance(value, list):
        return [item for item in value if isinstance(item, dict)]
    if isinstance(value, dict):
        return [value]
    return []


def merge(root: dict, command: str) -> dict:
    hooks = dict(root.get("hooks") or {})
    for event in EVENTS:
        entries = [item for item in as_entries(hooks.get(event)) if not is_beacon(item)]
        entries.append({"command": command})
        hooks[event] = entries
    next_root = dict(root)
    next_root["hooks"] = hooks
    return next_root


def uninstall(root: dict) -> dict:
    hooks = dict(root.get("hooks") or {})
    for key in list(hooks.keys()):
        remaining = [item for item in as_entries(hooks.get(key)) if not is_beacon(item)]
        if remaining:
            hooks[key] = remaining
        else:
            hooks.pop(key, None)
    next_root = dict(root)
    next_root["hooks"] = hooks
    return next_root


def write_json(path: Path, root: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(root, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def install(hooks_path: Path, publisher_src: Path, dest: Path, command: str, dry_run: bool) -> None:
    if not publisher_src.is_file():
        raise FileNotFoundError(f"publisher not found: {publisher_src}")
    root = merge(load_root(hooks_path), command)
    if dry_run:
        sys.stdout.write(json.dumps(root, indent=2, ensure_ascii=False) + "\n")
        return
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(publisher_src, dest)
    dest.chmod(0o755)
    write_json(hooks_path, root)
    sys.stdout.write(f"installed {dest}\nmerged {hooks_path}\n")


def remove(hooks_path: Path, dest: Path, dry_run: bool) -> None:
    root = uninstall(load_root(hooks_path)) if hooks_path.exists() else {"version": 1, "hooks": {}}
    if dry_run:
        sys.stdout.write(json.dumps(root, indent=2, ensure_ascii=False) + "\n")
        return
    if hooks_path.exists():
        write_json(hooks_path, root)
    if dest.exists():
        dest.unlink()
    sys.stdout.write(f"removed Beacon hooks from {hooks_path}\n")


def main() -> int:
    parser = argparse.ArgumentParser(description="Install Cursor Beacon user hooks")
    parser.add_argument("--install", action="store_true")
    parser.add_argument("--uninstall", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--hooks-json", type=Path, default=DEFAULT_HOOKS)
    parser.add_argument("--publisher", type=Path, default=Path(__file__).with_name("publish.py"))
    parser.add_argument("--dest", type=Path, default=DEFAULT_DEST)
    parser.add_argument("--command", default=DEFAULT_COMMAND)
    args = parser.parse_args()
    if args.install == args.uninstall:
        parser.error("choose exactly one of --install or --uninstall")
    try:
        if args.install:
            install(args.hooks_json, args.publisher, args.dest, args.command, args.dry_run)
        else:
            remove(args.hooks_json, args.dest, args.dry_run)
    except Exception as exc:  # noqa: BLE001
        sys.stderr.write(f"cursor-beacon install: {exc}\n")
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
