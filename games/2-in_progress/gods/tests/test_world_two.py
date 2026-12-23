"""Synthetic trapdoor checks without game assets or a running emulator."""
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
from inventory import EMPTY, SLOTS
from world_two import SILVER, collect, descend, reset


class TrapdoorTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.pad = Mock()
        self.pad.h.peekl.return_value = 0x4744504f
        self.pad.read.side_effect = [b"\0\x18", b"\0\x18", b"\0\x19"]
        self.route = Route(self.pad, Path(tmp.name))
        self.screen = Image.new("RGB", (832, 516))
        self.pad.screenshot.return_value = self.screen
        self.start = dict(x=348, y=416, lives=1, health=5, slots=EMPTY, mode=0)
        self.end = dict(self.start, x=768, y=448, lives=0)
        until = self.route.until
        self.route.until = lambda label, test, **kw: until(label, test, timeout=0)
        self.enterContext(patch("time.sleep"))
        self.enterContext(redirect_stdout(StringIO()))

    def test_respawn_requires_life_loss_and_checkpoint(self):
        spawn = dict(self.start, x=320, lives=0)
        self.assertTrue(reset(self.start, spawn))
        for change in (dict(lives=1), dict(x=316), dict(slots=SILVER), dict(health=0)):
            self.assertFalse(reset(self.start, dict(spawn, **change)))

    def pickup(self, *, slots=SILVER, blank=False):
        ledge = dict(self.start, x=60, y=320)
        opened = dict(ledge, panel=12, selected=1, slots=slots)
        self.pad.observe.side_effect = [
            ledge, ledge, ledge, opened, dict(opened, selected=2),
            dict(ledge, panel=65535, slots=slots),
        ]
        if not blank:
            self.screen.putpixel(SLOTS["1"][:2], (220, 220, 220))
        collect(self.route)

    def test_silver_pickup(self):
        self.pickup()

    def test_wrong_key(self):
        with self.assertRaisesRegex(TimeoutError, "silver pickup"):
            self.pickup(slots=[65535, 20, 65535, 65535])

    def test_no_key_visible(self):
        with self.assertRaisesRegex(AssertionError, "visible silver key"):
            self.pickup(blank=True)

    def drop(self, *, spent=True, **changes):
        self.pad.observe.side_effect = [
            dict(slots=EMPTY if spent else SILVER), dict(x=768, y=357), dict(self.end, **changes)]
        descend(self.route)

    def test_landed(self):
        self.drop()

    def test_lever_without_consumption(self):
        with self.assertRaisesRegex(TimeoutError, "silver spent"):
            self.drop(spent=False)

    def test_fall_without_landing(self):
        with self.assertRaisesRegex(TimeoutError, "below trapdoor"):
            self.drop(y=414)

    def test_dead_on_landing(self):
        with self.assertRaisesRegex(TimeoutError, "below trapdoor"):
            self.drop(lives=65535)

    @patch("world_two.descend")
    @patch("world_two.cross")
    @patch("world_two.collect")
    @patch("world_two.shoot")
    @patch("world_two.position")
    @patch("world_two.drive")
    def test_death_before_silver_pickup(self, drive, position, shoot, collect, cross, descend):
        from world_two import explore

        top = dict(self.start, x=176, y=256)
        spawn = dict(self.start, x=320, y=416, lives=0, health=24)
        again = dict(top, lives=0, health=24)
        safe = dict(again, x=76, y=320)
        self.pad.observe.side_effect = [
            self.start, top, top, spawn, spawn, again, again, safe]
        explore(self.route)
        self.assertEqual(position.call_count, 2)
        collect.assert_called_once_with(self.route)
        cross.assert_called_once_with(self.route)
        descend.assert_called_once_with(self.route)
