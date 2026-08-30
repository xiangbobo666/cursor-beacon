#!/usr/bin/env python3
"""Write a fake Beacon event to ~/.cursor-beacon/inbox.jsonl for HUD testing."""

from __future__ import annotations

import argparse
import importlib.util
from pathlib import Path

HINTS = {
    "running": {
        "hook_event_name": "preToolUse",
        "tool_name": "Read",
        "conversation_id": "simulate",
    },
    "done": {
        "hook_event_name": "stop",
        "status": "completed",
        "conversation_id": "simulate",
    },
    "needs_you": {
        "hook_event_name": "preToolUse",
        "tool_name": "AskQuestion",
        "conversation_id": "simulate",
    },
    "prompt": {
        "hook_event_name": "beforeSubmitPrompt",
        "conversation_id": "simulate",
    },
    "idle": {
        "hook_event_name": "sessionEnd",
        "conversation_id": "simulate",
    },
}


def load_publish():
    path = Path(__file__).resolve().parents[1] / "hooks" / "publish.py"
    spec = importlib.util.spec_from_file_location("publish", path)
    module = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(module)
    return module


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("state", choices=sorted(HINTS))
    args = parser.parse_args()
    publish = load_publish()
    payload = dict(HINTS[args.state])
    payload["workspace_roots"] = [str(Path.cwd())]
    event = publish.envelope(payload)
    publish.write_inbox(event)
    print(f"wrote {event['hint']} -> {publish.INBOX}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
