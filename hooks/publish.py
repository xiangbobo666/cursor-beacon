#!/usr/bin/python3
"""Cursor hook publisher for Cursor Beacon. Fail-open, no prompt/thinking text."""

from __future__ import annotations

import fcntl
import json
import os
import sys
from datetime import datetime, timezone
from pathlib import Path

INBOX_DIR = Path(os.environ.get("CURSOR_BEACON_HOME", Path.home() / ".cursor-beacon"))
INBOX = INBOX_DIR / "inbox.jsonl"
SCHEMA = "cursor-beacon.event.v1"

NEEDS_YOU_TOOLS = {"askquestion", "switchmode"}
RUNNING_EVENTS = {
    "preToolUse",
    "pre_tool_use",
    "afterFileEdit",
    "after_file_edit",
    "afterShellExecution",
    "afterMCPExecution",
    "subagentStart",
    "beforeShellExecution",
    "beforeMCPExecution",
}


def now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z"


def normalize_tool(name: object) -> str:
    if not isinstance(name, str):
        return ""
    return name.replace(" ", "").replace("_", "").lower()


def classify(payload: dict) -> tuple[str | None, str | None]:
    name = payload.get("hook_event_name") or payload.get("hook_event")
    tool = normalize_tool(payload.get("tool_name"))
    status = payload.get("status")

    if name in ("preToolUse", "pre_tool_use") and tool in NEEDS_YOU_TOOLS:
        return "ask_question", None
    if name == "stop":
        mapping = {
            "completed": "turn_completed",
            "error": "turn_failed",
            "aborted": "turn_aborted",
        }
        return mapping.get(status, "turn_completed"), status if status in mapping else "completed"
    if name in ("postToolUseFailure", "post_tool_use_failure"):
        if payload.get("is_interrupt"):
            return "turn_aborted", "aborted"
        return "turn_failed", "error"
    if name in ("beforeSubmitPrompt", "before_submit_prompt"):
        return "prompt_submitted", None
    if name in ("afterAgentThought", "after_agent_thought"):
        return "agent_thinking", None
    if name in ("afterAgentResponse", "after_agent_response"):
        return "turn_completed", "completed"
    if name in ("sessionEnd", "session_end"):
        return "session_ended", None
    if name in RUNNING_EVENTS:
        return "tool_started", None
    return None, status if isinstance(status, str) else None


def envelope(payload: dict) -> dict:
    hint, stop_status = classify(payload)
    roots = payload.get("workspace_roots") or []
    if not isinstance(roots, list):
        roots = []
    return {
        "schema": SCHEMA,
        "ts": now_iso(),
        "source": "hook",
        "conversation_id": payload.get("conversation_id"),
        "generation_id": payload.get("generation_id"),
        "workspace_roots": [str(item) for item in roots],
        "hook_event": payload.get("hook_event_name") or payload.get("hook_event"),
        "tool_name": payload.get("tool_name"),
        "stop_status": stop_status,
        "hint": hint,
        "plan_path": None,
    }


def write_inbox(event: dict) -> None:
    INBOX_DIR.mkdir(mode=0o700, parents=True, exist_ok=True)
    try:
        os.chmod(INBOX_DIR, 0o700)
    except OSError:
        pass
    line = json.dumps(event, ensure_ascii=False, separators=(",", ":")) + "\n"
    with INBOX.open("a", encoding="utf-8") as handle:
        fcntl.flock(handle.fileno(), fcntl.LOCK_EX)
        try:
            handle.write(line)
            handle.flush()
        finally:
            fcntl.flock(handle.fileno(), fcntl.LOCK_UN)


def main() -> int:
    try:
        raw = sys.stdin.read()
        payload = json.loads(raw) if raw.strip() else {}
        if not isinstance(payload, dict):
            payload = {}
        write_inbox(envelope(payload))
    except Exception as exc:  # noqa: BLE001 — fail-open
        sys.stderr.write(f"cursor-beacon: {exc}\n")
    sys.stdout.write("{}\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
