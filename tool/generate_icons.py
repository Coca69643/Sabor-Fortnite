#!/usr/bin/env python3
"""TIMBERFALL original Android artwork. Never modifies ios/ or requires assets.
Regenerate: python3 -m pip install Pillow && python3 tool/generate_icons.py
"""
from pathlib import Path
import struct
import sys
import zlib

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / 'android/app/src/main/res'


def generate():
    from PIL import Image, ImageDraw
    # Original silhouette: wooden shield with a gold felling axe. Flat colors,
    # no blur/glow/gradient; all geometry stays inside adaptive safe zone.
    bg = Image.new('RGBA', (1024,1024), '#329BDF')
    emblem = Image.new('RGBA', bg.size)
    d = ImageDraw.Draw(emblem)
    d.polygon([(324,286),(668,286),(668,542),(496,728),(324,542)], fill='#FFFFFF')
    d.polygon([(358,320),(634,320),(634,528),(496,676),(358,528)], fill='#329BDF')
    # Three white boards make the mark read as timber, not a glowing crystal.
    for x, bottom in [(398,542),(476,606),(554,542)]:
        d.rectangle((x,350,x+39,bottom),fill='#FFFFFF')
    d.polygon([(370,690),(412,714),(672,310),(630,286)], fill='#E8B741')
    d.polygon([(548,276),(650,240),(746,288),(756,392),(674,374),(648,320),(574,328)], fill='#E8B741')
    full=Image.alpha_composite(bg,emblem).convert('RGB')
    out=ROOT/'assets/branding';out.mkdir(parents=True,exist_ok=True)
    full.save(out/'timberfall-icon-1024.png',optimize=True)
    for density,legacy,adaptive in [('mdpi',48,108),('hdpi',72,162),('xhdpi',96,216),('xxhdpi',144,324),('xxxhdpi',192,432)]:
        folder=RES/f'mipmap-{density}';folder.mkdir(parents=True,exist_ok=True)
        full.resize((legacy,legacy),Image.Resampling.LANCZOS).save(folder/'ic_launcher.png')
        emblem.resize((adaptive,adaptive),Image.Resampling.LANCZOS).save(folder/'ic_launcher_foreground.png')


def validate():
    files = list(RES.glob('mipmap-*/*.png')) + [ROOT/'assets/branding/timberfall-icon-1024.png']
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
