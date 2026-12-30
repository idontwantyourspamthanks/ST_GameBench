"""Offline negative controls. No ROMs, emulator or game data required."""
from contextlib import redirect_stdout
from io import StringIO
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "tools"))
from inventory import EMPTY, SLOTS, inventory


class InventoryTest(unittest.TestCase):
    def simulate(self, *, items=(69, 0), shift=188, damage=False):
        with tempfile.TemporaryDirectory() as tmp, patch("time.sleep"), redirect_stdout(StringIO()):
            h = Mock()
            h.R = Path(tmp)
            h.logpath = h.R / "log"
            h.logpath.touch()
            h.peekl.return_value = 0x4744504f

            def trace(command, delay):
                if command.startswith("b pc = $4bd4"):
                    with h.logpath.open("a") as f:
                        for item in items:
                            print(f"00000430: 00 {item:02x}    ..", file=f)

            h.debug.side_effect = trace

            def sample(x, panel=65535, selected=3):
                return dict(x=x, y=944, camera=shift if x == 288 else 0,
                            mode=0, panel=panel, selected=selected, slots=EMPTY)

            adapter = Mock()
            adapter.observe.side_effect = [
                sample(64), sample(96), sample(96, 12), sample(96),
                sample(288), sample(288, 12), sample(288, 12, 0), sample(288)]

            def frame(selected, damaged=False):
                im = Image.new("RGB", (832, 588))
                x, y, _, _ = SLOTS[str(selected)]
                im.putpixel((x, y), (255, 255, 0))
                if damaged:
                    im.putpixel((x + 4, y + 1), (0, 255, 0))
                return im

            adapter.screenshot.side_effect = [frame(3), frame(3), frame(3, damage), frame(3), frame(0)]
            with patch("inventory.GodsControls", return_value=adapter):
                inventory(h, h.R)

    def test_good_route(self):
        self.simulate()

    def test_missing_or_reversed_pickups(self):
        for items in [(), (69,), (0, 69)]:
            with self.subTest(items=items), self.assertRaisesRegex(AssertionError, "pickup"):
                self.simulate(items=items)

    def test_frozen_camera(self):
        with self.assertRaisesRegex(AssertionError, "camera"):
            self.simulate(shift=0)

    def test_slot_flicker(self):
        with self.assertRaisesRegex(AssertionError, "after-held"):
            self.simulate(damage=True)
