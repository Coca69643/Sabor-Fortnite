#!/usr/bin/env python3
"""Compatibility entrypoint; canonical deterministic modeller lives in tool/."""

from pathlib import Path
import runpy

runpy.run_path(
    str(Path(__file__).resolve().parents[1] / "tool/generate_models.py"),
    run_name="__main__",
)
