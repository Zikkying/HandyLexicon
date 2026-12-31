"""Regression tests for the native Swift HandyLexicon executable."""

import json, os, subprocess, sys, tempfile, unittest
from pathlib import Path

EXE = ""


class NativeLexiconTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.env = {**os.environ, "HOME": self.tmp.name, "CFFIXED_USER_HOME": self.tmp.name}
        self.state_path = (
            Path(self.tmp.name) / "Library/Application Support/org.handylexicon.HandyLexicon/lexicon.json"
        )

    def tearDown(self):
        self.tmp.cleanup()

    def run_cmd(self, flag, payload=None):
        text = "" if payload is None else (
            payload if isinstance(payload, str) else json.dumps(payload, ensure_ascii=False)
        )
        return subprocess.run(
            [EXE, flag], input=text, text=True, capture_output=True, env=self.env, check=True
        ).stdout

    def entries(self):
        if not self.state_path.exists():
            return {}
        data = json.loads(self.state_path.read_text(encoding="utf-8"))
        return {(e["src"], e["dst"]): e for e in data["entries"]}

    def test_case_promotion_and_preview(self):
        for n in (1, 2):
            self.run_cmd("--observe", ["swiftui，swiftui", "SwiftUI，SwiftUI"])
            item = self.entries()[("swiftui", "SwiftUI")]
            self.assertEqual(item["n"], n)
        self.assertEqual(self.entries()[("swiftui", "SwiftUI")]["status"], "pending")
        self.run_cmd("--sync")
        self.assertEqual(self.entries()[("swiftui", "SwiftUI")]["status"], "active")
        self.assertEqual(self.run_cmd("--preview", "用 swiftui 和 myswiftui"), "用 SwiftUI 和 myswiftui")
        self.assertEqual(self.run_cmd("--export").splitlines(), ["SwiftUI"])

    def test_full_words_and_chinese(self):
        self.run_cmd("--observe", ["切换墨式", "切换模式", "模式"])
        self.run_cmd("--observe", ["用 Swift ui", "用 SwiftUI"])
        self.run_cmd("--observe", ["读 notes md", "读 Notes.md"])
        items = self.entries()
        self.assertIn(("墨式", "模式"), items)
        self.assertIn(("Swift ui", "SwiftUI"), items)
        self.assertIn(("notes md", "Notes.md"), items)
        self.run_cmd("--approve", ["墨式", "模式"])
        self.run_cmd("--approve", ["notes md", "Notes.md"])
        self.assertEqual(self.run_cmd("--preview", "切换墨式并读 notes md"), "切换模式并读 Notes.md")
        self.assertEqual(self.run_cmd("--export").splitlines(), ["模式", "Notes.md"])

    def test_ignore_and_manual_add(self):
        self.run_cmd("--observe", ["演示 swiftui", "演示 SwiftUI", "SwiftUI"])
        self.assertNotIn("演示", self.state_path.read_text(encoding="utf-8"))
        self.run_cmd("--forget", ["swiftui", "SwiftUI"])
        self.run_cmd("--observe", ["swiftui", "SwiftUI"])
        item = self.entries()[("swiftui", "SwiftUI")]
        self.assertEqual((item["status"], item["n"]), ("blocked", 1))
        self.assertEqual(self.run_cmd("--export"), "")
        self.run_cmd("--add", [["swiftui", "SwiftUI"], ["webgl", "WebGL"]])
        self.assertEqual(self.entries()[("swiftui", "SwiftUI")]["status"], "manual")
        self.assertEqual(self.run_cmd("--export").splitlines(), ["SwiftUI", "WebGL"])

    def test_conflicts_and_manual_choice(self):
        for dst in ("OpenGL", "OPENGL"):
            for _ in range(2):
                self.run_cmd("--observe", ["opengl", dst])
        self.run_cmd("--sync")
        self.assertEqual(self.entries()[("opengl", "OpenGL")]["status"], "review")
        self.assertEqual(self.entries()[("opengl", "OPENGL")]["status"], "review")
        self.run_cmd("--approve", ["opengl", "OpenGL"])
        self.run_cmd("--approve", ["opengl", "OPENGL"])
        self.assertEqual(self.entries()[("opengl", "OpenGL")]["status"], "review")
        self.assertEqual(self.entries()[("opengl", "OPENGL")]["status"], "manual")
        self.assertEqual(self.run_cmd("--export").splitlines(), ["OPENGL"])

    def test_protected_word_requires_confirmation(self):
        pair = ["增强", "减弱"]
        for n in (1, 2):
            self.run_cmd("--observe", pair)
            self.run_cmd("--sync")
            entry = self.entries()[tuple(pair)]
            self.assertEqual((entry["n"], entry["status"]), (n, "review"))
            self.assertEqual(self.run_cmd("--preview", pair[0]), pair[0])
        self.run_cmd("--approve", pair)
        self.assertEqual(self.run_cmd("--preview", pair[0]), pair[1])
        self.run_cmd("--forget", pair)
        self.assertEqual(self.run_cmd("--preview", pair[0]), pair[0])

    def test_sensitive_edits_filtered(self):
        cases = [("三点", "五点"), ("2.5", "25"),  ("甲乙", "乙甲"),
                 ("今天", "明天"), ("a/beta", "a/BETA"), ("x@beta", "x@BETA")]
        for old, new in cases:
            self.run_cmd("--observe", [old, new])
        self.assertEqual(self.entries(), {})


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit("Usage: python3 test_native.py EXECUTABLE")
    EXE = sys.argv[1]
    unittest.main(argv=[sys.argv[0], *sys.argv[2:]])
