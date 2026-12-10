#!/usr/bin/env python3
"""Transport four review thumbnails within Checks' size and notice limits."""

import base64
import io
from pathlib import Path
from PIL import Image

for path in sorted(Path("artifacts").glob("SCREEN-*.png")):
    image = Image.open(path).convert("RGB")
    image.thumbnail((400, 225))
    quality = 65
    while True:
        out = io.BytesIO()
        image.save(out, format="JPEG", quality=quality, optimize=True)
        if len(out.getvalue()) <= 4400:
            break
        if quality > 30:
            quality -= 5
        else:
            image.thumbnail((int(image.width * .85), int(image.height * .85)))
    encoded = base64.b64encode(out.getvalue()).decode()
    chunks = [encoded[i:i + 3000] for i in range(0, len(encoded), 3000)]
    for index, chunk in enumerate(chunks):
        print(f"::notice title={path.stem}-part-{index + 1:02d}-of-{len(chunks):02d}::{chunk}")
