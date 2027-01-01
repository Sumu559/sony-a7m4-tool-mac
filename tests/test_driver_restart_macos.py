import sys
import unittest
from pathlib import Path
from unittest.mock import patch

WORKFLOW_DIR = Path(__file__).resolve().parents[1] / "app" / "workflow"
APP_DIR = Path(__file__).resolve().parents[1] / "app"
for p in (str(WORKFLOW_DIR), str(APP_DIR)):
    if p not in sys.path:
        sys.path.insert(0, p)

import driver_restart


class TestDriverRestartNonWindows(unittest.TestCase):
    def test_require_ready_skips_windows_powershell_on_macos(self):
        with patch.object(sys, "platform", "darwin"):
            with patch.object(driver_restart.subprocess, "run", side_effect=AssertionError("should not invoke powershell on macOS")):
                result = driver_restart.require_ready()
        self.assertEqual(result["phase"], "READY")
        self.assertFalse(result["restart_required"])

    def test_check_skips_windows_powershell_on_macos(self):
        with patch.object(sys, "platform", "darwin"):
            with patch.object(driver_restart.subprocess, "run", side_effect=AssertionError("should not invoke powershell on macOS")):
                result = driver_restart.check(confirm=True)
        self.assertEqual(result["phase"], "READY")


if __name__ == "__main__":
    unittest.main()
