#!/usr/bin/env python3
"""Original glTF 2.0 binary models; no downloaded models.
NumPy and trimesh independently validate exported binary geometry.
Canonical heightfield is identical to lib/game/engine/terrain.dart.
"""

import hashlib, json, math, struct, sys
import numpy as np
import trimesh
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets/models"


def smooth(a, b, x):
    t = max(0, min(1, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def elevation(x, z):
    r = math.hypot(x, z)
    h = (
        3.5
        + 3.2 * math.sin(x * 0.045) * math.cos(z * 0.049)
        + 1.8 * math.sin(x * 0.081 + z * 0.035)
    )
    h += 5 * smooth(26, 44, x) * (1 - smooth(8, 32, z))
    river = z + 7 + 7 * math.sin(x * 0.045)
    h -= 3.5 * math.exp(-river * river / 55)
    h *= smooth(10, 22, r)
    village = max(abs(x + 27), abs(z - 12))
    v = smooth(17, 24, village)
    h = h * v + 4 * (1 - v)
    for cx, cz in [(0, -55), (85, 35), (65, 100), (-85, -65)]:
        blend = smooth(29, 39, max(abs(x - cx), abs(z - cz)))
        h = h * blend + 3 * (1 - blend)
    lake = math.hypot((x - 32) / 15, (z + 24) / 20)
    basin = 1 - (1 - smooth(0.72, 1.5, lake)) * smooth(18, 24, x)
    h = -2.4 * (1 - basin) + h * basin
    bank = smooth(2, 10, abs(z + 40))
    reach = 1 - smooth(27, 38, abs(x + 85))
    h = h * (1 - reach * (1 - bank)) - 1.5 * reach * (1 - bank)
    winding = abs(z + 7 + 7 * math.sin(x * 0.045))
    river_blend = (1 - smooth(2, 9, winding)) * (1 - smooth(105, 135, abs(x)))
    carve = (
        river_blend * smooth(18, 30, r) * smooth(17, 25, village) * smooth(-60, -40, x)
    )
    h = h * (1 - carve) - 1.6 * carve
    coast = smooth(138, 174, r)
    return h * (1 - coast) - 3.5 * coast


def height(x, z):
    x0 = math.floor(x / 6) * 6
    z0 = math.floor(z / 6) * 6
    u = (x - x0) / 6
    v = (z - z0) / 6
    a, b, c, d = (
        elevation(x0, z0),
        elevation(x0 + 6, z0),
        elevation(x0, z0 + 6),
        elevation(x0 + 6, z0 + 6),
    )
    return (
        a + (b - a) * u + (c - a) * v
        if u + v <= 1
        else d + (c - d) * (1 - u) + (b - d) * (1 - v)
    )


def norm(v):
    d = math.sqrt(sum(x * x for x in v))
    return tuple(x / d for x in v) if d > 1e-9 else (0, 1, 0)


def add(a, b):
    return tuple(x + y for x, y in zip(a, b))


def sub(a, b):
    return tuple(x - y for x, y in zip(a, b))


def mul(a, k):
    return tuple(x * k for x in a)


def cross(a, b):
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )


class Geo:
    def __init__(self):
        self.p = []
        self.n = []
        self.uv = []
        self.idx = []

    def tri(self, a, b, c, uv=None, normals=None):
        n = norm(cross(sub(b, a), sub(c, a)))
        base = len(self.p) // 3
        for i, p in enumerate((a, b, c)):
            self.p.extend(p)
            self.n.extend(normals[i] if normals else n)
            self.uv.extend(uv[i] if uv else (p[0] * 0.4, p[1] * 0.4))
        self.idx.extend((base, base + 1, base + 2))

    def box(self, p, s):
        x, y, z = p
        w, h, d = s
        v = [
            (x - w / 2, y, z - d / 2),
            (x + w / 2, y, z - d / 2),
            (x + w / 2, y, z + d / 2),
            (x - w / 2, y, z + d / 2),
            (x - w / 2, y + h, z - d / 2),
            (x + w / 2, y + h, z - d / 2),
            (x + w / 2, y + h, z + d / 2),
            (x - w / 2, y + h, z + d / 2),
        ]
        for q in [
            (0, 4, 5, 1),
            (1, 5, 6, 2),
            (2, 6, 7, 3),
            (3, 7, 4, 0),
            (4, 7, 6, 5),
            (0, 1, 2, 3),
        ]:
            self.tri(v[q[0]], v[q[1]], v[q[2]], [(0, 0), (0, 1), (1, 1)])
            self.tri(v[q[0]], v[q[2]], v[q[3]], [(0, 0), (1, 1), (1, 0)])

    def sphere(self, p, r, sides=10, rings=6):
        def vertex(j, i):
            a = math.pi * j / rings
            b = 2 * math.pi * i / sides
            v = (math.sin(a) * math.cos(b), math.cos(a), math.sin(a) * math.sin(b))
            return add(p, tuple(v[k] * r[k] for k in range(3))), norm(
                tuple(v[k] / r[k] for k in range(3))
            )

        for j in range(rings):
            for i in range(sides):
                a, na = vertex(j, i)
                b, nb = vertex(j + 1, i)
                c, nc = vertex(j + 1, i + 1)
                d, nd = vertex(j, i + 1)
                if j < rings - 1:
                    self.tri(
                        a,
                        c,
                        b,
                        [
                            (i / sides, j / rings),
                            ((i + 1) / sides, (j + 1) / rings),
                            (i / sides, (j + 1) / rings),
                        ],
                        [na, nc, nb],
                    )
                if j > 0:
                    self.tri(
                        a,
                        d,
                        c,
                        [
                            (i / sides, j / rings),
                            ((i + 1) / sides, j / rings),
                            ((i + 1) / sides, (j + 1) / rings),
                        ],
                        [na, nd, nc],
                    )

    def capsule(self, a, b, r, sides=8):
        axis = norm(sub(b, a))
        right = norm(cross(axis, (0, 0, 1) if abs(axis[2]) < 0.9 else (1, 0, 0)))
        forward = cross(axis, right)
        for i in range(sides):

            def ring(p, k):
                return add(
                    p,
                    add(
                        mul(right, math.cos(k * 2 * math.pi / sides) * r),
                        mul(forward, math.sin(k * 2 * math.pi / sides) * r),
                    ),
                )

            x, y, z, w = ring(a, i), ring(b, i), ring(b, i + 1), ring(a, i + 1)
            self.tri(x, z, y)
            self.tri(x, w, z)
        self.sphere(a, (r, r, r), sides, 4)
        self.sphere(b, (r, r, r), sides, 4)


class GLB:
    def __init__(self):
        self.data = bytearray()
        self.g = {
            "asset": {
                "version": "2.0",
                "generator": "TIMBERFALL deterministic stdlib modeller 2.1",
            },
            "scene": 0,
            "scenes": [{"nodes": []}],
            "nodes": [],
            "meshes": [],
            "materials": [],
            "bufferViews": [],
            "accessors": [],
            "buffers": [{"byteLength": 0}],
        }

    def view(self, data, target=None):
        while len(self.data) % 4:
            self.data.append(0)
        i = len(self.g["bufferViews"])
        v = {"buffer": 0, "byteOffset": len(self.data), "byteLength": len(data)}
        if target:
            v["target"] = target
        self.g["bufferViews"].append(v)
        self.data.extend(data)
        return i

    def access(self, values, kind, components, code=5126, target=None, bounds=False):
        fmt = {5126: "f", 5123: "H"}[code]
        data = struct.pack("<" + fmt * len(values), *values)
        a = {
            "bufferView": self.view(data, target),
            "componentType": code,
            "count": len(values) // components,
            "type": kind,
        }
        if bounds:
            a.update(
                min=[min(values[k::components]) for k in range(components)],
                max=[max(values[k::components]) for k in range(components)],
            )
        i = len(self.g["accessors"])
        self.g["accessors"].append(a)
        return i

    def material(self, name, color, texture=None, double_sided=False):
        p = {
            "baseColorFactor": [*color, 1],
            "metallicFactor": 0.05,
            "roughnessFactor": 0.88,
        }
        if texture:
            p["baseColorTexture"] = {"index": 0}
            self.g["images"] = [
                {"bufferView": self.view(texture), "mimeType": "image/png"}
            ]
            self.g["samplers"] = [
                {"magFilter": 9729, "minFilter": 9987, "wrapS": 10497, "wrapT": 10497}
            ]
            self.g["textures"] = [{"sampler": 0, "source": 0}]
        self.g["materials"].append(
            {"name": name, "pbrMetallicRoughness": p, "doubleSided": double_sided}
        )
        return len(self.g["materials"]) - 1

    def node(self, name, geo=None, material=0, parent=None, pos=None):
        n = {"name": name}
        if geo and geo.idx:
            m = {
                "name": name,
                "primitives": [
                    {
                        "attributes": {
                            "POSITION": self.access(
                                geo.p, "VEC3", 3, target=34962, bounds=True
                            ),
                            "NORMAL": self.access(geo.n, "VEC3", 3, target=34962),
                            "TEXCOORD_0": self.access(geo.uv, "VEC2", 2, target=34962),
                        },
                        "indices": self.access(geo.idx, "SCALAR", 1, 5123, 34963),
                        "material": material,
                    }
                ],
            }
            n["mesh"] = len(self.g["meshes"])
            self.g["meshes"].append(m)
        if pos:
            n["translation"] = list(pos)
        i = len(self.g["nodes"])
        self.g["nodes"].append(n)
        (
            self.g["scenes"][0]["nodes"]
            if parent is None
            else self.g["nodes"][parent].setdefault("children", [])
        ).append(i)
        return i

    def animation(self, name, channels):
        samplers = []
        tracks = []
        times = self.access([0, 0.25, 0.5, 0.75, 1], "SCALAR", 1, bounds=True)
        for node, axis, angles in channels:
            q = []
            for angle in angles:
                q.extend(
                    [
                        axis[0] * math.sin(angle / 2),
                        axis[1] * math.sin(angle / 2),
                        axis[2] * math.sin(angle / 2),
                        math.cos(angle / 2),
                    ]
                )
            out = self.access(q, "VEC4", 4)
            samplers.append({"input": times, "output": out, "interpolation": "LINEAR"})
            tracks.append(
                {
                    "sampler": len(samplers) - 1,
                    "target": {"node": node, "path": "rotation"},
                }
            )
        self.g.setdefault("animations", []).append(
            {"name": name, "samplers": samplers, "channels": tracks}
        )

    def save(self, name):
        while len(self.data) % 4:
            self.data.append(0)
        self.g["buffers"][0]["byteLength"] = len(self.data)
        j = json.dumps(self.g, separators=(",", ":")).encode()
        j += b" " * ((-len(j)) % 4)
        data = (
            struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(j) + 8 + len(self.data))
            + struct.pack("<II", len(j), 0x4E4F534A)
            + j
            + struct.pack("<II", len(self.data), 0x004E4942)
            + self.data
        )
        (OUT / name).write_bytes(data)


def island():
    g = GLB()
    mat = g.material(
        "organic_biome_atlas",
        (1, 1, 1),
        (ROOT / "assets/textures/terrain.png").read_bytes(),
    )
    for iz in range(8):
        for ix in range(8):
            root = g.node(f"chunk_{ix}_{iz}")
            x0 = -192 + ix * 48
            z0 = -192 + iz * 48
            for lod, step in enumerate([6, 12, 24]):
                geo = Geo()
                for z in range(z0, z0 + 48, step):
                    for x in range(x0, x0 + 48, step):
                        v = [
                            (x, height(x, z), z),
                            (x + step, height(x + step, z), z),
                            (x, height(x, z + step), z + step),
                            (x + step, height(x + step, z + step), z + step),
                        ]
                        for ids in [(0, 2, 1), (3, 1, 2)]:
                            vs = [v[k] for k in ids]
                            uv = [((p[0] + 192) / 384, (p[2] + 192) / 384) for p in vs]
                            ns = [
                                norm(
                                    (
                                        -(
                                            height(p[0] + 3, p[2])
                                            - height(p[0] - 3, p[2])
                                        )
                                        / 6,
                                        1,
                                        -(
                                            height(p[0], p[2] + 3)
                                            - height(p[0], p[2] - 3)
                                        )
                                        / 6,
                                    )
                                )
                                for p in vs
                            ]
                            geo.tri(*vs, uv, ns)
                g.node(f"terrain_{ix}_{iz}_lod{lod}", geo, mat, root)
                skirt = Geo()
                for edge in range(4):
                    for t in range(0, 48, step):
                        ends = [
                            ((x0 + t, z0), (x0 + t + step, z0)),
                            ((x0 + 48, z0 + t), (x0 + 48, z0 + t + step)),
                            ((x0 + 48 - t, z0 + 48), (x0 + 48 - t - step, z0 + 48)),
                            ((x0, z0 + 48 - t), (x0, z0 + 48 - t - step)),
                        ][edge]
                        a, b = [(x, height(x, z), z) for x, z in ends]
                        c = (b[0], b[1] - 10.0, b[2])
                        d = (a[0], a[1] - 10.0, a[2])
                        uv = [
                            ((v[0] + 192) / 384, (v[2] + 192) / 384)
                            for v in [a, b, c, d]
                        ]
                        ns = [
                            norm(
                                (
                                    -(height(v[0] + 3, v[2]) - height(v[0] - 3, v[2]))
                                    / 6,
                                    1,
                                    -(height(v[0], v[2] + 3) - height(v[0], v[2] - 3))
                                    / 6,
                                )
                            )
                            for v in [a, b, c, d]
                        ]
                        skirt.tri(a, b, c, uv[:3], ns[:3])
                        skirt.tri(a, c, d, [uv[0], uv[2], uv[3]], [ns[0], ns[2], ns[3]])
                g.node(f"seam_{ix}_{iz}_lod{lod}", skirt, mat, root)
    water_mat = g.material("inland_water", (0.09, 0.65, 0.76))
    for name, level, bounds, predicate in [
        (
            "LagoonWater",
            -0.55,
            (6, 60, -54, 6),
            lambda x, z: math.hypot((x - 32) / 15, (z + 24) / 20) < 1.65,
        ),
        ("RiverWater", 0.10, (-126, -42, -54, -24), lambda x, z: True),
        (
            "WindingWater",
            -0.55,
            (-138, 138, -30, 12),
            lambda x, z: abs(z + 7 + 7 * math.sin(x * 0.045)) < 14
            and math.hypot(x, z) > 20,
        ),
    ]:
        surface = Geo()
        xa, xb, za, zb = bounds
        for z in range(za, zb, 6):
            for x in range(xa, xb, 6):
                if not predicate(x + 3, z + 3):
                    continue
                vertices = [
                    (x, height(x, z), z),
                    (x + 6, height(x + 6, z), z),
                    (x, height(x, z + 6), z + 6),
                    (x + 6, height(x + 6, z + 6), z + 6),
                ]
                for ids in [(0, 2, 1), (3, 1, 2)]:
                    poly = [vertices[i] for i in ids]
                    clipped = []
                    for i, a in enumerate(poly):
                        b = poly[(i + 1) % 3]
                        inside = a[1] < level
                        other = b[1] < level
                        if inside:
                            clipped.append((a[0], level, a[2]))
                        if inside != other:
                            t = (level - a[1]) / (b[1] - a[1])
                            clipped.append(
                                (
                                    a[0] + t * (b[0] - a[0]),
                                    level,
                                    a[2] + t * (b[2] - a[2]),
                                )
                            )
                    for i in range(1, len(clipped) - 1):
                        surface.tri(clipped[0], clipped[i], clipped[i + 1])
        g.node(name, surface, water_mat)
    roads = Geo()
    nodes = [
        (0, -55),
        (85, 4),
        (85, 35),
        (85, 75),
        (65, 75),
        (65, 100),
        (0, 20),
        (-85, -22),
        (-85, -40),
        (-85, -65),
        (0, -55),
    ]
    for (ax, az), (bx, bz) in zip(nodes, nodes[1:]):
        dx, dz = bx - ax, bz - az
        length = math.hypot(dx, dz)
        nx, nz = -dz / length * 2.5, dx / length * 2.5
        count = math.ceil(length / 2)
        for i in range(count):
            points = []
            for t, side in [
                (i / count, -1),
                (i / count, 1),
                ((i + 1) / count, -1),
                ((i + 1) / count, 1),
            ]:
                x, z = ax + dx * t + nx * side, az + dz * t + nz * side
                road_y = height(x, z)
                if abs(x + 85) <= 2.6 and -56 <= z <= -24:
                    # Connect to the physical bridge deck rather than diving into the river.
                    rise = smooth(-56, -52, z) * (1 - smooth(-28, -24, z))
                    road_y = max(road_y, 3 + 1.2 * rise)
                if abs(x + 85) <= 2.6 and -24 <= z <= -20:
                    road_y = max(road_y, 2.2 + (-20 - z) / 4 * 0.8)
                points.append((x, road_y + 0.06, z))
            roads.tri(points[0], points[2], points[1])
            roads.tri(points[3], points[1], points[2])
    g.node("Roads", roads, g.material("road_sand", (0.65, 0.57, 0.41)))
    tuft_mat = g.material("meadow_tuft", (0.29, 0.58, 0.22), double_sided=True)
    flower_mat = g.material("wildflower", (0.94, 0.76, 0.24), double_sided=True)
    veg_near = Geo()
    veg_far = Geo()
    pois = [(-27, 12), (-30, -29), (0, 22), (32, -24), (0, -55), (85, 35), (65, 100), (-85, -65)]
    for i in range(920):
        # Golden-angle deterministic meadow distribution across the island.
        ang = i * 2.3999632297
        rad = 11.0 + 132.0 * math.sqrt((i + 0.5) / 920.0)
        vx = math.cos(ang) * rad
        vz = math.sin(ang) * rad
        vy = height(vx, vz)
        if vy < 0.85:
            continue
        if any(max(abs(vx - px), abs(vz - pz)) < 19 for px, pz in pois):
            continue
        if abs(vz - 12 - 3 * math.sin((vx + 27) * 0.07)) < 4.0:
            continue
        target = veg_near if rad < 88 else veg_far
        h_blade = 0.52 + (i % 5) * 0.09
        w_blade = 0.34 + (i % 3) * 0.07
        for rot in (0.35 + (i % 7) * 0.2, 1.92 + (i % 7) * 0.2):
            dx, dz = math.cos(rot) * w_blade, math.sin(rot) * w_blade
            a = (vx - dx, vy - 0.04, vz - dz)
            b = (vx + dx, vy - 0.04, vz + dz)
            c = (vx + dx * 0.65, vy + h_blade, vz + dz * 0.65)
            d = (vx - dx * 0.65, vy + h_blade, vz - dz * 0.65)
            up = [(0, 1, 0), (0, 1, 0), (0, 1, 0)]
            target.tri(a, b, c, [(0, 0), (1, 0), (1, 1)], up)
            target.tri(a, c, d, [(0, 0), (1, 1), (0, 1)], up)
    flowers = Geo()
    for i in range(260):
        ang = i * 3.883222077
        rad = 14.0 + 110.0 * math.sqrt((i + 0.5) / 260.0)
        vx, vz = math.cos(ang) * rad, math.sin(ang) * rad
        vy = height(vx, vz)
        if vy < 1.1 or any(max(abs(vx - px), abs(vz - pz)) < 20 for px, pz in pois):
            continue
        flowers.sphere((vx, vy + 0.32, vz), (0.24, 0.16, 0.24), 5, 3)
    g.node("VegNear", veg_near, tuft_mat)
    g.node("VegFar", veg_far, tuft_mat)
    g.node("VegFlowers", flowers, flower_mat)
    g.save("island_world.glb")


def character():
    g = GLB()
    fabric = g.material("armor", (0.35, 0.43, 0.28))
    cargo = g.material("cargo_fabric", (0.10, 0.19, 0.24))
    gloves = g.material("reinforced_gloves", (0.07, 0.11, 0.14))
    shirt = g.material("undershirt", (0.09, 0.20, 0.30))
    webbing = g.material("webbing", (0.18, 0.24, 0.21))
    trim = g.material("reflective_trim", (0.82, 0.74, 0.35))
    dark = g.material("boots", (0.14, 0.19, 0.17))
    skin = g.material("skin", (0.65, 0.46, 0.31))
    visor = g.material("visor", (0.18, 0.39, 0.43))
    root = g.node("character")
    pelvis = g.node("pelvis", parent=root, pos=(0, 0.92, 0))
    geo = Geo()
    geo.sphere((0, 0, 0), (0.25, 0.18, 0.18))
    g.node("hips_mesh", geo, dark, pelvis)
    chest = g.node("chest", parent=pelvis, pos=(0, 0.28, 0))
    geo = Geo()
    geo.sphere((0, 0.14, 0), (0.33, 0.33, 0.21))
    geo.box((0, 0.05, 0), (0.60, 0.44, 0.40))
    g.node("vest", geo, fabric, chest)
    geo = Geo()
    geo.box((0, 0.35, 0.08), (0.36, 0.13, 0.28))
    g.node("shirt_collar", geo, shirt, chest)
    geo = Geo()
    for x in [-0.22, 0.22]:
        geo.box((x, 0.12, 0.235), (0.13, 0.33, 0.065))
        geo.box((x, 0.12, -0.27), (0.075, 0.51, 0.08))
    geo.box((0, -0.02, 0.23), (0.5, 0.07, 0.075))
    g.node("tactical_webbing", geo, webbing, chest)
    geo = Geo()
    for x in [-0.16, 0, 0.16]:
        geo.box((x, -0.045, 0.285), (0.12, 0.18, 0.085))
    geo.box((0, 0.24, 0.235), (0.045, 0.09, 0.025))
    g.node("vest_pouches", geo, trim, chest)
    geo = Geo()
    geo.sphere((0, 0.17, -0.24), (0.22, 0.29, 0.14))
    g.node("backpack", geo, fabric, chest)
    head = g.node("head", parent=chest, pos=(0, 0.62, 0))
    geo = Geo()
    geo.sphere((0, 0, 0), (0.205, 0.245, 0.2))
    g.node("face", geo, skin, head)
    geo = Geo()
    geo.sphere((0, 0.1, -0.025), (0.24, 0.2, 0.24))
    g.node("helmet", geo, fabric, head)
    geo = Geo()
    geo.sphere((0, 0.03, 0.18), (0.18, 0.07, 0.045))
    g.node("visor_mesh", geo, visor, head)
    thighs = []
    knees = []
    for side, label in [(-1, "left"), (1, "right")]:
        upper = g.node(label + "_thigh", parent=pelvis, pos=(side * 0.16, -0.04, 0))
        geo = Geo()
        geo.capsule((0, -0.03, 0), (0, -0.35, 0), 0.115)
        geo.box((side * 0.10, -0.22, 0.025), (0.10, 0.16, 0.18))
        g.node(label + "_thigh_mesh", geo, cargo, upper)
        thighs.append(upper)
        lower = g.node(label + "_knee", parent=upper, pos=(0, -0.37, 0))
        geo = Geo()
        geo.capsule((0, 0, 0), (0, -0.34, 0), 0.09)
        g.node(label + "_shin", geo, cargo, lower)
        geo = Geo()
        geo.box((0, -0.08, 0.09), (0.15, 0.17, 0.055))
        g.node(label + "_kneepad", geo, dark, lower)
        knees.append(lower)
        geo = Geo()
        geo.sphere((0, -0.42, 0.055), (0.105, 0.09, 0.19))
        g.node(label + "_boot", geo, dark, lower)
    # Arms are modelled to shared, measured grip points; weapon is chest-mounted.
    # Both hands, weapon and arms inherit chest recoil, so grips cannot drift apart.
    upper_arms = []
    elbows = []
    for label, shoulder, elbow, hand in [
        ("right", (0.31, 0.29, 0.01), (0.44, -0.22, 0.10), (0.20, -0.065, 0.50)),
        ("left", (-0.31, 0.29, 0.01), (-0.35, -0.23, 0.41), (0.20, -0.080, 0.81)),
    ]:
        arm = g.node(label + "_upper_arm", parent=chest, pos=shoulder)
        geo = Geo()
        geo.capsule((0, 0, 0), sub(elbow, shoulder), 0.095)
        g.node(label + "_upper_mesh", geo, fabric, arm)
        pad = Geo()
        pad.box((0, -0.035, 0), (0.18, 0.14, 0.20))
        g.node(label + "_shoulderpad", pad, fabric, arm)
        fore = g.node(label + "_elbow", parent=arm, pos=sub(elbow, shoulder))
        geo = Geo()
        geo.capsule((0, 0, 0), sub(hand, elbow), 0.062)
        geo.sphere(sub(hand, elbow), (0.065, 0.065, 0.075))
        g.node(label + "_fore_mesh", geo, gloves, fore)
        upper_arms.append(arm)
        elbows.append(fore)
    geo = Geo()
    geo.box((0, 0.21, -0.29), (0.34, 0.36, 0.20))
    geo.box((0, 0.0, -0.29), (0.28, 0.12, 0.18))
    g.node("pack_pockets", geo, webbing, chest)
    g.node("weapon_socket", parent=chest, pos=(0.20, 0.08, 0.47))
    wing = g.node("glider", parent=root)
    geo = Geo()
    for i in range(12):
        x = -2.2 + i * 0.3667
        y = 3.7 - x * x * 0.09
        xx = x + 0.3667
        yy = 3.7 - xx * xx * 0.09
        geo.tri((x, y, -0.4), (xx, yy, 0.9), (xx, yy, -0.4))
        geo.tri((x, y, -0.4), (x, y, 0.9), (xx, yy, 0.9))
    for side in [-1, 1]:
        geo.capsule((side * 0.3, 1.5, 0.2), (side * 1.8, 3.4, 0.1), 0.012, 5)
    g.node("canopy", geo, fabric, wing)
    g.animation(
        "Idle",
        [
            (chest, (1, 0, 0), [0.0, 0.03, 0.0, -0.02, 0.0]),
            (head, (0, 1, 0), [0.0, 0.12, 0.0, -0.12, 0.0]),
            (upper_arms[0], (1, 0, 0), [0.0, 0.025, 0.0, -0.02, 0.0]),
            (upper_arms[1], (1, 0, 0), [0.0, 0.025, 0.0, -0.02, 0.0]),
        ],
    )
    g.animation(
        "Walk",
        [
            (thighs[0], (1, 0, 0), [-0.38, 0.0, 0.38, 0.0, -0.38]),
            (thighs[1], (1, 0, 0), [0.38, 0.0, -0.38, 0.0, 0.38]),
            (knees[0], (1, 0, 0), [0.35, 0.05, 0.0, 0.18, 0.35]),
            (knees[1], (1, 0, 0), [0.0, 0.18, 0.35, 0.05, 0.0]),
            (chest, (0, 1, 0), [-0.05, 0.0, 0.05, 0.0, -0.05]),
        ],
    )
    g.animation(
        "Run",
        [
            (thighs[0], (1, 0, 0), [-0.68, 0.0, 0.68, 0.0, -0.68]),
            (thighs[1], (1, 0, 0), [0.68, 0.0, -0.68, 0.0, 0.68]),
            (knees[0], (1, 0, 0), [0.65, 0.05, 0.0, 0.32, 0.65]),
            (knees[1], (1, 0, 0), [0.0, 0.32, 0.65, 0.05, 0.0]),
            (chest, (1, 0, 0), [0.12, 0.15, 0.12, 0.15, 0.12]),
        ],
    )
    g.animation(
        "Jump",
        [
            (thighs[0], (1, 0, 0), [0.0, -0.35, -0.62, -0.30, 0.0]),
            (thighs[1], (1, 0, 0), [0.0, -0.20, -0.42, -0.20, 0.0]),
            (knees[0], (1, 0, 0), [0.0, 0.52, 0.98, 0.48, 0.0]),
            (knees[1], (1, 0, 0), [0.0, 0.42, 0.78, 0.38, 0.0]),
        ],
    )
    g.animation(
        "Glide",
        [
            (thighs[0], (1, 0, 0), [0.22, 0.28, 0.22, 0.16, 0.22]),
            (thighs[1], (1, 0, 0), [0.22, 0.16, 0.22, 0.28, 0.22]),
            (upper_arms[0], (0, 0, 1), [0.68, 0.72, 0.68, 0.64, 0.68]),
            (upper_arms[1], (0, 0, 1), [-0.68, -0.64, -0.68, -0.72, -0.68]),
        ],
    )
    g.animation(
        "Crouch",
        [
            (thighs[0], (1, 0, 0), [-0.58, -0.56, -0.58, -0.60, -0.58]),
            (thighs[1], (1, 0, 0), [-0.58, -0.60, -0.58, -0.56, -0.58]),
            (knees[0], (1, 0, 0), [0.92, 0.90, 0.92, 0.94, 0.92]),
            (knees[1], (1, 0, 0), [0.92, 0.94, 0.92, 0.90, 0.92]),
            (chest, (1, 0, 0), [0.18, 0.19, 0.18, 0.17, 0.18]),
        ],
    )
    g.animation(
        "Aim",
        [
            (chest, (0, 1, 0), [0.12, 0.12, 0.12, 0.12, 0.12]),
            (head, (1, 0, 0), [-0.06, -0.06, -0.06, -0.06, -0.06]),
            (upper_arms[0], (1, 0, 0), [-0.14, -0.14, -0.14, -0.14, -0.14]),
            (upper_arms[1], (1, 0, 0), [-0.14, -0.14, -0.14, -0.14, -0.14]),
        ],
    )
    g.animation(
        "Shoot",
        [
            (chest, (1, 0, 0), [-0.14, -0.06, -0.02, 0.0, 0.0]),
            (upper_arms[0], (1, 0, 0), [-0.22, -0.10, -0.03, 0.0, 0.0]),
            (upper_arms[1], (1, 0, 0), [-0.22, -0.10, -0.03, 0.0, 0.0]),
        ],
    )
    g.animation(
        "Reload",
        [
            (upper_arms[1], (1, 0, 0), [0.0, 0.48, 0.62, 0.30, 0.0]),
            (elbows[1], (1, 0, 0), [0.0, -0.55, -0.70, -0.35, 0.0]),
            (chest, (0, 0, 1), [0.0, 0.08, 0.10, 0.05, 0.0]),
        ],
    )
    g.animation(
        "Hurt",
        [
            (chest, (1, 0, 0), [-0.28, -0.18, -0.08, -0.02, 0.0]),
            (head, (1, 0, 0), [-0.22, -0.14, -0.05, 0.0, 0.0]),
        ],
    )
    g.animation(
        "Death",
        [
            (pelvis, (1, 0, 0), [0.0, -0.45, -0.95, -1.35, -1.48]),
            (knees[0], (1, 0, 0), [0.0, 0.25, 0.45, 0.30, 0.15]),
            (knees[1], (1, 0, 0), [0.0, 0.20, 0.38, 0.25, 0.10]),
        ],
    )
    g.animation(
        "Harvest",
        [
            (upper_arms[0], (1, 0, 0), [-0.75, -0.15, 0.55, 0.0, -0.75]),
            (upper_arms[1], (1, 0, 0), [-0.65, -0.10, 0.48, 0.0, -0.65]),
            (chest, (1, 0, 0), [-0.12, 0.0, 0.20, 0.05, -0.12]),
        ],
    )
    g.animation(
        "Build",
        [
            (upper_arms[0], (1, 0, 0), [0.22, 0.32, 0.20, 0.28, 0.22]),
            (upper_arms[1], (0, 1, 0), [-0.18, 0.18, -0.18, 0.18, -0.18]),
        ],
    )
    g.animation(
        "Heal",
        [
            (upper_arms[0], (1, 0, 0), [0.45, 0.52, 0.45, 0.52, 0.45]),
            (upper_arms[1], (1, 0, 0), [0.45, 0.52, 0.45, 0.52, 0.45]),
            (head, (1, 0, 0), [0.16, 0.20, 0.16, 0.20, 0.16]),
        ],
    )
    g.save("character_rig.glb")


def props():
    g = GLB()
    wood = g.material("wood", (0.43, 0.28, 0.15))
    plaster = g.material("plaster", (0.91, 0.85, 0.67))
    green = g.material("foliage", (0.22, 0.4, 0.14))
    stone = g.material("stone", (0.47, 0.46, 0.4))
    roof = g.material("roof", (0.78, 0.22, 0.13))
    gold = g.material("chest_gold", (1.0, 0.70, 0.12))
    for low in [False, True]:
        root = g.node("TreeLow" if low else "Tree")
        geo = Geo()
        geo.capsule((0, 0, 0), (0.12, 4, 0), 0.26, 6)
        g.node("trunk", geo, wood, root)
        geo = Geo()
        for p, r in [
            ((0, 4.5, 0), (2.1, 1.5, 1.9)),
            ((0.5, 5.9, 0.2), (1.9, 1.65, 1.85)),
            ((1.1, 4.7, -0.5), (1.65, 1.4, 1.55)),
            ((-0.5, 5.8, -0.7), (1.7, 1.5, 1.7)),
            ((-0.8, 5.0, 0.4), (1.5, 1.25, 1.6)),
        ]:
            geo.sphere(p, r, 6 if low else 9, 3 if low else 5)
        g.node("crown", geo, green, root)
    geo = Geo()
    # Ground-seated boulder: every vertex has y >= 0.0 so base rests on terrain.
    geo.sphere((0, 0.85, 0), (1.4, 0.85, 1.2), 7, 4)
    g.node("Rock", geo, stone)
    geo = Geo()
    geo.box((0, 0, 0), (1, 0.55, 0.75))
    geo.sphere((0, 0.55, 0), (0.5, 0.22, 0.37), 8, 3)
    chest = g.node("Chest")
    g.node("golden_lid", geo, gold, chest)
    bands = Geo()
    for x in [-0.34, 0.34]:
        bands.box((x, 0, 0), (0.055, 0.65, 0.79))
    bands.box((0, 0.22, 0.405), (0.18, 0.19, 0.06))
    g.node("chest_bands", bands, g.material("chest_trim", (0.24, 0.36, 0.42)), chest)
    geo = Geo()
    geo.box((0, 0, 0), (1.5, 0.15, 1.5))
    geo.sphere((0, 0.18, 0), (0.6, 0.15, 0.6), 10, 3)
    g.node("JumpPad", geo, green)
    geo = Geo()
    geo.sphere((0, 1.2, 0), (0.7, 1.1, 0.16), 12, 6)
    g.node("Rift", geo, g.material("rift", (0.29, 0.58, 0.66)))
    # Templates for explorable architecture: separate walls leave a real doorway.
    root = g.node("House")
    geo = Geo()
    for x in [-3, 3]:
        geo.box((x, 0, 0), (0.4, 1, 8))
        geo.box((x, 2.3, 0), (0.4, 0.9, 8))
        for z in [-2.4, 2.4]:
            geo.box((x, 1, z), (0.4, 1.3, 3.2))
    geo.box((0, 0, 4), (6, 3.2, 0.4))
    for x in [-1.9, 1.9]:
        geo.box((x, 0, -4), (2.2, 3.2, 0.4))
    geo.box((0, 2.3, -4), (1.6, 0.9, 0.4))
    g.node("walls", geo, plaster, root)
    geo = Geo()
    geo.tri((-3.3, 3.2, -4.3), (0, 4.8, 4.3), (0, 4.8, -4.3))
    geo.tri((-3.3, 3.2, -4.3), (-3.3, 3.2, 4.3), (0, 4.8, 4.3))
    geo.tri((0, 4.8, -4.3), (0, 4.8, 4.3), (3.3, 3.2, 4.3))
    geo.tri((0, 4.8, -4.3), (3.3, 3.2, 4.3), (3.3, 3.2, -4.3))
    g.node("roof", geo, roof, root)
    geo = Geo()
    for x in [-4, 4]:
        for z in [-2, 2]:
            geo.capsule((x, -5, z), (x, 7, z), 0.2, 6)
    geo.box((0, 6.5, 0), (8.4, 0.25, 4.8))
    geo.box((0, 8.7, 0), (8.6, 0.2, 5))
    tower = g.node("Watchtower")
    g.node("tower_posts_decks", geo, wood, tower)
    rails = Geo()
    for z in [-2.2, 2.2]:
        rails.box((0, 7.35, z), (8.3, 0.12, 0.12))
        for x in [-4, -2, 0, 2, 4]:
            rails.box((x, 6.75, z), (0.10, 0.7, 0.10))
    g.node("tower_rails", rails, g.material("tower_paint", (0.84, 0.88, 0.76)), tower)
    geo = Geo()
    for i in range(25):
        geo.box((0, 0, -12 + i), (3, 0.2, 0.9))
    g.node("Bridge", geo, wood)
    trim = g.material("painted_trim", (0.16, 0.48, 0.61))
    geo = Geo()
    geo.box((0, 0, 0), (1, 1, 1))
    g.node("PlasterWall", geo, plaster)
    for label, color in [("Red", (0.83, 0.25, 0.16)), ("Blue", (0.13, 0.40, 0.66))]:
        tile = g.material("tile_" + label.lower(), color)
        geo = Geo()
        # Normalized wedge exactly follows physics ramp. Tile courses remain on
        # the slope, not coplanar overlays that cause Z-fighting.
        a, b, c, d, e, f = (
            (-0.5, 0, -0.5),
            (0.5, 0, -0.5),
            (-0.5, 1, 0.5),
            (0.5, 1, 0.5),
            (-0.5, 0, 0.5),
            (0.5, 0, 0.5),
        )
        for face in [
            (a, c, b),
            (b, c, d),
            (a, e, c),
            (b, d, f),
            (c, e, f),
            (c, f, d),
            (a, b, f),
            (a, f, e),
        ]:
            geo.tri(*face)
        g.node("Roof" + label, geo, tile)
    # Facade frames surround actual voids in collision walls. No painted opaque
    # window cards. Ground-floor front door is 1.6m clear width, 2.3m tall.
    facade = Geo()
    for x in [-0.86, 0.86]:
        facade.box((x, 0, -4.24), (0.12, 2.42, 0.13))
    facade.box((0, 2.3, -4.24), (1.84, 0.12, 0.13))
    for x in [-3.23, 3.23]:
        for z in [-0.86, 0.86]:
            facade.box((x, 1.0, z), (0.13, 1.38, 0.12))
        for y in [1.0, 2.3]:
            facade.box((x, y, 0), (0.16, 0.10, 1.84))
        facade.box((x, 0.93, 0), (0.40, 0.12, 2.02))
    g.node("HouseFrames", facade, trim)
    # Lobby pedestal: two matte circular stone tiers plus a thin turquoise ring.
    pedestal = g.node("Pedestal")
    for name, radius, y, color in [
        ("plinth", 1.0, -0.16, (0.25, 0.38, 0.43)),
        ("deck", 0.91, 0.0, (0.76, 0.85, 0.82)),
        ("inlay", 0.94, -0.09, (0.18, 0.78, 0.80)),
    ]:
        mat = g.material(name, color)
        geo = Geo()
        for i in range(48):
            a = i * math.tau / 48
            b = (i + 1) * math.tau / 48
            p = (radius * math.cos(a), y, radius * math.sin(a))
            q = (radius * math.cos(b), y, radius * math.sin(b))
            geo.tri((0, y, 0), q, p)
            lowp = (p[0], y - 0.06, p[2])
            lowq = (q[0], y - 0.06, q[2])
            geo.tri(p, q, lowq)
            geo.tri(p, lowq, lowp)
        g.node(name, geo, mat, pedestal)
    distant = Geo()
    for z in range(-192, 192, 24):
        for x in range(-192, 192, 24):
            a, b, c, d = [
                (xx, height(xx, zz), zz)
                for xx, zz in [(x, z), (x + 24, z), (x, z + 24), (x + 24, z + 24)]
            ]
            distant.tri(a, c, b)
            distant.tri(d, b, c)
    g.node("CampIsland", distant, g.material("distant_green", (0.26, 0.48, 0.32)))
    camp = Geo()
    camp.box((0, -0.2, 0), (16, 0.3, 12))
    for x in [-7, 7]:
        camp.box((x, 0.65, -4), (0.2, 1.5, 0.2))
    camp.box((0, 1.2, -4), (14, 0.12, 0.12))
    g.node("CampDeck", camp, wood)
    clouds = Geo()
    for x, y, z in [(-12, 7, -18), (10, 9, -22), (-4, 10, -30)]:
        for dx in [-2, 0, 2]:
            clouds.sphere((x + dx, y, z), (2.5, 0.65, 1), 8, 3)
    g.node("CampClouds", clouds, g.material("warm_cloud", (0.96, 0.94, 0.83)))
    water = g.material("ocean_water", (0.12, 0.72, 0.83))
    geo = Geo()
    geo.box((0, 0, 0), (1, 1, 1))
    g.node("Water", geo, water)
    for name, color in [
        ("BarnWood", (0.72, 0.24, 0.16)),
        ("RiftMetal", (0.36, 0.50, 0.60)),
        ("HayBale", (0.90, 0.71, 0.24)),
    ]:
        geo = Geo()
        # Base pivot strictly at y = 0.0 so vertical scaling never floats pieces!
        geo.box((0, 0.0, 0), (1, 1, 1))
        if name == "BarnWood":
            for y in [0.16, 0.36, 0.56, 0.76, 0.94]:
                geo.box((0, y, -0.506), (1.01, 0.02, 0.02))
                geo.box((0, y, 0.506), (1.01, 0.02, 0.02))
        if name == "HayBale":
            for x in [-0.26, 0.26]:
                geo.box((x, 0.0, 0), (0.04, 1.01, 1.02))
        g.node(name, geo, g.material(name.lower(), color))
    geo = Geo()
    for i in range(20):
        a, b = i * math.tau / 20, (i + 1) * math.tau / 20
        p, q = (0.5 * math.cos(a), 0, 0.5 * math.sin(a)), (
            0.5 * math.cos(b),
            0,
            0.5 * math.sin(b),
        )
        up, uq = (p[0], 1, p[2]), (q[0], 1, q[2])
        geo.tri(p, up, uq)
        geo.tri(p, uq, q)
        geo.tri((0, 1.12, 0), uq, up)
    g.node("Silo", geo, g.material("silo", (0.70, 0.75, 0.77)))
    geo = Geo()
    for x in [-0.47, 0.47]:
        geo.box((x, 0.0, 0), (0.06, 1, 0.8))
    for y in [0.32, 0.74]:
        geo.box((0, y, 0), (1, 0.09, 0.3))
    g.node("Fence", geo, wood)
    geo = Geo()
    for i in range(20):
        top = (i + 1) / 20
        geo.box((0, 0.0, -0.5 + (i + 0.5) / 20), (1, top, 1 / 20))
    g.node("Stairs", geo, wood)
    # Frame geometry surrounds the physical door/window voids of the six city houses.
    frames = Geo()
    for level in [0, 3.4]:
        for x in [-1.04, 1.04]:
            frames.box((x, level, -6.19), (0.10, 2.5, 0.10))
        frames.box((0, level + 2.52, -6.19), (2.2, 0.10, 0.10))
        for x in [-5.19, 5.19]:
            for z in [-2.5, 2.5]:
                frames.box((x, level + 0.9, z), (0.13, 1.45, 0.13))
            for y in [0.9, 2.3]:
                frames.box((x, level + y, 0), (0.18, 0.11, 5.15))
    for x in [-5.2, 5.2]:
        for z in [-6.16, 6.16]:
            frames.box((x, 0, z), (0.16, 6.4, 0.16))
    for y in [0.12, 3.27]:
        frames.box((0, y, -6.18), (10.45, 0.12, 0.16))
        frames.box((0, y, 6.18), (10.45, 0.12, 0.16))
    g.node("CityFrames", frames, g.material("city_wood_beams", (0.25, 0.36, 0.42)))
    lattice = Geo()
    for x in [-4, 4]:
        for y in [0, 4, 8]:
            lattice.capsule((x, y, -4), (x, y + 4, 4), 0.065, 5)
            lattice.capsule((x, y, 4), (x, y + 4, -4), 0.065, 5)
    g.node("RiftBraces", lattice, g.material("brushed_steel", (0.38, 0.52, 0.58)))
    barn_trim = Geo()
    # White/cream painted timber trim, doorway jambs, hayloft window & gable beams for barns (16x8x22).
    for x in [-8.08, 8.08]:
        for z in [-11.06, 0.0, 11.06]:
            barn_trim.box((x, 0.0, z), (0.22, 7.95, 0.22))
        for z in [-5.5, 5.5]:
            barn_trim.box((x, 3.8, z), (0.24, 1.8, 2.2))
    for x in [-3.05, 3.05]:
        barn_trim.box((x, 0.0, -11.12), (0.22, 5.2, 0.22))
    barn_trim.box((0, 5.1, -11.12), (6.3, 0.24, 0.22))
    barn_trim.box((0, 5.8, -11.12), (2.4, 1.7, 0.20))
    barn_trim.box((0, 7.85, -11.10), (16.3, 0.18, 0.22))
    barn_trim.box((0, 7.85, 11.10), (16.3, 0.18, 0.22))
    g.node("BarnFrames", barn_trim, g.material("barn_cream_trim", (0.94, 0.90, 0.80)))
    shadow = Geo()
    for i in range(16):
        a, b = i * math.tau / 16, (i + 1) * math.tau / 16
        c0 = (0.0, 0.03, 0.0)
        p1 = (math.cos(a), 0.03, math.sin(a))
        p2 = (math.cos(b), 0.03, math.sin(b))
        uv0 = (0.5, 0.5)
        uv1 = (0.5 + 0.5 * math.cos(a), 0.5 + 0.5 * math.sin(a))
        uv2 = (0.5 + 0.5 * math.cos(b), 0.5 + 0.5 * math.sin(b))
        shadow.tri(c0, p2, p1, [uv0, uv2, uv1], [(0, 1, 0), (0, 1, 0), (0, 1, 0)])
    g.node("ShadowDisc", shadow, g.material("contact_shadow", (0.05, 0.08, 0.10)))
    g.save("environment_props.glb")


def weapons():
    g = GLB()
    metal = g.material("steel", (0.22, 0.27, 0.26))
    wood = g.material("stock", (0.43, 0.3, 0.18))
    cloth = g.material("medical", (0.34, 0.54, 0.34))
    for name in [
        "Extractor",
        "Rifle",
        "Shotgun",
        "Sniper",
        "Grenade",
        "Medkit",
        "Wall",
        "WallDoor",
        "Ramp",
        "Floor",
    ]:
        geo = Geo()
        material = metal
        if name == "Extractor":
            geo.capsule((0, 0, -0.25), (0, 0, 0.6), 0.035)
            geo.box((0, -0.06, 0.6), (0.64, 0.12, 0.14))
        elif name in ["Rifle", "Shotgun", "Sniper"]:
            geo.box((0, 0, -0.2), (0.13, 0.15, 0.23))
            # Continuous receiver overlaps stock, barrel and foregrip.
            geo.box((0, -0.02, 0.1), (0.15, 0.15, 0.5))
            geo.capsule(
                (0, 0.06, 0.25), (0, 0.06, 0.92 if name == "Sniper" else 0.65), 0.025
            )
            geo.box((0, -0.15, 0.03), (0.08, 0.16, 0.1))
            geo.box((0, -0.10, 0.28), (0.14, 0.1, 0.23))
            if name == "Rifle":
                geo.box((0, -0.22, 0.13), (0.10, 0.22, 0.15))
            if name == "Shotgun":
                geo.capsule((0.05, 0.06, 0.25), (0.05, 0.06, 0.65), 0.025)
            if name == "Sniper":
                geo.box((0, 0.12, 0.1), (0.05, 0.06, 0.2))
                geo.capsule((0, 0.21, -0.02), (0, 0.21, 0.3), 0.055)
        elif name == "Grenade":
            geo.sphere((0, 0.04, 0), (0.10, 0.13, 0.10), 8, 5)
            geo.box((0, 0.16, 0), (0.04, 0.03, 0.12))
        elif name == "Medkit":
            geo.box((0, 0, 0), (0.3, 0.22, 0.25))
            material = cloth
        elif name == "Wall":
            geo.box((0, 0, 0), (1, 1, 1))
            material = wood
        elif name == "WallDoor":
            # Normalized 1x1x1 wall with central doorway opening [x:-0.22..0.22, y:0..0.75].
            geo.box((-0.36, 0, 0), (0.28, 1.0, 1.0))
            geo.box((0.36, 0, 0), (0.28, 1.0, 1.0))
            geo.box((0, 0.75, 0), (0.44, 0.25, 1.0))
            material = wood
        elif name == "Floor":
            geo.box((0, 0, 0), (1, 1, 1))
            material = wood
        elif name == "Ramp":
            a, b, c, d, e, f = (
                (-0.5, 0, -0.5),
                (0.5, 0, -0.5),
                (-0.5, 1, 0.5),
                (0.5, 1, 0.5),
                (-0.5, 0, 0.5),
                (0.5, 0, 0.5),
            )
            for v in [
                (a, c, b),
                (b, c, d),
                (a, e, c),
                (b, d, f),
                (c, e, f),
                (c, f, d),
                (a, b, f),
                (a, f, e),
            ]:
                geo.tri(*v)
            material = wood
        root = g.node(name, geo, material)
        if name in ["Rifle", "Shotgun", "Sniper", "Extractor"]:
            detail = Geo()
            if name == "Extractor":
                detail.box((0, 0.52, 0), (0.58, 0.08, 0.11))
                detail.box((0.24, 0.47, 0), (0.10, 0.15, 0.10))
            else:
                detail.box((0, 0.12, 0.34), (0.06, 0.045, 0.30))
                detail.box((0.085, 0.045, 0.13), (0.045, 0.055, 0.09))
                for z in [0.30, 0.37, 0.44, 0.51]:
                    detail.box((0, 0.145, z), (0.075, 0.016, 0.023))
                detail.capsule(
                    (0, 0.06, 0.57),
                    (0, 0.06, 0.94 if name == "Sniper" else 0.71),
                    0.035,
                    8,
                )
                if name == "Shotgun":
                    detail.box((0, -0.02, 0.49), (0.19, 0.11, 0.25))
                if name == "Sniper":
                    detail.capsule((0, 0.21, 0.31), (0, 0.21, 0.35), 0.075, 10)
            g.node(
                name + "_steel_detail",
                detail,
                g.material(name + "_steel", (0.44, 0.57, 0.63)),
                root,
            )
    g.save("weapons_and_builds.glb")


def benchmark():
    g = GLB()
    g.material("benchmark", (0.3, 0.55, 0.3))
    geo = Geo()
    for i in range(2500):
        x = (i % 50) * 0.25 - 6.25
        z = (i // 50) * 0.25 - 6.25
        y = math.sin(x) * 0.1
        geo.tri((x, y, z), (x, y, z + 0.25), (x + 0.25, y, z))
        geo.tri((x + 0.25, y, z + 0.25), (x + 0.25, y, z), (x, y, z + 0.25))
    g.node("benchmark_5000", geo)
    g.save("benchmark_5000.glb")


def check():
    files = list(OUT.glob("*.glb"))
    assert len(files) == 5
    result = {}
    for path in files:
        data = path.read_bytes()
        magic, version, size = struct.unpack_from("<III", data)
        assert magic == 0x46546C67 and version == 2 and size == len(data)
        js, typ = struct.unpack_from("<II", data, 12)
        assert typ == 0x4E4F534A
        j = json.loads(data[20 : 20 + js])
        assert j["asset"]["version"] == "2.0"
        off = 20 + js
        bs, bt = struct.unpack_from("<II", data, off)
        assert bt == 0x004E4942 and off + 8 + bs == size
        for view in j["bufferViews"]:
            assert view.get("byteOffset", 0) + view["byteLength"] <= bs
        tris = sum(
            j["accessors"][p["indices"]]["count"] // 3
            for m in j["meshes"]
            for p in m["primitives"]
        )
        assert tris > 0
        if path.name == "benchmark_5000.glb":
            assert tris == 5000
        if path.name == "character_rig.glb":
            expected_anims = {
                "Idle", "Walk", "Run", "Jump", "Glide", "Crouch", "Aim",
                "Shoot", "Reload", "Hurt", "Death", "Harvest", "Build", "Heal",
            }
            assert {a["name"] for a in j["animations"]} == expected_anims
        if path.name in ("environment_props.glb", "weapons_and_builds.glb"):
            grounded_names = {
                "PlasterWall", "RoofRed", "RoofBlue", "BarnWood", "RiftMetal",
                "Silo", "HayBale", "Fence", "Stairs", "JumpPad", "Rock",
                "Wall", "WallDoor", "Ramp", "Floor",
            }
            for node in j["nodes"]:
                if node["name"] in grounded_names and "mesh" in node:
                    acc = j["accessors"][
                        j["meshes"][node["mesh"]]["primitives"][0]["attributes"]["POSITION"]
                    ]
                    min_y = acc["min"][1]
                    assert abs(min_y) <= 0.01, f'{node["name"]} base pivot {min_y} != 0' 
        scene = trimesh.load(path, force="scene")
        assert sum(len(mesh.faces) for mesh in scene.geometry.values()) == tris
        for mesh in scene.geometry.values():
            assert (
                np.isfinite(mesh.vertices).all()
                and np.isfinite(mesh.vertex_normals).all()
            )
            assert np.asarray(mesh.faces).max() < len(mesh.vertices)
        result[path.name] = {
            "bytes": size,
            "triangles_all_LODs": tris,
            "sha256": hashlib.sha256(data).hexdigest(),
        }
    if "--check" not in sys.argv:
        (OUT / "manifest.json").write_text(json.dumps(result, indent=2) + "\n")
    else:
        assert json.loads((OUT / "manifest.json").read_text()) == result
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    OUT.mkdir(exist_ok=True, parents=True)
    if "--check" not in sys.argv:
        island()
        character()
        props()
        weapons()
        benchmark()
    check()
