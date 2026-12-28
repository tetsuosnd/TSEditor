"""Exercise the notebook worker through the same JSON lines as the app."""
import base64
import json
from pathlib import Path
import runpy
import socket
import subprocess
import sys
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[1]
WORKER = ROOT / "Resources/kernel.py"


class KernelTests(unittest.TestCase):
    def check_session(self, command):
        cells = [
            "x = collect(1:5)",
            'println("日本語"); sum(x .^ 2)',
            'error("テスト")',
            "sum(x)",
            'struct Demo end; Base.show(io::IO, ::MIME"text/plain", ::Demo) = print(io, "独自表示"); Demo()',
            'Base.show(io::IO, ::MIME"image/png", ::Demo) = write(io, read("Assets/TSEditor.png")); Demo()',
        ]
        result = subprocess.run(
            [sys.executable, *command], cwd=ROOT, check=True, timeout=180,
            input="".join(json.dumps(code) + "\n" for code in cells),
            stdout=subprocess.PIPE, text=True,
        )
        ready, *events = map(json.loads, result.stdout.splitlines())
        self.assertIn("ready", ready)
        self.assertEqual([e["count"] for e in events], list(range(1, 7)))
        self.assertEqual([e["failed"] for e in events], [False, False, True, False, False, False])
        outputs = [e["outputs"] for e in events]
        self.assertIn("日本語", "".join(o.get("text", "") for o in outputs[1]))
        self.assertEqual(outputs[1][-1]["data"]["text/plain"], "55")
        self.assertEqual(outputs[2][-1]["output_type"], "error")
        self.assertEqual(outputs[3][-1]["data"]["text/plain"], "15")
        self.assertEqual(outputs[4][-1]["data"]["text/plain"], "独自表示")
        png = base64.b64decode(outputs[5][-1]["data"]["image/png"])
        self.assertEqual(png, (ROOT / "Assets/TSEditor.png").read_bytes())
        print(ready["ready"])
        return ready["ready"]

    def test_default(self):
        self.check_session([WORKER, "julia"])

    def test_bind_denied(self):
        name = self.check_session([Path(__file__).resolve(), "--deny-bind"])
        self.assertIn("ローカル", name)


if __name__ == "__main__":
    if sys.argv[1:] == ["--deny-bind"]:
        sys.argv = [str(WORKER), "julia"]
        with patch.object(socket.socket, "bind", side_effect=PermissionError):
            runpy.run_path(str(WORKER), run_name="__main__")
    else:
        unittest.main()
