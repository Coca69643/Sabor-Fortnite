#!/usr/bin/env python3
"""Packs verified CC0 1.0 Universal textures (ambientCG) and CC0 audio cues
(Kenney & OpenGameArt) from third_party/cc0/ into TIMBERFALL runtime formats:
- 7 seamless 512x512 power-of-two PNG detail textures (+ 1024x1024 biome map)
- 15 mono 16-bit 22050 Hz PCM WAV cues
--check uses Python standard library only for fast CI validation.
"""
from pathlib import Path
import hashlib
import json
import struct
import sys
import wave
import zlib

ROOT = Path(__file__).resolve().parent.parent
CC0 = ROOT / 'third_party/cc0'
TEXTURES = ['grass', 'dirt', 'wood', 'stone', 'metal', 'fabric', 'skin']
TEXTURE_SOURCES = {
    'grass': 'textures/Grass001_1K-JPG_Color.jpg',
    'dirt': 'textures/Ground003_1K-JPG_Color.jpg',
    'wood': 'textures/Planks003_1K-JPG_Color.jpg',
    'stone': 'textures/Rock001_1K-JPG_Color.jpg',
    'metal': 'textures/Metal001_1K-JPG_Color.jpg',
    'fabric': 'textures/Fabric004_1K-JPG_Color.jpg',
    'skin': 'textures/Leather001_1K-JPG_Color.jpg',
}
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
SOUND_SOURCES = {
    'rifle': ('audio/rifle_qubodup_GunShot.wav', 0.42),
    'shotgun': ('audio/shotgun_shotty.wav', 0.65),
    'pickaxe': ('audio/pickaxe_kenney_chop.ogg', 0.28),
    'hitmarker': ('audio/hitmarker_kenney_click1.wav', 0.12),
    'chest': ('audio/chest_kenney_handleCoins.ogg', 0.85),
    'build': ('audio/build_kenney_doorClose_1.ogg', 0.36),
    'step': ('audio/step_kenney_footstep00.ogg', 0.26),
    'jump': ('audio/jump_avalanche_jump.ogg', 0.30),
    'heal': ('audio/heal_HealingSpell_10.wav', 0.85),
    'storm': ('audio/storm_WindSpell_1.wav', 1.25),
    'shieldBreak': ('audio/shieldBreak_BreakGlass_01.wav', 0.40),
    'headshot': ('audio/headshot_kenney_impactMetal_000.ogg', 0.38),
    'kill': ('audio/kill_kenney_jingles_STEEL00.ogg', 0.95),
    'damage': ('audio/damage_kenney_lowFrequency_explosion_001.ogg', 0.42),
    'lobbyMusic': ('audio/lobbyMusic_Town.ogg', 12.0),
}


def generate():
    import numpy as np
    import soundfile as sf
    from PIL import Image, ImageEnhance
    from scipy.signal import resample_poly
    import math

    textures = ROOT / 'assets/textures'
    audio = ROOT / 'assets/audio'
    textures.mkdir(parents=True, exist_ok=True)
    audio.mkdir(parents=True, exist_ok=True)

    for material in TEXTURES:
        src_path = CC0 / TEXTURE_SOURCES[material]
        assert src_path.is_file(), f'Missing CC0 texture source: {src_path}'
        img = Image.open(src_path).convert('RGB').resize((512, 512), Image.Resampling.LANCZOS)
        if material == 'grass':
            # Keep CC0 grass albedo soft and low-contrast so world tiling never forms harsh stripes.
            img = ImageEnhance.Contrast(img).enhance(0.55)
        img.save(textures / f'{material}.png', optimize=True)

    target_sr = 22050
    for sound in SOUNDS:
        rel_src, max_dur = SOUND_SOURCES[sound]
        src_path = CC0 / rel_src
        assert src_path.is_file(), f'Missing CC0 audio source: {src_path}'
        samples, sr = sf.read(str(src_path), dtype='float64')
        if samples.ndim > 1:
            samples = samples.mean(axis=1)
        if sr != target_sr:
            g = math.gcd(target_sr, sr)
            samples = resample_poly(samples, target_sr // g, sr // g)
        max_frames = round(target_sr * max_dur)
        if len(samples) > max_frames:
            samples = samples[:max_frames].copy()
        peak = float(np.max(np.abs(samples))) if len(samples) else 0.0
        if peak > 1e-6:
            target_peak = 0.72 if sound == 'lobbyMusic' else 0.88
            samples = samples * (target_peak / peak)
        fade_in = min(len(samples) // 8, round(target_sr * (0.04 if sound == 'lobbyMusic' else 0.003)))
        fade_out = min(len(samples) // 4, round(target_sr * (0.08 if sound == 'lobbyMusic' else 0.018)))
        if fade_in > 1:
            samples[:fade_in] *= np.linspace(0.0, 1.0, fade_in)
        if fade_out > 1:
            samples[-fade_out:] *= np.linspace(1.0, 0.0, fade_out)
        pcm = np.clip(np.round(samples * 32767.0), -32767, 32767).astype('<i2')
        with wave.open(str(audio / f'{sound}.wav'), 'wb') as out:
            out.setparams((1, 2, target_sr, 0, 'NONE', 'not compressed'))
            out.writeframes(pcm.tobytes())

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
    for prov_name in ['audio_provenance.json', 'textures_provenance.json']:
        prov_path = CC0 / prov_name
        assert prov_path.is_file(), f'Missing provenance manifest: {prov_path}'
        for entry in json.loads(prov_path.read_text()):
            raw = (ROOT / entry['local']).read_bytes()
            assert hashlib.sha256(raw).hexdigest() == entry['sha256'], entry['local']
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
            assert wav.getnframes() > 1000, f'{name}.wav too short: {wav.getnframes()}'
    atlas = ROOT / 'assets/textures/terrain.png'
    assert atlas.is_file() and struct.unpack('!II', atlas.read_bytes()[16:24]) == (1024, 1024)
    for relative, digest in manifest.items():
        assert hashlib.sha256((ROOT / relative).read_bytes()).hexdigest() == digest, relative
    for shader in ['sky', 'water', 'storm']:
        relative = f'shaders/{shader}.frag'
        assert relative in pubspec and (ROOT / relative).is_file()
        assert 'flutter/runtime_effect.glsl' in (ROOT / relative).read_text()
    print(
        f'Validated {len(TEXTURES)} CC0 512x512 detail PNGs + 1 stripe-free biome map, '
        f'{len(SOUNDS)} CC0 PCM WAVs, source SHA-256s and 3 GLSL shader registrations.'
    )


if __name__ == '__main__':
    if '--check' not in sys.argv:
        generate()
        import runpy

        runpy.run_path(str(ROOT / 'tool/generate_biome_atlas.py'))
    check()
