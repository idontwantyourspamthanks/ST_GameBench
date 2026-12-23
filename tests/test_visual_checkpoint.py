import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock

from PIL import Image

from tools.gameplay import Route
from tools.visual_checkpoint import wait_for_region


class VisualCheckpointTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.route = Route(Mock(), Path(tmp.name))
        self.box = (0, 0, 1, 1)
        self.black = Image.new("RGB", (2, 2))
        self.white = Image.new("RGB", (2, 2), "white")
        self.route.adapter.screenshot.return_value = self.white
        self.expected = self.route.capture("reference", {"title": self.box})["title"]

    def test_waits_through_fade(self):
        self.route.adapter.screenshot.side_effect = [self.black, self.white]
        name = wait_for_region(self.route, "win", self.box, self.expected, interval=0)
        self.assertEqual(name, "win-2")
        self.assertTrue((self.route.out / "win-1.png").exists())

    def test_wrong_screen_fails(self):
        self.route.adapter.screenshot.return_value = self.black
        with self.assertRaisesRegex(AssertionError, "win"):
            wait_for_region(self.route, "win", self.box, self.expected, timeout=0)

    def test_shift_requires_explicit_offset(self):
        shifted = self.black.copy()
        shifted.putpixel((1, 0), (255, 255, 255))
        self.route.adapter.screenshot.return_value = shifted
        with self.assertRaisesRegex(AssertionError, "fixed"):
            wait_for_region(self.route, "fixed", self.box, self.expected, timeout=0)
        name = wait_for_region(self.route, "shift", self.box, self.expected,
                               timeout=0, x_offsets=(0, 1))
        self.assertEqual(name, "shift-1")
