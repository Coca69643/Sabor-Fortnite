#!/usr/bin/env python3
"""Capture real-time native markers; test-runner stdout may be buffered."""

import re
import subprocess
from pathlib import Path

for line in iter(
    subprocess.Popen(
        ["adb", "logcat", "-v", "brief"], stdout=subprocess.PIPE, text=True
    ).stdout.readline,
    "",
):
    match = re.search(r"TIMBER-SCREENSHOT (lobby|drop-[01]|village|lagoon|river|locker|pass|modes|career)", line)
    if match:
        path = Path("artifacts") / ("SCREEN-" + match[1] + ".png")
        image = subprocess.run(
            ["adb", "exec-out", "screencap", "-p"], capture_output=True, check=True
        ).stdout
        path.write_bytes(image)
