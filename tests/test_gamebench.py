import json
from pathlib import Path
import tempfile
import unittest

from tools.gamebench.engine import discover, validate, Workflow
from tools.gamebench.cli import report


class WorkflowTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.game = self.root / "games/2-in_progress/example"
        self.game.mkdir(parents=True)
        self.input = self.game / "source"
        self.input.write_text("pass")
        self.build = dict(id="build", goal="build", inputs=["source"], command=[
            "{python}", "-c", "import os,pathlib; pathlib.Path(os.environ['GB_OUT'],'file').touch()"])
        self.play = dict(id="play", goal="play", needs=["build"], command=[
            "{python}", "-c", "import os,json,pathlib; assert pathlib.Path(json.loads(os.environ['GB_DEPS'])['build'],'file').exists()"])
        self.review = dict(id="review", goal="inspect", needs=["play"])

    def flow(self, *checks):
        plan = dict(mission="Example", checks=checks or [self.build, self.play, self.review])
        (self.game / "gamebench.json").write_text(json.dumps(plan))
        return Workflow(self.root, self.game)

    def test_cache_and_transitive_invalidation(self):
        w = self.flow()
        w.run()
        first = w.status()
        self.assertEqual(report(w)["next"]["id"], "review")
        w.run()
        self.assertEqual(first, w.status())
        self.input.write_text("changed")
        self.assertEqual(w.status()["build"]["state"], "stale")
        self.assertEqual(w.status()["play"]["state"], "blocked")
        w.run()
        self.assertNotEqual(w.status()["play"]["run"], first["play"]["run"])
        (w.home / w.status()["build"]["run"] / "out/file").unlink()
        self.assertEqual(w.status()["build"]["state"], "stale")

    def test_failure_retained_and_independent_work_continues(self):
        self.build["command"] = ["{python}", "-c", "raise SystemExit(4)"]
        w = self.flow(self.build, self.play, dict(id="other", goal="other", command=["true"]))
        w.run()
        rows = w.status()
        self.assertEqual([s["state"] for s in rows.values()], ["fail", "blocked", "pass"])
        w.run()
        self.assertEqual(rows, w.status())
        w.run(retry=True)
        self.assertNotEqual(rows["build"]["run"], w.status()["build"]["run"])
        self.assertTrue((w.home / rows["build"]["run"] / "result.json").exists())

    def test_missing_inputs(self):
        self.input.unlink()
        w = self.flow()
        w.run()
        self.assertEqual(report(w)["next"]["missing"], ["source"])
        self.assertFalse(report(w)["automated_pass"])

    def test_reject_invalid_graph(self):
        for checks in ([self.play], [self.build, self.build], []):
            with self.assertRaises(ValueError):
                validate(dict(mission="example", checks=checks))

    def test_stages(self):
        other = self.root / "games/done/second"
        other.mkdir(parents=True)
        self.assertEqual(discover(self.root), {"example": self.game, "second": other})
        (other.parent / "example").mkdir()
        with self.assertRaises(ValueError):
            discover(self.root)

    def test_timeout(self):
        self.build.update(command=["{python}", "-c", "import time; time.sleep(30)"], timeout=1)
        w = self.flow()
        w.run()
        self.assertEqual(w.status()["build"]["state"], "fail")
        self.assertEqual(json.loads((w.home / "build.json").read_text())["exit_code"], 124)

    def test_interrupted_attempt_resumes(self):
        w = self.flow()
        w.run()
        latest = w.home / "build.json"
        previous = json.loads(latest.read_text())
        previous["state"] = "interrupted"
        latest.write_text(json.dumps(previous))
        self.assertEqual(w.status()["build"]["state"], "interrupted")
        w.run()
        self.assertEqual(w.status()["build"]["state"], "pass")
        self.assertNotEqual(previous["run"], w.status()["build"]["run"])

    def test_single_writer(self):
        import fcntl
        w = self.flow()
        w.home.mkdir(parents=True)
        with (w.home / "lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            with self.assertRaises(BlockingIOError):
                w.run()

    def test_mission_change_and_forced_replay(self):
        w = self.flow()
        w.run()
        first = w.status()
        w.run(force=True)
        self.assertNotEqual(first["play"]["run"], w.status()["play"]["run"])
        w.plan["mission"] = "new mission"
        self.assertEqual(w.status()["build"]["state"], "stale")
