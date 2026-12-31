import http.client
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import lexicon as lex


class LexiconTests(unittest.TestCase):
    def test_two_distinct_utterances(self):
        entries = []
        for count in (1, 2):
            lex.register(entries, "swiftui，swiftui", "SwiftUI，SwiftUI", [])
            self.assertEqual(len(entries), 1)
            self.assertEqual(entries[0]["n"], count)
        self.assertEqual(entries[0]["status"], "pending")
        lex.sync(entries, "", None)
        self.assertEqual(entries[0]["status"], "active")

    def test_terms(self):
        self.assertEqual(lex.edits("切换墨式", "切换模式", ["模式"]), {("墨式", "模式")})
        self.assertEqual(lex.edits("用 Swift ui", "用 SwiftUI", []), {("Swift ui", "SwiftUI")})
        self.assertEqual(lex.edits("读 notes md", "读 Notes.md", []), {("notes md", "Notes.md")})

    def test_semantic_review(self):
        entries = []
        for n in (1, 2):
            lex.register(entries, "拒绝", "同意", [])
            lex.sync(entries, "", None)
            self.assertEqual(entries[0]["status"], "review")
            self.assertEqual(entries[0]["n"], n)

    def test_skip_sensitive_or_ambiguous_edits(self):
        for old, new in [("三点", "五点"), ("2.5", "25"), ("拒绝", "同意"),
                         ("甲乙", "乙甲"), ("hello", "hello!"), ("用 abc", "用 abc def"),
                         ("今天", "明天"), ("a/beta", "a/BETA"), ("x@beta", "x@BETA")]:
            with self.subTest(old=old):
                for src, dst in lex.edits(old, new, []):
                    self.assertTrue(lex.needs_review(src, dst))

    def test_conflicts_and_manual_choice(self):
        entries = []
        for dst in ("OpenGL", "OPENGL"):
            for _ in range(2):
                lex.register(entries, "opengl", dst, [])
        lex.sync(entries, "", None)
        self.assertEqual([e["status"] for e in entries], ["review", "review"])
        lex.approve(entries, entries[0])
        lex.approve(entries, entries[1])
        self.assertEqual([e["status"] for e in entries], ["review", "manual"])

    def test_offline_by_default(self):
        with patch.object(lex, "ask_model") as ask:
            for model in ("", "demo-cloud"):
                self.assertEqual(lex.judge(dict(src="notebok", dst="notebook"), model), "review")
            ask.assert_not_called()

    def test_model_failure(self):
        entries = [dict(src="notebok", dst="notebook", n=2, status="pending")]
        with patch.object(lex, "ask_model", side_effect=http.client.HTTPException):
            lex.sync(entries, "example", None)
        self.assertEqual(entries[0]["status"], "review")

    def test_phonetic_gate(self):
        item = dict(src="晴花瓷", dst="青花瓷")
        with patch("lexicon.subprocess.run") as check, patch("lexicon.ask_model") as ask:
            check.return_value.returncode = 0
            check.return_value.stdout = b"no\n"
            self.assertEqual(lex.judge(item, "example", "app"), "review")
            ask.assert_not_called()
            check.return_value.stdout = b"yes\n"
            ask.return_value = "active"
            self.assertEqual(lex.judge(item, "example", "app"), "active")
            ask.assert_called_once_with("example", "晴花瓷", "青花瓷")

    def test_optional_handy_sync(self):
        state = {"entries": [{"dst": "SwiftUI", "status": "manual"},
                             {"dst": "OpenGL", "status": "active"}]}
        doc = {"settings": {"custom_words": ["SwiftUI"], "other": True}}
        with tempfile.TemporaryDirectory() as folder, patch("lexicon.subprocess.run") as probe:
            path = Path(folder) / "settings_store.json"
            path.write_text(json.dumps(doc))
            probe.return_value.returncode = 0
            with self.assertRaises(SystemExit):
                lex.sync_handy(path, state)
            self.assertEqual(json.loads(path.read_text()), doc)
            probe.return_value.returncode = 1
            lex.sync_handy(path, state)
            lex.sync_handy(path, state)
            self.assertEqual(state["owned"], ["OpenGL"])
            self.assertEqual(json.loads(path.read_text())["settings"]["custom_words"],
                             ["SwiftUI", "OpenGL"])
            state["entries"] = []
            lex.sync_handy(path, state)
            self.assertEqual(json.loads(path.read_text()), doc)

    def test_private_state_and_ignore(self):
        with tempfile.TemporaryDirectory() as folder, patch.object(lex, "BASE", Path(folder)):
            def run(cmd, data):
                with patch("sys.stdin", io.StringIO(json.dumps(data))):
                    lex.main(cmd)
            path = Path(folder) / "lexicon.json"
            run("observe", ["演示 swiftui", "演示 SwiftUI", "SwiftUI"])
            self.assertNotIn("演示", path.read_text())
            self.assertEqual(path.stat().st_mode & 0o077, 0)
            run("forget", ["swiftui", "SwiftUI"])
            run("observe", ["swiftui", "SwiftUI"])
            item = json.loads(path.read_text())["entries"][0]
            self.assertEqual((item["status"], item["n"]), ("blocked", 1))
            run("add", [["swiftui", "SwiftUI"]])
            with patch("sys.stdout", new_callable=io.StringIO) as output:
                lex.main("export")
                self.assertEqual(output.getvalue(), "SwiftUI\n")


if __name__ == "__main__":
    unittest.main()
