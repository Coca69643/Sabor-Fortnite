#!/usr/bin/env python3
"""Deterministic original TIMBERFALL tiles/PCM. Writes Android game assets only.
Regenerate with Pillow; --check uses standard-library CRC/WAV/manifest validation.
All 7 detail textures are 512x512 seamless power-of-two tiles per mobile GPU guidelines.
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
SOUNDS = [
    'rifle',
    'shotgun',
    'pickaxe',
    'hitmarker',
    'chest',
    'build',
    'step',
    'jump',
    'heal',
    'storm',
    'shieldBreak',
    'headshot',
    'kill',
    'damage',
    'lobbyMusic',
]


def generate():
    from PIL import Image, ImageDraw
    rng = random.Random(150)
    textures = ROOT / 'assets/textures'
    audio = ROOT / 'assets/audio'
    textures.mkdir(parents=True, exist_ok=True)
    audio.mkdir(parents=True, exist_ok=True)
    tau = math.pi * 2
    size = 512
    for material in TEXTURES:
        image = Image.new('RGB', (size, size))
        pixels = image.load()
        base = {
            'grass': (174, 204, 140),
            'dirt': (206, 179, 138),
            'wood': (218, 195, 160),
            'stone': (205, 202, 190),
            'metal': (210, 219, 218),
            'fabric': (224, 223, 210),
            'skin': (239, 224, 207),
        }[material]
        for y in range(size):
            v = y / size * tau
            for x in range(size):
                u = x / size * tau
                # Seamless periodic multi-octave grain on [0, 512).
                wave_n = (
                    8 * math.sin(u * 4 + math.cos(v * 3))
                    + 5 * math.cos(v * 5 - math.sin(u * 4))
                    + 4 * math.sin((u + v) * 9)
                )
                noise = rng.uniform(-7, 7) + wave_n * 0.45
                if material == 'grass':
                    clover = math.sin(u * 7 + 0.5) * math.cos(v * 7 - 0.3)
                    noise += 10 * clover + 5 * math.sin(u * 19 + v * 13)
                elif material == 'dirt':
                    ripple = math.sin(u * 6 + math.sin(v * 4) * 1.4) * 7
                    noise += ripple
                elif material == 'wood':
                    plank = (x % 64) / 64
                    seam = -22 if x % 64 < 3 else (4 if x % 64 < 7 else 0)
                    grain = (
                        11 * math.sin(u * 24 + math.sin(v * 3) * 2.2)
                        + 4 * math.sin(u * 52 + v * 4)
                    )
                    noise = rng.uniform(-3, 3) + grain + seam + (plank - 0.5) * 6
                elif material == 'stone':
                    strata = 10 * math.sin(v * 8 + math.sin(u * 5) * 1.3)
                    pitting = 5 * math.cos(u * 17 - v * 15)
                    noise += strata + pitting
                elif material == 'fabric':
                    noise = rng.uniform(-3, 3) + (6 if x % 4 < 2 else -6) + (5 if y % 4 < 2 else -5)
                elif material == 'metal':
                    noise = rng.uniform(-3, 3) + math.sin(v * 32) * 6
                pixels[x, y] = tuple(max(0, min(255, round(c + noise))) for c in base)
        draw = ImageDraw.Draw(image)
        if material == 'grass':
            for _ in range(3600):
                x, y = rng.randrange(size), rng.randrange(size)
                dx = rng.choice([-3, -2, -1, 1, 2, 3])
                dy = rng.randint(5, 11)
                shade = rng.choice([(132, 170, 96), (148, 184, 108), (194, 219, 152)])
                for ox in (0, -size, size):
                    for oy in (0, -size, size):
                        if -12 <= x + ox < size + 12 and -12 <= y + oy < size + 12:
                            draw.line((x + ox, y + oy, x + ox + dx, y + oy - dy), fill=shade, width=1)
        elif material == 'dirt':
            for _ in range(1100):
                x, y = rng.randrange(size), rng.randrange(size)
                r = rng.randint(1, 3)
                shade = rng.choice([(164, 141, 110), (222, 198, 158), (148, 126, 98)])
                draw.ellipse((x - r, y - 1, x + r, y + 1), fill=shade)
        elif material == 'stone':
            for row, y in enumerate(range(0, size, 64)):
                draw.line((0, y, size - 1, y), fill=(146, 143, 131), width=2)
                offset = 48 if row % 2 else 0
                for x in range(offset, size, 96):
                    draw.line((x, y, (x + 4) % size, min(size - 1, y + 63)), fill=(154, 151, 138), width=2)
        elif material == 'wood':
            for col, x in enumerate(range(0, size, 64)):
                yknot = (col * 137 + 42) % (size - 24) + 12
                draw.ellipse((x + 22, yknot - 6, x + 34, yknot + 6), outline=(136, 114, 86), width=2)
        elif material == 'metal':
            draw.rectangle((0, 0, size - 1, size - 1), outline=(161, 174, 172), width=3)
            for x in range(16, size, 128):
                for y in (12, size - 12):
                    draw.ellipse((x - 3, y - 3, x + 3, y + 3), fill=(123, 139, 138))
        image.save(textures / f'{material}.png', optimize=True)

    rate = 22050
    for sound in SOUNDS:
        duration = {
            'shotgun': 0.34,
            'chest': 0.48,
            'build': 0.22,
            'heal': 0.45,
            'storm': 0.55,
            'shieldBreak': 0.32,
            'headshot': 0.24,
            'kill': 0.42,
            'damage': 0.20,
            'lobbyMusic': 8.0,
        }.get(sound, 0.14)
        frames = bytearray()
        total = round(rate * duration)
        for i in range(total):
            t = i / rate
            u = t / duration
            noise = rng.uniform(-1, 1)
            if sound == 'lobbyMusic':
                # Seamless 8-second warm expedition loop (4 bars @ 2.0s each).
                bar = int(t // 2.0) % 4
                chords = [
                    (220.0, 277.18, 329.63, 440.0),   # A major warm pad
                    (196.0, 246.94, 293.66, 392.0),   # G major horizon
                    (174.61, 220.0, 261.63, 349.23),  # F major 7
                    (164.81, 246.94, 329.63, 392.0),  # E7/Gresolving smoothly
                ][bar]
                local_t = t % 2.0
                bar_env = math.sin(math.pi * min(1.0, local_t / 0.18)) * (0.85 + 0.15 * math.cos(local_t * math.pi))
                pad = sum(math.sin(tau * f * t) * (0.11 / (idx + 1)) for idx, f in enumerate(chords))
                arp_note = chords[int((local_t / 0.5) % 4)] * 2.0
                note_t = local_t % 0.5
                arp = math.sin(tau * arp_note * t) * math.exp(-note_t * 6.5) * 0.075
                # Cross-fade loop endpoints cleanly to zero click.
                loop_fade = min(1.0, t / 0.04, (duration - t) / 0.04)
                value = (pad * bar_env + arp) * loop_fade
                frames.extend(struct.pack('<h', int(max(-0.85, min(0.85, value)) * 32767)))
                continue

            env = min(1.0, t / 0.003) * (1 - u) ** 2
            if sound == 'rifle':
                value = 0.72 * noise * math.exp(-t * 28) + 0.44 * math.sin(tau * (145 * t - 58 * t * t))
            elif sound == 'shotgun':
                value = 0.58 * noise * math.exp(-t * 13) + 0.68 * math.sin(tau * (78 * t - 46 * t * t))
            elif sound == 'pickaxe':
                value = 0.6 * math.sin(tau * 1250 * t) * math.exp(-t * 30) + 0.3 * noise
            elif sound == 'hitmarker':
                value = 0.55 * math.sin(tau * 1850 * t) * math.exp(-t * 45)
            elif sound == 'headshot':
                value = (
                    0.52 * math.sin(tau * 2480 * t) * math.exp(-t * 22)
                    + 0.38 * math.sin(tau * 3720 * max(0.0, t - 0.03)) * math.exp(-max(0.0, t - 0.03) * 26)
                )
            elif sound == 'kill':
                value = sum(
                    0.26 * math.sin(tau * f * t) * math.exp(-max(0.0, t - idx * 0.055) * 9)
                    for idx, f in enumerate((523.25, 659.25, 783.99, 1046.5))
                    if t >= idx * 0.055
                )
            elif sound == 'damage':
                value = 0.65 * math.sin(tau * (115 * t - 48 * t * t)) + 0.48 * noise * math.exp(-t * 22)
            elif sound in ('chest', 'heal'):
                value = sum(math.sin(tau * f * t) for f in (440, 554, 659)) * 0.18
            elif sound == 'build':
                value = 0.65 * noise * math.exp(-t * 25) + 0.3 * math.sin(tau * 180 * t)
            elif sound == 'storm':
                value = 0.25 * noise + 0.25 * math.sin(tau * 85 * t)
            elif sound == 'shieldBreak':
                value = noise * 0.42 + math.sin(tau * (1900 * t - 1450 * t * t)) * 0.30
            else:
                value = noise * 0.45 * math.exp(-t * 20)
            frames.extend(struct.pack('<h', int(max(-0.92, min(0.92, value * env)) * 32767)))
        with wave.open(str(audio / f'{sound}.wav'), 'wb') as out:
            out.setparams((1, 2, rate, 0, 'NONE', 'not compressed'))
            out.writeframes(frames)
    files = sorted(list(textures.glob('*.png')) + list(audio.glob('*.wav')))
    (ROOT / 'assets/game-assets.json').write_text(
        json.dumps(
            {str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest() for p in files},
            indent=2,
        )
        + '\n'
    )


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
            length = struct.unpack('!I', data[offset : offset + 4])[0]
            block = data[offset + 4 : offset + 8 + length]
            assert (
                zlib.crc32(block) & 0xFFFFFFFF
                == struct.unpack('!I', data[offset + 8 + length : offset + 12 + length])[0]
            )
            offset += length + 12
        assert offset == len(data)
        expected = 1024 if name == 'terrain' else 512
        assert struct.unpack('!II', data[16:24]) == (expected, expected), f'{name} size mismatch'
    for name in SOUNDS:
        with wave.open(str(ROOT / f'assets/audio/{name}.wav')) as wav:
            assert wav.getnchannels() == 1 and wav.getsampwidth() == 2 and wav.getframerate() == 22050
            assert wav.getnframes() > 1000
    atlas = ROOT / 'assets/textures/terrain.png'
    assert atlas.is_file() and struct.unpack('!II', atlas.read_bytes()[16:24]) == (1024, 1024)
    for relative, digest in manifest.items():
        assert hashlib.sha256((ROOT / relative).read_bytes()).hexdigest() == digest, relative
    for shader in ['sky', 'water', 'storm']:
        relative = f'shaders/{shader}.frag'
        assert relative in pubspec and (ROOT / relative).is_file()
        assert 'flutter/runtime_effect.glsl' in (ROOT / relative).read_text()
    print(
        f'Validated {len(TEXTURES)} 512x512 detail PNGs + 1 biome atlas, '
        f'{len(SOUNDS)} PCM WAVs, checksums and 3 GLSL shader registrations.'
    )


if __name__ == '__main__':
    if '--check' not in sys.argv:
        generate()
        import runpy

        runpy.run_path(str(ROOT / 'tool/generate_biome_atlas.py'))
    check()
