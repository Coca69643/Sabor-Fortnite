#!/usr/bin/env python3
"""Original, seamless world-space biome splat atlas for the 384m island."""
from pathlib import Path
import hashlib
import json
import math
from PIL import Image

root = Path(__file__).resolve().parent.parent
names = ['grass', 'dirt', 'stone']
tiles = [Image.open(root / f'assets/textures/{n}.png').convert('RGB') for n in names]
out = Image.new('RGB', (1024, 1024))
px = out.load()


def smooth(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


for j in range(1024):
    z = j / 1024 * 384 - 192
    for i in range(1024):
        x = i / 1024 * 384 - 192
        r = math.hypot(x, z)
        path = abs(z - 12 - 3 * math.sin((x + 27) * 0.07))
        dirt = (1 - smooth(0.7, 2.6, path)) * (1 - smooth(42, 52, abs(x + 12)))
        # Regional POI ground identity: cobbled town square, golden farm soil, steel rift pad.
        city_plaza = (1 - smooth(18, 28, max(abs(x), abs(z + 55)))) * 0.65
        farm_yard = (1 - smooth(22, 32, max(abs(x - 85), abs(z - 35)))) * 0.72
        rift_pad = (1 - smooth(16, 25, max(abs(x - 65), abs(z - 100)))) * 0.68
        solar_courtyard = (1 - smooth(12, 20, max(abs(x + 27), abs(z - 12)))) * 0.45
        dirt = max(dirt, farm_yard, solar_courtyard)

        lake = math.hypot((x - 32) / 15, (z + 24) / 20)
        lagoon_sand = (1 - smooth(1.15, 1.6, lake)) * smooth(18, 24, x)
        river_sand = (1 - smooth(7, 12, abs(z + 40))) * (1 - smooth(27, 39, abs(x + 85)))
        winding = (
            (1 - smooth(6, 11, abs(z + 7 + 7 * math.sin(x * 0.045))))
            * smooth(-60, -40, x)
            * (1 - smooth(105, 135, abs(x)))
            * smooth(18, 30, r)
        )
        sand = max(smooth(138, 174, r), lagoon_sand, river_sand, winding)
        rock = max(
            smooth(0.5, 0.9, math.sin(x * 0.062) * math.cos(z * 0.048)) * (1 - sand) * 0.7,
            city_plaza,
            rift_pad,
        )
        p = [t.getpixel(((i * 8) % 512, (j * 8) % 512)) for t in tiles]
        color = []
        variation = 0.96 + 0.04 * math.sin(x * 0.19 + z * 0.11) * math.sin(z * 0.17)
        for c in range(3):
            grass = p[0][c] * [0.58, 0.88, 0.48][c]
            v = grass * (1 - dirt) + p[1][c] * [1.04, 0.95, 0.82][c] * dirt
            v = v * (1 - rock) + p[2][c] * rock
            v = v * (1 - sand) + [214, 199, 158][c] * sand
            color.append(round(max(0, min(255, v * variation))))
        px[i, j] = tuple(color)

out.save(root / 'assets/textures/terrain.png', optimize=True)
p = root / 'assets/game-assets.json'
manifest = json.loads(p.read_text())
manifest['assets/textures/terrain.png'] = hashlib.sha256(
    (root / 'assets/textures/terrain.png').read_bytes()
).hexdigest()
p.write_text(json.dumps(manifest, indent=2) + '\n')
