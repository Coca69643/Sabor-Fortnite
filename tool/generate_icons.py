#!/usr/bin/env python3
"""ZERIVOLT original Android artwork. Never modifies ios/ or requires assets.
Regenerate: python3 -m pip install Pillow && python3 tool/generate_icons.py
"""
from pathlib import Path
import struct
import sys
import zlib

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / 'android/app/src/main/res'


def generate():
    from PIL import Image, ImageDraw, ImageFilter
    size = 1024
    bg = Image.new('RGBA', (size, size))
    pixels = bg.load()
    for y in range(size):
        for x in range(size):
            t = (x + y) / (2 * size)
            light = max(0, 1 - ((x - 350)**2 + (y - 220)**2)**.5 / 750)
            pixels[x, y] = (int(18 + 45*t + 12*light), int(28 + 30*(1-t) + 90*light),
                            int(91 + 65*t + 30*light), 255)
    draw = ImageDraw.Draw(bg)
    for i in range(-4, 10):
        x = i * 135
        draw.line([(x, 0), (x - 600, 1024)], fill=(87, 140, 255, 42), width=3)
    halo = Image.new('RGBA', bg.size)
    ImageDraw.Draw(halo).ellipse((170, 135, 854, 870), fill=(20, 239, 255, 105))
    bg = Image.alpha_composite(bg, halo.filter(ImageFilter.GaussianBlur(90)))
    emblem = Image.new('RGBA', bg.size)
    d = ImageDraw.Draw(emblem)
    # An asymmetric energy crystal with wing-like fins, NOT an existing game logo.
    outline = [(512, 157), (703, 346), (809, 320), (714, 563), (609, 641),
               (512, 847), (415, 641), (310, 563), (215, 320), (321, 346)]
    d.polygon([(x+13, y+24) for x,y in outline], fill=(5, 10, 42, 210))
    d.polygon(outline, fill=(12, 34, 85), outline=(118, 252, 255), width=13)
    d.polygon([(512,180),(683,356),(597,504),(512,787),(426,504),(341,356)], fill=(28,201,230))
    d.polygon([(512,180),(512,787),(426,504),(341,356)], fill=(72,255,229))
    d.polygon([(512,180),(683,356),(597,504),(512,787)], fill=(69,112,252))
    d.polygon([(239,340),(341,376),(410,557),(331,540)], fill=(114,167,255))
    d.polygon([(785,340),(683,376),(614,557),(693,540)], fill=(167,119,255))
    d.line([(342,356),(512,180),(682,356)], fill=(225,255,255), width=10)
    d.polygon([(547,287),(417,502),(502,493),(468,665),(609,443),(525,449)],
              fill=(255,230,125), outline=(255,255,237), width=6)
    glow = emblem.filter(ImageFilter.GaussianBlur(18))
    full = Image.alpha_composite(Image.alpha_composite(bg, glow), emblem)
    full = full.convert('RGB')  # No alpha on launcher/source artwork.
    out = ROOT / 'assets/branding'; out.mkdir(parents=True, exist_ok=True)
    full.save(out/'zerivolt-icon-1024.png', optimize=True)
    # Foreground has safe-zone padding for circular/squircle adaptive masks.
    fg = Image.new('RGBA', (1024,1024))
    small = emblem.resize((760,760), Image.Resampling.LANCZOS)
    fg.alpha_composite(small, (132,132))
    for density, legacy, adaptive in [('mdpi',48,108),('hdpi',72,162),('xhdpi',96,216),
                                      ('xxhdpi',144,324),('xxxhdpi',192,432)]:
        folder = RES/f'mipmap-{density}';folder.mkdir(parents=True, exist_ok=True)
        full.resize((legacy,legacy),Image.Resampling.LANCZOS).save(folder/'ic_launcher.png')
        fg.resize((adaptive,adaptive),Image.Resampling.LANCZOS).save(folder/'ic_launcher_foreground.png')


def validate():
    files = list(RES.glob('mipmap-*/*.png')) + [ROOT/'assets/branding/zerivolt-icon-1024.png']
    for path in files:
        data=path.read_bytes()
        assert data[:8] == b'\x89PNG\r\n\x1a\n',path
        offset=8
        while offset < len(data):
            length=struct.unpack('!I',data[offset:offset+4])[0]
            block=data[offset+4:offset+8+length]
            crc=struct.unpack('!I',data[offset+8+length:offset+12+length])[0]
            assert zlib.crc32(block)&0xffffffff == crc,path
            offset+=length+12
        assert offset == len(data),path
    print('Android icons: PNG CRCs valid; ios/ untouched.')


if __name__ == '__main__':
    if '--check' not in sys.argv:generate()
    validate()
