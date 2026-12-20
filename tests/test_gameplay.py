import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock

from PIL import Image

from tools.gameplay import HatariControls, Route


class TestRoute(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.out = Path(tmp.name)
        self.pad = Mock()
        self.route = Route(self.pad, self.out)

    def events(self):
        return [json.loads(s) for s in (self.out / "route.jsonl").read_text().splitlines()]

    def test_wait_records_observations_and_actions(self):
        self.pad.observe.side_effect = [{"page": "menu"}, {"page": "race"}]
        state = self.route.until("race started", lambda s: s["page"] == "race",
                                 nudge="accelerate", interval=0)
        self.assertEqual(state, {"page": "race"})
        self.assertEqual([e["event"] for e in self.events()],
                         ["sample", "press", "release", "sample", "checkpoint"])
        self.pad.press.assert_called_once_with("accelerate")
        self.pad.release.assert_called_once_with("accelerate")

    def test_unresponsive_game_releases_chord(self):
        self.pad.observe.return_value = {"speed": 0}
        with self.assertRaises(TimeoutError):
            with self.route.hold("left"), self.route.hold("gas"):
                self.route.until("moving", lambda s: s["speed"] > 0, timeout=0)
        self.assertEqual([e["button"] for e in self.events() if e["event"] == "release"],
                         ["gas", "left"])
        self.assertEqual(self.events()[-3]["event"], "timeout")

    def test_single_pixel_corruption_names_region_and_ignores_background(self):
        image = Image.new("RGB", (16, 10))
        boxes = {"fuel": (1, 2, 4, 4), "lap": (6, 2, 4, 4)}
        self.pad.screenshot.return_value = image
        self.route.capture("start", boxes)
        image.putpixel((5, 3), (0, 0, 255))
        self.route.capture("turn", boxes)
        self.route.compare("start", "turn")
        image.putpixel((6, 3), (0, 0, 1))
        self.route.capture("finish", boxes)
        with self.assertRaisesRegex(AssertionError, "lap"):
            self.route.compare("start", "finish")
        self.assertEqual(self.events()[-1]["changed"], ["lap"])
        self.assertFalse(self.events()[-1]["passed"])

    def test_outside_screen_fails(self):
        self.pad.screenshot.return_value = Image.new("RGB", (8, 8))
        with self.assertRaises(ValueError):
            self.route.capture("bad", {"fuel": (1, 1, 8, 8)})

    def test_debugger_read_rejects_missing_bytes(self):
        self.pad.debug.return_value = "debug\n0000035E: 00 40 03 b0\n"
        controls = HatariControls(self.pad, {})
        self.assertEqual(controls.read(0x35e, 4), bytes.fromhex("004003b0"))
        with self.assertRaises(RuntimeError):
            controls.read(0x35e, 8)

    def test_report_links_frames_and_escapes_events(self):
        from tools.route_report import render
        run = self.out / "sample-123"
        out = run / "out"
        out.mkdir(parents=True)
        result = dict(state="pass", signature=dict(check=dict(id="sample", goal="a < b")))
        (run / "result.json").write_text(json.dumps(result))
        route = Route(self.pad, out)
        self.pad.screenshot.return_value = Image.new("RGB", (10, 10))
        route.capture("grid", {"lap": (1, 1, 4, 4)})
        route.require("<visible>", True)
        page = render(run)
        self.assertIn('src="sample-123/out/grid.png"', page)
        self.assertIn("a &lt; b", page)
        self.assertNotIn("<visible>", page)
