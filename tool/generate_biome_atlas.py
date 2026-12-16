#!/usr/bin/env python3
"""World-space biome color map for the 384m island derived from CC0 surface palettes.
Smooth regional transitions without procedural noise or repeating tile stripes on grass.
"""
from pathlib import Path
import hashlib
import json
import math
from PIL import Image, ImageStat

root = Path(__file__).resolve().parent.parent
grass_img = Image.open(root / 'assets/textures/grass.png').convert('RGB')
dirt_img = Image.open(root / 'assets/textures/dirt.png').convert('RGB')
stone_img = Image.open(root / 'assets/textures/stone.png').convert('RGB')

g_mean = ImageStat.Stat(grass_img).mean
d_mean = ImageStat.Stat(dirt_img).mean
s_mean = ImageStat.Stat(stone_img).mean

# Stylized vibrant Fortnite-mobile biome colors anchored to CC0 surface averages,
# rendered smoothly across the 384m world with zero periodic tile stripes or grain.
grass_lush = (
    max(68.0, min(112.0, g_mean[0] * 0.72)),
    max(148.0, min(188.0, g_mean[1] * 1.08)),
    max(58.0, min(94.0, g_mean[2] * 0.68)),
)
grass_sunlit = (
    min(255.0, grass_lush[0] * 1.16),
    min(255.0, grass_lush[1] * 1.10),
    min(255.0, grass_lush[2] * 1.12),
)
dirt_col = (
    max(150.0, min(198.0, d_mean[0] * 1.08)),
    max(126.0, min(168.0, d_mean[1] * 1.02)),
    max(94.0, min(132.0, d_mean[2] * 0.94)),
)
stone_col = (
    max(138.0, min(176.0, s_mean[0] * 0.98)),
    max(138.0, min(176.0, s_mean[1] * 0.98)),
    max(134.0, min(172.0, s_mean[2] * 0.98)),
)
sand_col = (224.0, 208.0, 164.0)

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
        rock = max(city_plaza, rift_pad)

        # Broad non-periodic hilltop warmth (100m+ wavelength, zero stripes).
        hill_warmth = smooth(-40.0, 90.0, x * 0.6 + z * 0.4) * 0.35
        color = []
        for c in range(3):
            g = grass_lush[c] * (1.0 - hill_warmth) + grass_sunlit[c] * hill_warmth
            v = g * (1.0 - dirt) + dirt_col[c] * dirt
            v = v * (1.0 - rock) + stone_col[c] * rock
            v = v * (1.0 - sand) + sand_col[c] * sand
            color.append(round(max(0.0, min(255.0, v))))
        px[i, j] = tuple(color)

out.save(root / 'assets/textures/terrain.png', optimize=True)
p = root / 'assets/game-assets.json'
manifest = json.loads(p.read_text())
manifest['assets/textures/terrain.png'] = hashlib.sha256(
    (root / 'assets/textures/terrain.png').read_bytes()
).hexdigest()
p.write_text(json.dumps(manifest, indent=2) + '\n')
