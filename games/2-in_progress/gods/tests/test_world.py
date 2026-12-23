"""Reject partial exits even when a later checkpoint appears plausible."""
from contextlib import redirect_stdout
from io import StringIO
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "tools"))
from gameplay import Route
from inventory import EMPTY
from world import GOLD, exit_world


class ExitTests(unittest.TestCase):
    def simulate(self, *, spent=True, x=340, title=True, health=5):
        pad = Mock()
        pad.h.peekl.return_value = 0x4744504f
        pad.read.side_effect = [b"\0\x18", b"\0\x18", b"\0\x19"]
        pad.observe.side_effect = [
            dict(slots=EMPTY if spent else GOLD), dict(x=304, y=416),
            dict(x=x, y=416, slots=EMPTY, mode=0, health=health),
        ]
        pad.screenshot.return_value = Image.new("RGB", (832, 516))
        with tempfile.TemporaryDirectory() as tmp, patch("time.sleep"), redirect_stdout(StringIO()):
            route = Route(pad, Path(tmp))
            until = route.until
            route.until = lambda label, test, **kw: until(label, test, timeout=0)
            digest = route.capture("ref", {"title": (240, 86, 360, 88)})["title"]
            with patch("world.TITLE", digest if title else "wrong"), \
                    patch("visual_checkpoint.time") as clock:
                clock.monotonic.side_effect = [0, 5]
                exit_world(route)

    def test_full_exit(self):
        self.simulate()

    def test_unused_key(self):
        with self.assertRaisesRegex(TimeoutError, "world key spent"):
            self.simulate(spent=False)

    def test_missing_completion(self):
        with self.assertRaisesRegex(AssertionError, "world-one-completed"):
            self.simulate(title=False)

    def test_stuck_at_exit(self):
        with self.assertRaisesRegex(TimeoutError, "world two control"):
            self.simulate(x=304)

    def test_dead_on_arrival(self):
        with self.assertRaisesRegex(TimeoutError, "world two control"):
            self.simulate(health=65535)


class LadderRecoveryTests(unittest.TestCase):
    checkpoint = dict(x=160, y=784, health=2, slots=EMPTY[:3] + [19])
    top = dict(x=480, y=610, health=9, slots=EMPTY[:3] + [19])

    def climb(self, *states):
        from gallery import ascend

        with tempfile.TemporaryDirectory() as tmp, patch("time.sleep"), \
                patch("gallery.cross_and_climb", side_effect=states) as attempt, \
                patch("gallery.drive"), redirect_stdout(StringIO()):
            pad = Mock()
            pad.observe.return_value = dict(self.top, x=416, y=608)
            pad.screenshot.return_value = Image.new("RGB", (832, 516))
            ascend(Route(pad, Path(tmp)))
            return attempt.call_count

    def test_recover_with_treasure_key(self):
        self.assertEqual(self.climb(self.checkpoint, self.top), 2)

    def test_no_retry_without_key(self):
        with self.assertRaisesRegex(AssertionError, "retry third ladder"):
            self.climb(dict(self.checkpoint, slots=EMPTY))

    def test_second_respawn_fails(self):
        with self.assertRaisesRegex(AssertionError, "retry third ladder"):
            self.climb(self.checkpoint, self.checkpoint)

    def test_unrelated_timeout_propagates(self):
        with self.assertRaisesRegex(TimeoutError, "ledge"):
            self.climb(TimeoutError("ledge"))
