"""Check the optional authoring commands without a login, network or model call."""

import contextlib
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Tools"))
import draft


class BoundedDrafts(unittest.TestCase):
    def setUp(self):
        stack = contextlib.ExitStack()
        self.addCleanup(stack.close)
        self.private = Path(stack.enter_context(tempfile.TemporaryDirectory())).resolve()
        stack.enter_context(contextlib.redirect_stdout(io.StringIO()))
        stack.enter_context(patch.dict(os.environ, {"PATH": ""}, clear=True))
        self.allowance = stack.enter_context(patch.object(draft, "remaining", return_value=91))
        self.send = stack.enter_context(patch.object(draft.subprocess, "run"))
        stack.enter_context(patch.object(draft.shutil, "which", return_value=None))

    def request(self):
        return draft.run(self.private, "test", draft.ASTRA, "sample", limit=8)

    def test_reserve_and_missing_allowance_stop_before_a_request(self):
        for left in (0, 89, 90, 101):
            self.allowance.return_value = left
            with self.assertRaises(RuntimeError):
                self.request()
        self.allowance.side_effect = RuntimeError("Unavailable")
        with self.assertRaises(RuntimeError):
            self.request()
        self.send.assert_not_called()
        self.assertEqual(list(self.private.iterdir()), [])

    def test_one_receipt_per_attempt_even_on_timeout(self):
        self.send.side_effect = subprocess.TimeoutExpired("mock", 8)
        with self.assertRaises(RuntimeError):
            self.request()
        ticket = json.loads((self.private / "test.request").read_text())
        self.assertEqual((ticket["before"], ticket["model"]), (91, draft.ASTRA))
        self.assertTrue((self.private / "test.partial").exists())
        self.assertFalse((self.private / "test.tsv").exists())
        with self.assertRaises(FileExistsError):
            self.request()
        self.send.assert_called_once()
        self.assertEqual(self.send.call_args.kwargs["timeout"], 8)
        self.allowance.assert_called_once()

    def test_missing_filters_words_phrases_and_sayings_before_cli_access(self):
        fixture = self.private / "Readings"
        fixture.mkdir()
        (fixture / "places.txt").write_text("menu|Soup|汤|bowl|汤|Try it|热汤 冷汤|汤来了\n")
        (fixture / "sayings.txt").write_text("talk|Talk|心心相印 心直口快\n")
        (fixture / "words.tsv").write_text("热汤\t…\n汤来了\t…\n心心相印\t…\n")
        with patch.object(draft, "ROOT", self.private):
            pending = list(draft.chapters(missing=True))
            self.assertEqual([terms for _, terms, _ in pending], [["冷汤"], ["心直口快"]])
            self.assertTrue(pending[0][2].endswith("Items: 冷汤"))
            self.assertTrue(pending[1][2].endswith("expressions: 心直口快"))
            with patch.object(sys, "argv", ["draft", "--missing", "menu", "talk"]):
                draft.main()
            with (fixture / "words.tsv").open("a") as f:
                f.write("冷汤\t…\n心直口快\t…\n")
            with patch.object(sys, "argv", ["draft", "--missing", "--execute", "unused", "menu", "talk"]):
                draft.main()
        self.allowance.assert_not_called()
        self.send.assert_not_called()


if __name__ == "__main__":
    unittest.main()
