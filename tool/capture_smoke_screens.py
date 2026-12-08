#!/usr/bin/env python3
"""Capture CI screenshots from integration-test stdout markers (not logcat)."""

import re
import subprocess
import time
from pathlib import Path

log = Path("artifacts/ANDROID-GLES-SMOKE.txt")
seen = set()
while True:
    # Flutter integration tests forward print() through the VM service to the
    # test runner. Those markers need not appear in Android's logcat stream.
    text = log.read_text(errors="replace") if log.exists() else ""
    for name in re.findall(r"TIMBER-SCREENSHOT (lobby|drop-[01]|village)", text):
        if name in seen:
            continue
        seen.add(name)
        image = subprocess.run(
            ["adb", "exec-out", "screencap", "-p"], capture_output=True, check=True
        ).stdout
        (Path("artifacts") / ("SCREEN-" + name + ".png")).write_bytes(image)
    time.sleep(0.05)
