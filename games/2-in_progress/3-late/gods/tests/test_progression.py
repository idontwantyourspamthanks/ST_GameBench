"""Synthetic key pickups and losses, independent of Hatari."""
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
from progression import retain


class RetentionTests(unittest.TestCase):
    def simulate(self, *, lost=False, blank=False, corrupt=False):
        pad = Mock()
        pad.h.peekw.return_value = 116
        opened = dict(panel=12, slots=EMPTY[:3] + [19], selected=0)
        closed = dict(opened, panel=65535)
        pad.observe.side_effect = [
            dict(slots=EMPTY), dict(opened, selected=3), opened, closed,
            dict(x=100), dict(x=216), opened, dict(closed, slots=EMPTY) if lost else closed,
        ]
        stored = Image.new("RGB", (832, 516))
        pixel = SLOTS["3"][:2]
        if not blank:
            stored.putpixel(pixel, (255, 255, 0))
        reopened = stored.copy()
        if corrupt:
            reopened.putpixel(pixel, (254, 255, 0))
        pad.screenshot.side_effect = [stored] * 5 + [reopened] * 2
        with tempfile.TemporaryDirectory() as tmp, patch("time.sleep"), redirect_stdout(StringIO()):
            route = Route(pad, Path(tmp))
            # A single synthetic observation per checkpoint.
            until = route.until
            route.until = lambda label, test, **kw: until(label, test, timeout=0)
            retain(route)

    def test_retention(self):
        self.simulate()

    def test_key_lost_on_close(self):
        with self.assertRaisesRegex(TimeoutError, "closed"):
            self.simulate(lost=True)

    def test_no_icon(self):
        with self.assertRaisesRegex(AssertionError, "visible key"):
            self.simulate(blank=True)

    def test_corrupt_icon_after_travel(self):
        with self.assertRaisesRegex(AssertionError, "stored matches retained"):
            self.simulate(corrupt=True)
