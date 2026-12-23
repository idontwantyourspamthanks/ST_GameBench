from concurrent.futures import ThreadPoolExecutor
import contextlib
from io import StringIO
import json
from pathlib import Path
import tempfile
import unittest

from tools.board import main, parse, portfolio, queue

CARD = """# Demo

## Mission
Keep play smooth.

## Current goal
Check the camera.

## Issues
- Display </script><script>alert(1)</script>

## Work
- [ready] sound P2 | Test sound
- [draft] idea P1 | An idea
- [ready] camera P1 | Check camera
- [blocked] real P1 | Needs a machine

## History
- First boot
"""


class BoardTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        (self.root / "games/2-in_progress/demo").mkdir(parents=True)
        (self.root / "board/games").mkdir(parents=True)
        (self.root / "board/template.html").write_text("__DATA__")
        self.path = self.root / "board/games/demo.md"
        self.path.write_text(CARD)
        self.enterContext(contextlib.redirect_stdout(StringIO()))
        self.enterContext(contextlib.redirect_stderr(StringIO()))

    def command(self, *args):
        return main(list(args), self.root)

    def test_queue_and_render(self):
        self.command()
        text = (self.root / ".gamebench/board.html").read_text()
        self.assertNotIn("</script>", text)
        self.assertEqual([t["id"] for t in json.loads(text)["queue"]], ["camera", "sound"])

    def test_claim_and_handoff(self):
        self.command("claim", "demo", "camera", "--agent", "worker")
        self.assertFalse(queue(portfolio(self.root)))
        with self.assertRaises(SystemExit):
            self.command("finish", "demo", "camera", "--agent", "other", "--note", "done")
        self.command("release", "demo", "camera", "--agent", "worker", "--note", "one test left")
        self.command("claim", "demo", "camera", "--agent", "other")
        self.command("finish", "demo", "camera", "--agent", "other", "--note", "tests passed")
        rows = portfolio(self.root)
        self.assertIn("tests passed", rows[0]["history"][0])
        self.assertEqual(queue(rows)[0]["id"], "sound")

    def test_two_claims_one_winner(self):
        def claim(worker):
            try:
                self.command("claim", "demo", "camera", "--agent", worker)
                return True
            except SystemExit:
                return False
        with ThreadPoolExecutor(2) as pool:
            self.assertEqual(sum(pool.map(claim, ["one", "two"])), 1)

    def test_require_mission_and_no_running_checks(self):
        rows = portfolio(self.root)
        rows[0]["checks"] = [{"state": "running"}]
        self.assertFalse(queue(rows))
        self.path.write_text(CARD.replace("Keep play smooth.", ""))
        self.assertFalse(queue(portfolio(self.root)))

    def test_init_never_overwrites(self):
        with self.assertRaises(SystemExit):
            self.command("init", "demo")
        self.assertEqual(self.path.read_text(), CARD)

    def test_invalid_queue_fails_closed(self):
        for bad in ("[typo] cam", "[active] cam", "[ready] sound"):
            with self.assertRaises(ValueError):
                parse(CARD.replace("[ready] camera", bad), "demo")
