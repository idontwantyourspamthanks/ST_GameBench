"""Synthetic checks for the two pots, room key, respawn and second exit."""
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
from stores import BOTH, EMPTY, KEY, POT, POT_KEY, VASE, exit_world, retryable, take, wait_for_bonus


class StoresTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.pad = Mock()
        self.route = Route(self.pad, Path(tmp.name))
        self.pad.screenshot.return_value = Image.new("RGB", (832, 516))
        self.pad.read.side_effect = [b"\0\x18", b"\0\x18", b"\0\x19"]
        self.pad.h.peekl.return_value = 0x4744504f
        self.lock = dict(x=1344, y=944, lives=0, health=5, slots=KEY, mode=0)
        until = self.route.until
        self.route.until = lambda label, test, **kw: until(label, test, timeout=0)
        self.enterContext(patch("time.sleep"))
        self.enterContext(redirect_stdout(StringIO()))

    def test_respawn_requires_key_and_landing(self):
        spawn = dict(self.lock, x=1056, y=624, health=24)
        self.assertTrue(retryable(self.lock, spawn))
        for change in (dict(x=1120), dict(slots=EMPTY), dict(lives=65535), dict(health=0)):
            self.assertFalse(retryable(self.lock, dict(spawn, **change)))

    def test_adjacent_pot_is_not_key(self):
        self.pad.observe.side_effect = [
            dict(self.lock, slots=EMPTY, selected=0), dict(panel=12, slots=[99]+EMPTY[1:])]
        with self.assertRaisesRegex(TimeoutError, "gold picked up"):
            take(self.route, "gold", 0, EMPTY, KEY)

    def test_room_key_must_preserve_vase(self):
        self.pad.observe.side_effect = [
            dict(self.lock, slots=VASE, selected=3), dict(panel=12, slots=EMPTY[:3]+[128])]
        with self.assertRaisesRegex(TimeoutError, "room picked up"):
            take(self.route, "room", 3, VASE, BOTH)

    def leave(self, slots=EMPTY, held=KEY, **changes):
        self.pad.observe.side_effect = [dict(self.lock, slots=held)]*3 + [
            dict(slots=slots), dict(x=1424, y=944),
            dict(self.lock, x=1440, slots=EMPTY) | changes]
        exit_world(self.route)

    def test_key_must_be_spent(self):
        with self.assertRaisesRegex(TimeoutError, "key spent"):
            self.leave(KEY)

    @patch("stores.wait_for_region")
    def test_tally_alone_is_insufficient(self, heading):
        with self.assertRaisesRegex(TimeoutError, "world three"):
            self.leave(x=1424)
        heading.assert_called_once()

    @patch("stores.wait_for_region")
    def test_exit(self, heading):
        self.leave()
        heading.assert_called_once()
        self.assertIn("world-three", self.route.frames)

    @patch("stores.wait_for_region")
    def test_exit_with_pot(self, heading):
        self.leave(POT, held=POT_KEY)
        heading.assert_called_once()

    def test_cannot_consume_both(self):
        with self.assertRaisesRegex(TimeoutError, "key spent"):
            self.leave(EMPTY, held=POT_KEY)

    def test_must_have_key_at_exit(self):
        with self.assertRaisesRegex(TimeoutError, "world key at lock"):
            self.leave(held=POT)

    def test_wait_for_game_clock(self):
        self.pad.read.side_effect = [n.to_bytes(4, "big") for n in (8500, 12000, 12050)]
        wait_for_bonus(self.route)
        self.assertEqual(self.pad.read.call_count, 3)
        self.pad.read.assert_called_with(0xf8c, 4)

    @patch("stores.time.monotonic", side_effect=[0, 0, 271, 271])
    def test_stalled_clock(self, clock):
        self.pad.read.side_effect = [bytes(4)]
        with self.assertRaisesRegex(AssertionError, "help bonus clock"):
            wait_for_bonus(self.route)
