#!/usr/bin/env python3
"""Original, seamless world-space biome splat atlas for the 384m island."""
from pathlib import Path
import math
import hashlib
import json
from PIL import Image
root=Path(__file__).resolve().parent.parent
names=['grass','dirt','stone']
tiles=[Image.open(root/f'assets/textures/{n}.png').convert('RGB') for n in names]
out=Image.new('RGB',(1024,1024)); px=out.load()
def smooth(a,b,x):
    t=max(0,min(1,(x-a)/(b-a))); return t*t*(3-2*t)
for j in range(1024):
    z=j/1024*384-192
    for i in range(1024):
        x=i/1024*384-192; r=math.hypot(x,z)
        path=abs(z-12-3*math.sin((x+27)*.07))
        dirt=(1-smooth(.7,2.6,path))*(1-smooth(42,52,abs(x+12)))
        # Same 384m world UVs as the GLB; old atlas still assumed a 192m map,
        # so the painted sandy lagoon was displaced to twice its real position.
        lake=math.hypot((x-32)/15,(z+24)/20)
        lagoon_sand=(1-smooth(1.15,1.6,lake))*smooth(18,24,x)
        river_sand=(1-smooth(7,12,abs(z+40)))*(1-smooth(27,39,abs(x+85)))
        winding=(1-smooth(6,11,abs(z+7+7*math.sin(x*.045))))*smooth(-60,-40,x)*(1-smooth(105,135,abs(x)))*smooth(18,30,r)
        sand=max(smooth(138,174,r),lagoon_sand,river_sand,winding)
        rock=smooth(.5,.9,math.sin(x*.062)*math.cos(z*.048))*(1-sand)*.7
        p=[t.getpixel(((i*3)%128,(j*3)%128)) for t in tiles]
        color=[]
        variation=.96+.04*math.sin(x*.19+z*.11)*math.sin(z*.17)
        for c in range(3):
            grass=p[0][c]*[.63,.87,.54][c]
            v=grass*(1-dirt)+p[1][c]*dirt
            v=v*(1-rock)+p[2][c]*rock
            v=v*(1-sand)+[208,195,157][c]*sand
            color.append(round(max(0,min(255,v*variation))))
        px[i,j]=tuple(color)
out.save(root/'assets/textures/terrain.png',optimize=True)
p=root/'assets/game-assets.json'; manifest=json.loads(p.read_text()); manifest['assets/textures/terrain.png']=hashlib.sha256((root/'assets/textures/terrain.png').read_bytes()).hexdigest();p.write_text(json.dumps(manifest,indent=2)+'\n')
