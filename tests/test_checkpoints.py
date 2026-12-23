import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock

from tools.checkpoints import attempt_section
from tools.gameplay import Route


class SectionTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.route = Route(Mock(), Path(tmp.name))
        self.route.adapter.observe.return_value = {"fuel": 3}

    def play(self, *results):
        self.run_section = Mock(side_effect=results)
        return attempt_section(self.route, "dock", self.run_section,
                               lambda s: s.get("docked"),
                               lambda start, end: end.get("fuel") == start["fuel"] - 1)

    def test_retry_confirmed_reset(self):
        self.assertEqual(self.play({"fuel": 2}, {"docked": True}), {"docked": True})
        self.assertEqual(self.run_section.call_count, 2)

    def test_unexpected_state_fails_immediately(self):
        with self.assertRaisesRegex(AssertionError, "dock recovery"):
            self.play({"fuel": 0})
        self.assertEqual(self.run_section.call_count, 1)

    def test_budget_exhaustion(self):
        with self.assertRaisesRegex(AssertionError, "dock recovery"):
            self.play({"fuel": 2}, {"fuel": 2}, {"docked": True})
        self.assertEqual(self.run_section.call_count, 2)

    def test_does_not_mask_timeout(self):
        with self.assertRaisesRegex(TimeoutError, "controls"):
            self.play(TimeoutError("controls"))
