import importlib.util
import json
import tempfile
import unittest
from pathlib import Path


def load_publish():
    path = Path(__file__).resolve().parents[1] / "publish.py"
    spec = importlib.util.spec_from_file_location("publish", path)
    module = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(module)
    return module


class PublishTests(unittest.TestCase):
    def setUp(self):
        self.publish = load_publish()

    def test_ask_question_hint(self):
        event = self.publish.envelope(
            {
                "hook_event_name": "preToolUse",
                "tool_name": "AskQuestion",
                "conversation_id": "c1",
                "workspace_roots": ["/tmp/p"],
                "prompt": "SHOULD_NOT_APPEAR",
            }
        )
        self.assertEqual(event["hint"], "ask_question")
        self.assertEqual(event["schema"], "cursor-beacon.event.v1")
        self.assertNotIn("prompt", event)
        dumped = json.dumps(event)
        self.assertNotIn("SHOULD_NOT_APPEAR", dumped)

    def test_switch_mode_is_needs_you(self):
        event = self.publish.envelope(
            {"hook_event_name": "preToolUse", "tool_name": "SwitchMode"}
        )
        self.assertEqual(event["hint"], "ask_question")

    def test_after_file_edit_keeps_running(self):
        event = self.publish.envelope({"hook_event_name": "afterFileEdit"})
        self.assertEqual(event["hint"], "tool_started")

    def test_after_agent_response_completes_turn(self):
        event = self.publish.envelope({"hook_event_name": "afterAgentResponse"})
        self.assertEqual(event["hint"], "turn_completed")
        self.assertEqual(event["stop_status"], "completed")

    def test_stop_completed(self):
        event = self.publish.envelope({"hook_event_name": "stop", "status": "completed"})
        self.assertEqual(event["hint"], "turn_completed")
        self.assertEqual(event["stop_status"], "completed")

    def test_write_inbox(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            self.publish.INBOX_DIR = root
            self.publish.INBOX = root / "inbox.jsonl"
            self.publish.write_inbox({"schema": "cursor-beacon.event.v1", "hint": "tool_started"})
            lines = self.publish.INBOX.read_text(encoding="utf-8").strip().splitlines()
            self.assertEqual(len(lines), 1)
            self.assertEqual(json.loads(lines[0])["hint"], "tool_started")


if __name__ == "__main__":
    unittest.main()
