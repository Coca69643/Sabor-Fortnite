#!/usr/bin/env python3
"""Transport review thumbnails within GitHub Checks' 10-notice-per-step limit."""

import base64
import io
import sys
from pathlib import Path
from PIL import Image

batch = int(sys.argv[1]) if len(sys.argv) > 1 else 0
per_batch = 8
paths = sorted(Path("artifacts").glob("SCREEN-*.png"))
if batch > 0:
    start = (batch - 1) * per_batch
    paths = paths[start : start + per_batch]

for path in paths:
    raw = Image.open(path)
    orig_w, orig_h = raw.size
    image = raw.convert("RGB")
    image.thumbnail((380, 220))
    quality = 62
    while True:
        out = io.BytesIO()
        image.save(out, format="JPEG", quality=quality, optimize=True)
        if len(out.getvalue()) <= 2800:
            break
        if quality > 28:
            quality -= 5
        else:
            image.thumbnail((int(image.width * 0.85), int(image.height * 0.85)))
    encoded = base64.b64encode(out.getvalue()).decode()
    print(f"::notice title={path.stem} ({orig_w}x{orig_h})::{encoded}")
