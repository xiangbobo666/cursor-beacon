import importlib.util
import json
import tempfile
import unittest
from pathlib import Path


def load_install():
    path = Path(__file__).resolve().parents[1] / "install.py"
    spec = importlib.util.spec_from_file_location("install_hooks", path)
    module = importlib.util.module_from_spec(spec)
    assert spec.loader is not None
    spec.loader.exec_module(module)
    return module


class InstallTests(unittest.TestCase):
    def setUp(self):
        self.install = load_install()

    def test_merge_keeps_foreign_hooks(self):
        root = {
            "version": 1,
            "hooks": {"stop": [{"command": "./hooks/other.sh"}]},
        }
        merged = self.install.merge(root, "./hooks/cursor-beacon-publish.py")
        stop = merged["hooks"]["stop"]
        self.assertEqual(stop[0]["command"], "./hooks/other.sh")
        self.assertEqual(len(stop), 2)
        self.assertTrue(any(self.install.is_beacon(item) for item in stop))

    def test_uninstall_only_beacon(self):
        root = {
            "version": 1,
            "hooks": {
                "stop": [
                    {"command": "./hooks/other.sh"},
                    {"command": "./hooks/cursor-beacon-publish.py"},
                ]
            },
        }
        next_root = self.install.uninstall(root)
        self.assertEqual(next_root["hooks"]["stop"], [{"command": "./hooks/other.sh"}])

    def test_install_writes_files(self):
        module_dir = Path(__file__).resolve().parents[1]
        with tempfile.TemporaryDirectory() as tmp:
            hooks_json = Path(tmp) / "hooks.json"
            dest = Path(tmp) / "cursor-beacon-publish.py"
            hooks_json.write_text(
                json.dumps({"version": 1, "hooks": {"stop": [{"command": "./hooks/keep.sh"}]}}),
                encoding="utf-8",
            )
            self.install.install(
                hooks_json,
                module_dir / "publish.py",
                dest,
                "./hooks/cursor-beacon-publish.py",
                dry_run=False,
            )
            data = json.loads(hooks_json.read_text(encoding="utf-8"))
            self.assertTrue(dest.is_file())
            self.assertEqual(data["hooks"]["stop"][0]["command"], "./hooks/keep.sh")
            self.assertTrue(any("cursor-beacon" in item["command"] for item in data["hooks"]["stop"]))


if __name__ == "__main__":
    unittest.main()
