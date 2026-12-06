#!/usr/bin/env python3
"""Deterministic original TIMBERFALL tiles/PCM. Writes Android game assets only.
Regenerate with Pillow; --check uses standard-library CRC/WAV/manifest validation.
"""
from pathlib import Path
import hashlib
import json
import math
import random
import struct
import sys
import wave
import zlib

ROOT = Path(__file__).resolve().parent.parent
TEXTURES = ['grass', 'dirt', 'wood', 'stone', 'metal', 'fabric', 'skin']
SOUNDS = ['rifle', 'shotgun', 'pickaxe', 'hitmarker', 'chest', 'build', 'step', 'jump', 'heal', 'storm', 'shieldBreak']


def generate():
    from PIL import Image, ImageDraw
    rng = random.Random(150)
    textures = ROOT / 'assets/textures'
    audio = ROOT / 'assets/audio'
    textures.mkdir(parents=True, exist_ok=True)
    audio.mkdir(parents=True, exist_ok=True)
    for material in TEXTURES:
        image = Image.new('RGB', (128, 128))
        pixels = image.load()
        base = {'grass': (182, 202, 151), 'dirt': (207, 177, 135),
                'wood': (224, 203, 171), 'stone': (212, 207, 193),
                'metal': (212, 220, 218), 'fabric': (225, 224, 210), 'skin': (239, 224, 207)}[material]
        for y in range(128):
            for x in range(128):
                noise = rng.uniform(-9, 9)
                if material == 'wood':
                    noise += 13 * math.sin(x * .24 + math.sin(y * .049) * 2) + 4 * math.sin(x * .83 + y * .05)
                if material == 'fabric':
                    noise += (7 if x % 4 < 2 else -7) + (6 if y % 4 < 2 else -6)
                if material == 'metal':
                    noise = rng.uniform(-4, 4) + math.sin(y * 2.1) * 6
                pixels[x, y] = tuple(max(0, min(255, round(c + noise))) for c in base)
        draw = ImageDraw.Draw(image)
        if material == 'grass':
            for _ in range(270):
                x, y = rng.randrange(128), rng.randrange(128)
                draw.line((x, y, x + rng.choice([-2, 2]), y - 4), fill=(149, 175, 113))
        if material == 'dirt':
            for _ in range(95):
                x, y = rng.randrange(128), rng.randrange(128)
                draw.ellipse((x, y, x + 2, y + 1), fill=(165, 143, 115))
        if material == 'stone':
            for y in [0, 43, 86]:
                draw.line((0, y, 127, y), fill=(151, 149, 136), width=2)
                for x in [0, 64, 128]:
                    xx = (x + (32 if y == 43 else 0)) % 128
                    draw.line((xx, y, xx + 3, y + 42), fill=(158, 155, 141), width=2)
        if material == 'wood':
            for x in [0, 32, 64, 96]:
                draw.line((x, 0, x, 127), fill=(159, 139, 110))
                draw.ellipse((x + 4, 8, x + 6, 10), fill=(113, 110, 101))
        if material == 'metal':
            draw.rectangle((0, 0, 127, 127), outline=(161, 174, 172), width=2)
            for x, y in [(7, 7), (120, 7), (7, 120), (120, 120)]:
                draw.ellipse((x - 2, y - 2, x + 2, y + 2), fill=(123, 139, 138))
        image.save(textures / f'{material}.png', optimize=True)
    rate = 22050
    for sound in SOUNDS:
        duration = {'shotgun': .34, 'chest': .48, 'build': .22, 'heal': .45,
                    'storm': .55, 'shieldBreak': .3}.get(sound, .13)
        frames = bytearray()
        for i in range(round(rate * duration)):
            t = i / rate
            u = t / duration
            noise = rng.uniform(-1, 1)
            env = min(1, t / .003) * (1 - u) ** 2
            if sound == 'rifle':
                value = (.7 * noise * math.exp(-t * 28) + .4 * math.sin(2 * math.pi * (135 * t - 55 * t * t)))
            elif sound == 'shotgun':
                value = .55 * noise * math.exp(-t * 13) + .65 * math.sin(2 * math.pi * (76 * t - 45 * t * t))
            elif sound == 'pickaxe':
                value = .6 * math.sin(2 * math.pi * 1250 * t) * math.exp(-t * 30) + .3 * noise
            elif sound == 'hitmarker':
                value = .5 * math.sin(2 * math.pi * 1800 * t) * math.exp(-t * 45)
            elif sound in ('chest', 'heal'):
                value = sum(math.sin(2 * math.pi * f * t) for f in [440, 554, 659]) * .18
            elif sound == 'build':
                value = .65 * noise * math.exp(-t * 25) + .3 * math.sin(2 * math.pi * 180 * t)
            elif sound == 'storm':
                value = .25 * noise + .25 * math.sin(2 * math.pi * 85 * t)
            elif sound == 'shieldBreak':
                value = noise * .4 + math.sin(2 * math.pi * (1800 * t - 1400 * t * t)) * .25
            else:
                value = noise * .45 * math.exp(-t * 20)
            frames.extend(struct.pack('<h', int(max(-.92, min(.92, value * env)) * 32767)))
        with wave.open(str(audio / f'{sound}.wav'), 'wb') as out:
            out.setparams((1, 2, rate, 0, 'NONE', 'not compressed'))
            out.writeframes(frames)
    files = sorted(list(textures.glob('*.png')) + list(audio.glob('*.wav')))
    (ROOT / 'assets/game-assets.json').write_text(json.dumps({str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest() for p in files}, indent=2) + '\n')


def check():
    manifest = json.loads((ROOT / 'assets/game-assets.json').read_text())
    pubspec = (ROOT / 'pubspec.yaml').read_text()
    for folder in ['assets/textures/', 'assets/audio/', 'assets/game-assets.json']:
        assert folder in pubspec, f'Asset not registered: {folder}'
    for name in TEXTURES + ['terrain']:
        path = ROOT / f'assets/textures/{name}.png'
        data = path.read_bytes()
        assert data[:8] == b'\x89PNG\r\n\x1a\n'
        offset = 8
        while offset < len(data):
            length = struct.unpack('!I', data[offset:offset + 4])[0]
            block = data[offset + 4:offset + 8 + length]
            assert zlib.crc32(block) & 0xffffffff == struct.unpack('!I', data[offset + 8 + length:offset + 12 + length])[0]
            offset += length + 12
        assert offset == len(data)
        size=1024 if name=='terrain' else 128
        assert struct.unpack('!II', data[16:24]) == (size, size)
    for name in SOUNDS:
        with wave.open(str(ROOT / f'assets/audio/{name}.wav')) as wav:
            assert wav.getnchannels() == 1 and wav.getsampwidth() == 2 and wav.getframerate() == 22050
            assert wav.getnframes() > 1000
    atlas=ROOT/'assets/textures/terrain.png'
    assert atlas.is_file() and struct.unpack('!II',atlas.read_bytes()[16:24])==(1024,1024)
    for relative, digest in manifest.items():
        assert hashlib.sha256((ROOT / relative).read_bytes()).hexdigest() == digest, relative
    for shader in ['sky', 'water', 'storm']:
        relative = f'shaders/{shader}.frag'
        assert relative in pubspec and (ROOT / relative).is_file()
        assert 'flutter/runtime_effect.glsl' in (ROOT / relative).read_text()
    print(f'Validated {len(TEXTURES)} detail PNGs + 1 biome atlas, {len(SOUNDS)} PCM WAVs, checksums and 3 GLSL shader registrations.')


if __name__ == '__main__':
    if '--check' not in sys.argv:
        generate()
        import runpy
        runpy.run_path(str(ROOT/'tool/generate_biome_atlas.py'))
    check()
