#!/usr/bin/env python3
"""Generate original RGB launcher icons without Pillow or remote assets."""
from pathlib import Path
import json
import struct
import zlib

ROOT = Path(__file__).resolve().parent.parent


def icon_png(size):
    raw = bytearray()
    for y in range(size):
        raw.append(0)  # PNG filter: none.
        for x in range(size):
            u, v = x / size, y / size
            gold = (
                .24 < u < .76 and (
                    .22 < v < .35 or .44 < v < .57 or .66 < v < .79)
            ) or (.24 < u < .37 and .22 < v < .57) or (
                .63 < u < .76 and .44 < v < .79)
            raw.extend((255, 211, 78) if gold else (16, 43, 64))

    def chunk(kind, data):
        return (struct.pack('!I', len(data)) + kind + data
                + struct.pack('!I', zlib.crc32(kind + data) & 0xffffffff))

    return (b'\x89PNG\r\n\x1a\n'
            + chunk(b'IHDR', struct.pack('!2I5B', size, size, 8, 2, 0, 0, 0))
            + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b''))


def generate():
    for folder in ('AppIcon.appiconset', 'LaunchImage.imageset'):
        root = ROOT / 'ios/Runner/Assets.xcassets' / folder
        manifest = json.loads((root / 'Contents.json').read_text())
        for image in manifest['images']:
            # Launch storyboard uses a small centered brand mark.
            points = float(image.get('size', '64x64').split('x')[0])
            size = round(points * float(image['scale'].rstrip('x')))
            (root / image['filename']).write_bytes(icon_png(size))
    for density, size in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96),
                          ('xxhdpi', 144), ('xxxhdpi', 192)]:
        target = ROOT / f'android/app/src/main/res/mipmap-{density}/ic_launcher.png'
        target.write_bytes(icon_png(size))
    for name, size in [('favicon.png', 32), ('icons/Icon-192.png', 192),
                       ('icons/Icon-512.png', 512),
                       ('icons/Icon-maskable-192.png', 192),
                       ('icons/Icon-maskable-512.png', 512)]:
        (ROOT / 'web' / name).write_bytes(icon_png(size))


def validate():
    for platform in ('ios', 'android', 'web'):
        for path in (ROOT / platform).rglob('*.png'):
            data = path.read_bytes()
            assert data[:8] == b'\x89PNG\r\n\x1a\n', path
            offset = 8
            while offset < len(data):
                length = struct.unpack('!I', data[offset:offset + 4])[0]
                kind_and_data = data[offset + 4:offset + 8 + length]
                checksum = struct.unpack('!I', data[offset + 8 + length:offset + 12 + length])[0]
                assert zlib.crc32(kind_and_data) & 0xffffffff == checksum, path
                offset += 12 + length
            assert offset == len(data), path
    print('All native/web PNG signatures and CRCs are valid.')


if __name__ == '__main__':
    import sys
    if '--check' not in sys.argv:
        generate()
    validate()
