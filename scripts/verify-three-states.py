#!/usr/bin/python3
"""Drive publisher + StatusEngine fixtures through the three lights without Cursor."""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PUBLISH = ROOT / "hooks" / "publish.py"

SEQUENCE = [
    ("running", {"hook_event_name": "beforeSubmitPrompt"}, "prompt_submitted"),
    ("running", {"hook_event_name": "afterFileEdit"}, "tool_started"),
    ("needs_you", {"hook_event_name": "preToolUse", "tool_name": "AskQuestion"}, "ask_question"),
    ("needs_you", {"hook_event_name": "preToolUse", "tool_name": "SwitchMode"}, "ask_question"),
    ("done", {"hook_event_name": "stop", "status": "completed"}, "turn_completed"),
    ("needs_you", {"hook_event_name": "stop", "status": "error"}, "turn_failed"),
]


def publish(home: Path, payload: dict) -> dict:
    env = dict(**{k: v for k, v in __import__("os").environ.items()}, CURSOR_BEACON_HOME=str(home))
    result = subprocess.run(
        ["/usr/bin/python3", str(PUBLISH)],
        input=json.dumps(payload),
        text=True,
        capture_output=True,
        env=env,
        check=True,
    )
    if result.stdout.strip() != "{}":
        raise SystemExit(f"publisher stdout must be {{}}: {result.stdout!r}")
    line = (home / "inbox.jsonl").read_text(encoding="utf-8").splitlines()[-1]
    return json.loads(line)


def main() -> int:
    failed = 0
    with tempfile.TemporaryDirectory() as tmp:
        home = Path(tmp)
        for label, payload, hint in SEQUENCE:
            event = publish(home, payload)
            ok = event.get("hint") == hint
            print(("ok" if ok else "FAIL"), label, event.get("hint"))
            if not ok:
                failed += 1
            if "prompt" in event:
                print("FAIL leaked prompt field")
                failed += 1
    if failed:
        print(f"{failed} check(s) failed", file=sys.stderr)
        return 1
    print("three-state publisher sequence passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
