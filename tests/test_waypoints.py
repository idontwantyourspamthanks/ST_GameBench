import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock

from PIL import Image

from tools.gameplay import Route
from tools.waypoints import align, capture_held, drive


class WaypointTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.adapter = Mock()
        self.route = Route(self.adapter, Path(tmp.name))

    def test_coast_then_correct_overshoot(self):
        self.adapter.observe.side_effect = [{"z": n} for n in (0, 4, 9, 14, 11, 10, 10)]
        state = align(self.route, "dock", "z", 10, "reverse", "thrust",
                      tolerance=1, coast=1, settle=0)
        self.assertEqual(state["z"], 10)
        self.assertEqual([call.args[0] for call in self.adapter.press.call_args_list],
                         ["thrust", "reverse"])

    def test_wont_accept_unstable_stop(self):
        self.adapter.observe.side_effect = [{"x": n} for n in (0, 10, 15)]
        with self.assertRaisesRegex(AssertionError, "brake"):
            align(self.route, "brake", "x", 10, "back", "forward",
                  tolerance=1, attempts=1, settle=0)

    def test_unreachable_chord_releases_keys(self):
        self.adapter.observe.return_value = {"menu": True}
        with self.assertRaises(TimeoutError):
            drive(self.route, "game", ["turn", "jump"], lambda s: not s["menu"], timeout=0)
        self.assertEqual([call.args[0] for call in self.adapter.release.call_args_list],
                         ["jump", "turn"])

    def test_held_checks_only_named_pixels(self):
        first = Image.new("RGB", (2, 1))
        second = first.copy()
        second.putpixel((1, 0), (1, 0, 0))
        self.adapter.screenshot.side_effect = [first, second, first, second]
        regions = capture_held(self.route, "stable", {"hud": (0, 0, 1, 1)}, settle=0, interval=0)
        self.assertEqual(regions, self.route.frames["stable-held"])
        with self.assertRaisesRegex(AssertionError, "hud"):
            capture_held(self.route, "changed", {"hud": (1, 0, 1, 1)}, settle=0, interval=0)

    def test_already_aligned_never_moves(self):
        self.adapter.observe.return_value = {"height": 6}
        align(self.route, "hover", "height", 5, "down", "up", tolerance=1)
        self.adapter.press.assert_not_called()

    def test_chord_and_pulse(self):
        self.adapter.observe.side_effect = [{"gate": False}, {"gate": True}]
        drive(self.route, "gate", ["forward", "sprint"], lambda s: s["gate"],
              pulse="interact", interval=0)
        self.assertEqual([(call[0], call.args[0]) for call in self.adapter.method_calls
                          if call[0] in ("press", "release")],
                         [("press", "forward"), ("press", "sprint"), ("press", "interact"),
                          ("release", "interact"), ("release", "sprint"), ("release", "forward")])
