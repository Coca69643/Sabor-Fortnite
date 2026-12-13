#!/usr/bin/env python3
"""Capture real-time native markers and landscape aspect-ratio switches via logcat."""

import re
import subprocess
from pathlib import Path

Path("artifacts").mkdir(exist_ok=True)

WM_PRESETS = {
    "wmsize-16x9": [
        ("wm", "density", "240"),
        ("wm", "size", "1280x720"),
    ],
    "wmsize-20x9": [
        ("wm", "density", "240"),
        ("wm", "size", "1600x720"),
    ],
    "wmsize-4x3": [
        ("wm", "density", "240"),
        ("wm", "size", "1024x768"),
    ],
    "wmsize-reset": [("wm", "size", "reset"), ("wm", "density", "reset")],
}

proc = subprocess.Popen(
    ["adb", "logcat", "-v", "brief"], stdout=subprocess.PIPE, text=True
)
assert proc.stdout is not None

for line in iter(proc.stdout.readline, ""):
    match = re.search(r"TIMBER-SCREENSHOT ([a-z0-9_-]+)", line)
    if not match:
        continue
    tag = match.group(1)
    if tag in WM_PRESETS:
        for cmd in WM_PRESETS[tag]:
            subprocess.run(["adb", "shell", *cmd], check=False)
        continue
    path = Path("artifacts") / f"SCREEN-{tag}.png"
    image = subprocess.run(
        ["adb", "exec-out", "screencap", "-p"], capture_output=True, check=True
    ).stdout
    if image:
        path.write_bytes(image)
