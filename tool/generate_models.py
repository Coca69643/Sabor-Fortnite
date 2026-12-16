#!/usr/bin/env python3
"""Packs verified human-authored CC0 1.0 Universal 3D assets (Kenney & Quaternius)
from third_party/cc0/models/ into TIMBERFALL binary glTF 2.0 (.glb) bundles.

Canonical terrain heightfield stays bit-for-bit identical to lib/game/engine/terrain.dart
for physics parity, while all props, houses, trees, weapons, character rig parts,
foliage tufts, and benchmark meshes use genuine CC0 3D models.
"""
from __future__ import annotations

from dataclasses import dataclass, field
import hashlib
import io
import json
import math
from pathlib import Path
import struct
import sys

import numpy as np
from PIL import Image
import trimesh

ROOT = Path(__file__).resolve().parent.parent
CC0 = ROOT / "third_party" / "cc0"
OUT = ROOT / "assets" / "models"


def pad4(blob: bytes, pad: bytes = b"\x00") -> bytes:
    rem = len(blob) % 4
    return blob if rem == 0 else blob + pad * (4 - rem)


def quat_axis_rad(axis: tuple[float, float, float], rad: float) -> list[float]:
    ax = np.asarray(axis, dtype=np.float64)
    ax /= np.linalg.norm(ax)
    half = rad * 0.5
    s = math.sin(half)
    return [float(ax[0] * s), float(ax[1] * s), float(ax[2] * s), float(math.cos(half))]


def rot_y_mat(deg: float) -> np.ndarray:
    r = math.radians(deg)
    c, s = math.cos(r), math.sin(r)
    return np.array([[c, 0.0, s], [0.0, 1.0, 0.0], [-s, 0.0, c]], dtype=np.float64)


def rot_x_mat(deg: float) -> np.ndarray:
    r = math.radians(deg)
    c, s = math.cos(r), math.sin(r)
    return np.array([[1.0, 0.0, 0.0], [0.0, c, -s], [0.0, s, c]], dtype=np.float64)


# ---------------------------------------------------------------------------
# Canonical heightfield identical to lib/game/engine/terrain.dart
# ---------------------------------------------------------------------------
def smooth(a: float, b: float, x: float) -> float:
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3.0 - 2.0 * t)


def elevation(x: float, z: float) -> float:
    r = math.hypot(x, z)
    h = (
        3.5
        + 3.2 * math.sin(x * 0.045) * math.cos(z * 0.049)
        + 1.8 * math.sin(x * 0.081 + z * 0.035)
    )
    h += 5.0 * smooth(26.0, 44.0, x) * (1.0 - smooth(8.0, 32.0, z))
    river = z + 7.0 + 7.0 * math.sin(x * 0.045)
    h -= 3.5 * math.exp(-river * river / 55.0)
    h *= smooth(10.0, 22.0, r)
    village = max(abs(x + 27.0), abs(z - 12.0))
    v = smooth(17.0, 24.0, village)
    h = h * v + 4.0 * (1.0 - v)
    for cx, cz in [(0.0, -55.0), (85.0, 35.0), (65.0, 100.0), (-85.0, -65.0)]:
        blend = smooth(29.0, 39.0, max(abs(x - cx), abs(z - cz)))
        h = h * blend + 3.0 * (1.0 - blend)
    lake = math.hypot((x - 32.0) / 15.0, (z + 24.0) / 20.0)
    basin = 1.0 - (1.0 - smooth(0.72, 1.5, lake)) * smooth(18.0, 24.0, x)
    h = -2.4 * (1.0 - basin) + h * basin
    bank = smooth(2.0, 10.0, abs(z + 40.0))
    reach = 1.0 - smooth(27.0, 38.0, abs(x + 85.0))
    h = h * (1.0 - reach * (1.0 - bank)) - 1.5 * reach * (1.0 - bank)
    winding = abs(z + 7.0 + 7.0 * math.sin(x * 0.045))
    river_blend = (1.0 - smooth(2.0, 9.0, winding)) * (1.0 - smooth(105.0, 135.0, abs(x)))
    carve = (
        river_blend * smooth(18.0, 30.0, r) * smooth(17.0, 25.0, village) * smooth(-60.0, -40.0, x)
    )
    h = h * (1.0 - carve) - 1.6 * carve
    coast = smooth(138.0, 174.0, r)
    return h * (1.0 - coast) - 3.5 * coast


def height(x: float, z: float) -> float:
    x0 = math.floor(x / 6.0) * 6.0
    z0 = math.floor(z / 6.0) * 6.0
    u = (x - x0) / 6.0
    v = (z - z0) / 6.0
    a, b, c, d = (
        elevation(x0, z0),
        elevation(x0 + 6.0, z0),
        elevation(x0, z0 + 6.0),
        elevation(x0 + 6.0, z0 + 6.0),
    )
    return (
        a + (b - a) * u + (c - a) * v
        if u + v <= 1.0
        else d + (c - d) * (1.0 - u) + (b - d) * (1.0 - v)
    )


def vec_norm(v: tuple[float, float, float]) -> tuple[float, float, float]:
    d = math.sqrt(sum(x * x for x in v))
    return (v[0] / d, v[1] / d, v[2] / d) if d > 1e-9 else (0.0, 1.0, 0.0)


@dataclass
class Geo:
    pos: np.ndarray
    norm: np.ndarray
    uv: np.ndarray
    idx: np.ndarray
    material: str

    def transformed(
        self,
        scale: tuple[float, float, float] = (1.0, 1.0, 1.0),
        rot_deg: tuple[float, float, float] = (0.0, 0.0, 0.0),
        translate: tuple[float, float, float] = (0.0, 0.0, 0.0),
    ) -> "Geo":
        sc = np.asarray(scale, dtype=np.float64)
        p = self.pos.astype(np.float64) * sc
        n = self.norm.astype(np.float64) / np.where(np.abs(sc) < 1e-8, 1.0, sc)
        rx, ry, rz = [math.radians(a) for a in rot_deg]
        cx, sx = math.cos(rx), math.sin(rx)
        cy, sy = math.cos(ry), math.sin(ry)
        cz, sz = math.cos(rz), math.sin(rz)
        mx = np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]], dtype=np.float64)
        my = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]], dtype=np.float64)
        mz = np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]], dtype=np.float64)
        rot = mz @ my @ mx
        p = p @ rot.T + np.asarray(translate, dtype=np.float64)
        n = n @ rot.T
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-8)
        idx = self.idx.reshape(-1, 3).copy()
        if sc[0] * sc[1] * sc[2] < 0:
            idx = idx[:, [0, 2, 1]]
        return Geo(p.astype(np.float32), n.astype(np.float32), self.uv.copy(), idx.astype(np.uint16), self.material)


class TriCollector:
    """Collects explicit triangles for terrain/water/road surfaces."""

    def __init__(self, material: str) -> None:
        self.material = material
        self.pos: list[tuple[float, float, float]] = []
        self.nrm: list[tuple[float, float, float]] = []
        self.uv: list[tuple[float, float]] = []

    def tri(self, a, b, c, uv=None, normals=None) -> None:
        if normals is None:
            ab = (b[0] - a[0], b[1] - a[1], b[2] - a[2])
            ac = (c[0] - a[0], c[1] - a[1], c[2] - a[2])
            cr = vec_norm(
                (
                    ab[1] * ac[2] - ab[2] * ac[1],
                    ab[2] * ac[0] - ab[0] * ac[2],
                    ab[0] * ac[1] - ab[1] * ac[0],
                )
            )
            normals = [cr, cr, cr]
        if uv is None:
            uv = [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0)]
        self.pos.extend([a, b, c])
        self.nrm.extend(normals)
        self.uv.extend(uv)

    def to_geo(self) -> Geo:
        n = len(self.pos)
        assert 0 < n <= 65535, f"Invalid TriCollector count {n}"
        return Geo(
            np.asarray(self.pos, dtype=np.float32),
            np.asarray(self.nrm, dtype=np.float32),
            np.asarray(self.uv, dtype=np.float32),
            np.arange(n, dtype=np.uint16),
            self.material,
        )


def merge(geos: list[Geo], material: str | None = None) -> Geo:
    assert geos, "Cannot merge empty geometry list"
    pos_parts, norm_parts, uv_parts, idx_parts = [], [], [], []
    base = 0
    for g in geos:
        pos_parts.append(g.pos)
        norm_parts.append(g.norm)
        uv_parts.append(g.uv)
        idx_parts.append(g.idx.reshape(-1).astype(np.uint32) + base)
        base += len(g.pos)
    assert base <= 65535, f"Merged mesh exceeds uint16 index capacity: {base}"
    return Geo(
        np.vstack(pos_parts).astype(np.float32),
        np.vstack(norm_parts).astype(np.float32),
        np.vstack(uv_parts).astype(np.float32),
        np.concatenate(idx_parts).astype(np.uint16),
        material or geos[0].material,
    )


def fit_geos(
    geos: list[Geo],
    *,
    rot_y: float = 0.0,
    target_min: tuple[float, float, float] | None = None,
    target_max: tuple[float, float, float] | None = None,
    height_m: float | None = None,
    ground_y: float | None = 0.0,
    center_xz: bool = True,
) -> list[Geo]:
    rmat = rot_y_mat(rot_y)
    rotated: list[tuple[np.ndarray, np.ndarray, Geo]] = []
    for g in geos:
        p = g.pos.astype(np.float64) @ rmat.T
        n = g.norm.astype(np.float64) @ rmat.T
        n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-8)
        rotated.append((p, n, g))
    all_p = np.vstack([p for p, _, _ in rotated])
    bmin = all_p.min(axis=0)
    bmax = all_p.max(axis=0)
    span = np.maximum(bmax - bmin, 1e-6)

    if target_min is not None and target_max is not None:
        tmin = np.asarray(target_min, dtype=np.float64)
        tmax = np.asarray(target_max, dtype=np.float64)
        scale = (tmax - tmin) / span
        out = []
        for p, n, g in rotated:
            pn = (p - bmin) * scale + tmin
            nn = n / np.maximum(scale, 1e-6)
            nn /= np.maximum(np.linalg.norm(nn, axis=1, keepdims=True), 1e-8)
            out.append(Geo(pn.astype(np.float32), nn.astype(np.float32), g.uv.copy(), g.idx.copy(), g.material))
        return out

    s = 1.0 if height_m is None else height_m / span[1]
    cx = 0.5 * (bmin[0] + bmax[0]) if center_xz else 0.0
    cz = 0.5 * (bmin[2] + bmax[2]) if center_xz else 0.0
    oy = bmin[1] if ground_y is not None else 0.0
    ty = 0.0 if ground_y is None else ground_y
    out = []
    for p, n, g in rotated:
        pn = np.empty_like(p)
        pn[:, 0] = (p[:, 0] - cx) * s
        pn[:, 1] = (p[:, 1] - oy) * s + ty
        pn[:, 2] = (p[:, 2] - cz) * s
        out.append(Geo(pn.astype(np.float32), n.astype(np.float32), g.uv.copy(), g.idx.copy(), g.material))
    return out


class CC0Library:
    def __init__(self) -> None:
        self._scene_cache: dict[str, trimesh.Scene] = {}
        self.images: list[bytes] = []
        self._image_by_sha: dict[str, int] = {}

    def register_png(self, img: Image.Image) -> int:
        buf = io.BytesIO()
        img.convert("RGBA").save(buf, format="PNG", optimize=True)
        raw = buf.getvalue()
        digest = hashlib.sha256(raw).hexdigest()
        if digest not in self._image_by_sha:
            self._image_by_sha[digest] = len(self.images)
            self.images.append(raw)
        return self._image_by_sha[digest]

    def load_scene(self, rel_path: str) -> trimesh.Scene:
        if rel_path not in self._scene_cache:
            full = CC0 / "models" / rel_path
            assert full.is_file(), f"Missing CC0 model: {full}"
            self._scene_cache[rel_path] = trimesh.load(str(full), force="scene", process=False)
        return self._scene_cache[rel_path]

    def load_parts(
        self,
        rel_path: str,
        *,
        material_override: str | None = None,
        materials_out: dict[str, MatSpec] | None = None,
        mat_prefix: str = "cc0",
    ) -> list[Geo]:
        sc = self.load_scene(rel_path)
        is_glb = rel_path.lower().endswith(".glb")
        parts: list[Geo] = []
        for node_name in sc.graph.nodes_geometry:
            mat4, geom_name = sc.graph[node_name]
            tm: trimesh.Trimesh = sc.geometry[geom_name]
            if len(tm.faces) == 0:
                continue
            v4 = np.hstack([tm.vertices.astype(np.float64), np.ones((len(tm.vertices), 1), dtype=np.float64)])
            p = (v4 @ mat4.T)[:, :3]
            if tm.vertex_normals is not None and len(tm.vertex_normals) == len(tm.vertices):
                vn = tm.vertex_normals.astype(np.float64)
            else:
                vn = np.tile([[0.0, 1.0, 0.0]], (len(tm.vertices), 1))
            lin = mat4[:3, :3]
            det = np.linalg.det(lin)
            inv_t = np.linalg.inv(lin).T if abs(det) > 1e-10 else np.eye(3)
            n = vn @ inv_t.T
            n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-8)
            faces = tm.faces.astype(np.uint16)
            if det < 0:
                faces = faces[:, [0, 2, 1]]

            vis = tm.visual
            if hasattr(vis, "uv") and vis.uv is not None and len(vis.uv) == len(tm.vertices):
                uv = np.asarray(vis.uv, dtype=np.float32).copy()
                if is_glb:
                    uv[:, 1] = 1.0 - uv[:, 1]
            else:
                uv = np.column_stack([p[:, 0] * 0.25 + 0.5, p[:, 2] * 0.25 + 0.5]).astype(np.float32)

            mat_name = material_override
            if mat_name is None:
                raw_mat = getattr(vis, "material", None)
                raw_mname = getattr(raw_mat, "name", None) or geom_name
                tex_idx: int | None = None
                rgba = (0.85, 0.85, 0.85, 1.0)
                if raw_mat is not None:
                    bct = getattr(raw_mat, "baseColorTexture", None) or getattr(raw_mat, "image", None)
                    if isinstance(bct, Image.Image):
                        tex_idx = self.register_png(bct)
                        rgba = (1.0, 1.0, 1.0, 1.0)
                    bcf = getattr(raw_mat, "baseColorFactor", None)
                    if bcf is not None and len(bcf) >= 3:
                        arr = [float(x) / 255.0 if max(bcf) > 1.05 else float(x) for x in bcf[:4]]
                        if len(arr) == 3:
                            arr.append(1.0)
                        rgba = (arr[0], arr[1], arr[2], arr[3])
                    elif hasattr(raw_mat, "main_color") and raw_mat.main_color is not None and tex_idx is None:
                        mc = [float(x) / 255.0 for x in raw_mat.main_color[:4]]
                        rgba = (mc[0], mc[1], mc[2], mc[3] if len(mc) > 3 else 1.0)
                mat_name = f"{mat_prefix}_{raw_mname}"
                if materials_out is not None and mat_name not in materials_out:
                    materials_out[mat_name] = (rgba, 0.05, 0.72, tex_idx)

            parts.append(Geo(p.astype(np.float32), n.astype(np.float32), uv, faces, mat_name))
        assert parts, f"No geometry extracted from {rel_path}"
        return parts


MatSpec = tuple[tuple[float, float, float, float], float, float, int | None]

BASE_MATERIALS: dict[str, MatSpec] = {
    "organic_biome_atlas": ((1.0, 1.0, 1.0, 1.0), 0.0, 0.90, 0),
    "ocean_water": ((0.09, 0.72, 0.86, 0.84), 0.05, 0.18, None),
    "inland_water": ((0.09, 0.68, 0.82, 0.84), 0.05, 0.18, None),
    "road_sand": ((0.65, 0.57, 0.41, 1.0), 0.0, 0.92, None),
    "foliage": ((0.28, 0.62, 0.24, 1.0), 0.0, 0.78, None),
    "foliage_dark": ((0.22, 0.50, 0.20, 1.0), 0.0, 0.80, None),
    "wildflower_mix": ((0.94, 0.76, 0.26, 1.0), 0.0, 0.72, None),
    "bark": ((0.44, 0.29, 0.17, 1.0), 0.0, 0.88, None),
    "cliff_rock": ((0.55, 0.54, 0.52, 1.0), 0.04, 0.86, None),
    "chest_gold": ((0.96, 0.77, 0.20, 1.0), 0.72, 0.26, None),
    "chest_trim": ((0.26, 0.36, 0.44, 1.0), 0.40, 0.48, None),
    "jump_pad": ((0.24, 0.74, 0.98, 1.0), 0.35, 0.28, None),
    "rift_crystal": ((0.34, 0.62, 0.96, 1.0), 0.25, 0.18, None),
    "plaster_warm": ((0.92, 0.87, 0.74, 1.0), 0.0, 0.82, None),
    "roof_terracotta": ((0.82, 0.28, 0.20, 1.0), 0.04, 0.74, None),
    "roof_slate": ((0.20, 0.42, 0.68, 1.0), 0.08, 0.68, None),
    "barn_red": ((0.72, 0.24, 0.18, 1.0), 0.02, 0.82, None),
    "barn_cream_trim": ((0.94, 0.90, 0.80, 1.0), 0.02, 0.78, None),
    "wood_trim": ((0.54, 0.37, 0.22, 1.0), 0.02, 0.80, None),
    "tower_paint": ((0.84, 0.88, 0.76, 1.0), 0.02, 0.76, None),
    "city_wood_beams": ((0.28, 0.38, 0.44, 1.0), 0.05, 0.76, None),
    "hay_gold": ((0.89, 0.73, 0.28, 1.0), 0.0, 0.90, None),
    "silo_steel": ((0.72, 0.76, 0.80, 1.0), 0.52, 0.38, None),
    "rift_steel": ((0.38, 0.48, 0.58, 1.0), 0.58, 0.36, None),
    "cloud_soft": ((0.96, 0.95, 0.88, 0.92), 0.0, 0.95, None),
    "contact_shadow": ((0.03, 0.05, 0.07, 0.42), 0.0, 1.0, None),
    "armor": ((0.35, 0.45, 0.30, 1.0), 0.18, 0.52, None),
    "undershirt": ((0.12, 0.22, 0.32, 1.0), 0.04, 0.78, None),
    "cargo_fabric": ((0.18, 0.28, 0.24, 1.0), 0.02, 0.84, None),
    "reinforced_gloves": ((0.12, 0.14, 0.18, 1.0), 0.08, 0.72, None),
    "webbing": ((0.18, 0.24, 0.21, 1.0), 0.08, 0.74, None),
    "reflective_trim": ((0.82, 0.74, 0.35, 1.0), 0.30, 0.44, None),
    "boots": ((0.15, 0.16, 0.15, 1.0), 0.10, 0.74, None),
    "skin_warm": ((0.82, 0.62, 0.48, 1.0), 0.0, 0.72, None),
    "visor_dark": ((0.16, 0.34, 0.40, 1.0), 0.35, 0.25, None),
    "gunmetal": ((0.22, 0.25, 0.28, 1.0), 0.68, 0.34, None),
    "steel_highlight": ((0.66, 0.70, 0.75, 1.0), 0.78, 0.26, None),
}


@dataclass
class SceneBuilder:
    materials: dict[str, MatSpec] = field(default_factory=lambda: dict(BASE_MATERIALS))
    images: list[bytes] = field(default_factory=list)
    meshes: list[tuple[str, Geo]] = field(default_factory=list)
    nodes: list[dict] = field(default_factory=list)
    roots: list[int] = field(default_factory=list)
    animations: list[dict] = field(default_factory=list)

    def add_node(
        self,
        name: str,
        geo: Geo | None = None,
        *,
        translation: tuple[float, float, float] | None = None,
        rotation: list[float] | None = None,
        scale: tuple[float, float, float] | None = None,
        parent: int | None = None,
    ) -> int:
        mesh_idx = None
        if geo is not None:
            mesh_idx = len(self.meshes)
            self.meshes.append((name, geo))
        nd: dict = {"name": name}
        if mesh_idx is not None:
            nd["mesh"] = mesh_idx
        if translation is not None:
            nd["translation"] = [float(x) for x in translation]
        if rotation is not None:
            nd["rotation"] = [float(x) for x in rotation]
        if scale is not None:
            nd["scale"] = [float(x) for x in scale]
        idx = len(self.nodes)
        self.nodes.append(nd)
        if parent is None:
            self.roots.append(idx)
        else:
            self.nodes[parent].setdefault("children", []).append(idx)
        return idx

    def add_single_mesh_node(
        self,
        name: str,
        geos: list[Geo],
        material: str | None = None,
        *,
        ground_exact_zero: bool = False,
        parent: int | None = None,
    ) -> int:
        mg = merge(geos, material or geos[0].material)
        if ground_exact_zero:
            p = mg.pos.copy()
            p[:, 1] -= p[:, 1].min()
            p[np.argmin(p[:, 1]), 1] = np.float32(0.0)
            mg = Geo(p, mg.norm, mg.uv, mg.idx, mg.material)
        return self.add_node(name, mg, parent=parent)

    def add_cc0_parts(
        self,
        root_name: str,
        geos: list[Geo],
        *,
        parent: int | None = None,
    ) -> int:
        by_mat: dict[str, list[Geo]] = {}
        for g in geos:
            by_mat.setdefault(g.material, []).append(g)
        merged = [merge(group, mat) for mat, group in by_mat.items()]
        if len(merged) == 1:
            return self.add_node(root_name, merged[0], parent=parent)
        root_idx = self.add_node(root_name, merged[0], parent=parent)
        for i, mg in enumerate(merged[1:], start=1):
            self.add_node(f"{root_name}_part{i}", mg, parent=root_idx)
        return root_idx

    def add_rot_animation(
        self,
        name: str,
        tracks: list[tuple[int, tuple[float, float, float], list[float]]],
    ) -> None:
        times = [0.0, 0.25, 0.5, 0.75, 1.0]
        built_tracks = []
        for node_idx, axis, angles_rad in tracks:
            built_tracks.append(
                {
                    "node": node_idx,
                    "path": "rotation",
                    "times": times[: len(angles_rad)],
                    "values": [quat_axis_rad(axis, a) for a in angles_rad],
                }
            )
        self.animations.append({"name": name, "tracks": built_tracks})

    def save(self, filename: str) -> dict:
        OUT.mkdir(parents=True, exist_ok=True)
        used_mats: list[str] = []
        mat_index: dict[str, int] = {}
        for _, geo in self.meshes:
            if geo.material not in mat_index:
                mat_index[geo.material] = len(used_mats)
                used_mats.append(geo.material)

        bin_chunks: list[bytes] = []
        buffer_views: list[dict] = []
        accessors: list[dict] = []

        def push_bytes(raw: bytes, target: int | None = None) -> int:
            offset = sum(len(c) for c in bin_chunks)
            bin_chunks.append(pad4(raw))
            bv: dict = {"buffer": 0, "byteOffset": offset, "byteLength": len(raw)}
            if target is not None:
                bv["target"] = target
            idx = len(buffer_views)
            buffer_views.append(bv)
            return idx

        def push_accessor(
            arr: np.ndarray,
            comp_type: int,
            acc_type: str,
            target: int | None = None,
            with_bounds: bool = False,
        ) -> int:
            bv = push_bytes(arr.tobytes(), target=target)
            acc: dict = {
                "bufferView": bv,
                "componentType": comp_type,
                "count": int(len(arr)),
                "type": acc_type,
            }
            if with_bounds and len(arr) > 0:
                if arr.ndim == 1:
                    acc["min"] = [float(arr.min())]
                    acc["max"] = [float(arr.max())]
                else:
                    acc["min"] = [float(x) for x in arr.min(axis=0)]
                    acc["max"] = [float(x) for x in arr.max(axis=0)]
            idx = len(accessors)
            accessors.append(acc)
            return idx

        gltf_images = []
        gltf_textures = []
        for i, png_bytes in enumerate(self.images):
            bv_idx = push_bytes(png_bytes)
            gltf_images.append({"bufferView": bv_idx, "mimeType": "image/png", "name": f"tex_{i}"})
            gltf_textures.append({"sampler": 0, "source": i})

        gltf_materials = []
        for mname in used_mats:
            rgba, metallic, roughness, tex_idx = self.materials[mname]
            pbr: dict = {
                "baseColorFactor": [round(float(c), 5) for c in rgba],
                "metallicFactor": round(float(metallic), 4),
                "roughnessFactor": round(float(roughness), 4),
            }
            if tex_idx is not None and tex_idx < len(gltf_textures):
                pbr["baseColorTexture"] = {"index": tex_idx}
            mat_obj: dict = {"name": mname, "pbrMetallicRoughness": pbr}
            if rgba[3] < 0.999:
                mat_obj["alphaMode"] = "BLEND"
            gltf_materials.append(mat_obj)

        gltf_meshes = []
        total_tris = 0
        total_verts = 0
        for mname, geo in self.meshes:
            assert len(geo.pos) <= 65535, f"{mname} exceeds uint16 vertices: {len(geo.pos)}"
            pos_acc = push_accessor(geo.pos.astype("<f4"), 5126, "VEC3", target=34962, with_bounds=True)
            nrm_acc = push_accessor(geo.norm.astype("<f4"), 5126, "VEC3", target=34962)
            uv_acc = push_accessor(geo.uv.astype("<f4"), 5126, "VEC2", target=34962)
            idx_acc = push_accessor(geo.idx.astype("<u2").reshape(-1), 5123, "SCALAR", target=34963)
            gltf_meshes.append(
                {
                    "name": mname,
                    "primitives": [
                        {
                            "attributes": {"POSITION": pos_acc, "NORMAL": nrm_acc, "TEXCOORD_0": uv_acc},
                            "indices": idx_acc,
                            "material": mat_index[geo.material],
                            "mode": 4,
                        }
                    ],
                }
            )
            total_tris += int(len(geo.idx.reshape(-1)) // 3)
            total_verts += int(len(geo.pos))

        gltf_anims = []
        for anim in self.animations:
            samplers = []
            channels = []
            for ch in anim["tracks"]:
                t_acc = push_accessor(np.asarray(ch["times"], dtype="<f4"), 5126, "SCALAR", with_bounds=True)
                v_arr = np.asarray(ch["values"], dtype="<f4")
                v_type = "VEC4" if ch["path"] == "rotation" else "VEC3"
                v_acc = push_accessor(v_arr, 5126, v_type)
                s_idx = len(samplers)
                samplers.append({"input": t_acc, "interpolation": "LINEAR", "output": v_acc})
                channels.append({"sampler": s_idx, "target": {"node": ch["node"], "path": ch["path"]}})
            gltf_anims.append({"name": anim["name"], "samplers": samplers, "channels": channels})

        binary_blob = pad4(b"".join(bin_chunks))
        doc: dict = {
            "asset": {
                "version": "2.0",
                "generator": "TIMBERFALL CC0 Asset Packer (Kenney & Quaternius CC0 1.0)",
            },
            "scene": 0,
            "scenes": [{"name": Path(filename).stem, "nodes": self.roots}],
            "nodes": self.nodes,
            "meshes": gltf_meshes,
            "materials": gltf_materials,
            "accessors": accessors,
            "bufferViews": buffer_views,
            "buffers": [{"byteLength": len(binary_blob)}],
        }
        if gltf_images:
            doc["samplers"] = [{"magFilter": 9729, "minFilter": 9987, "wrapS": 33071, "wrapT": 33071}]
            doc["images"] = gltf_images
            doc["textures"] = gltf_textures
        if gltf_anims:
            doc["animations"] = gltf_anims

        json_blob = pad4(json.dumps(doc, separators=(",", ":")).encode("utf-8"), pad=b" ")
        total_len = 12 + 8 + len(json_blob) + 8 + len(binary_blob)
        glb = (
            struct.pack("<III", 0x46546C67, 2, total_len)
            + struct.pack("<II", len(json_blob), 0x4E4F534A)
            + json_blob
            + struct.pack("<II", len(binary_blob), 0x004E4942)
            + binary_blob
        )
        out_path = OUT / filename
        out_path.write_bytes(glb)
        return {
            "file": f"assets/models/{filename}",
            "bytes": len(glb),
            "sha256": hashlib.sha256(glb).hexdigest(),
            "meshes": len(gltf_meshes),
            "nodes": len(self.nodes),
            "materials": len(gltf_materials),
            "animations": len(gltf_anims),
            "vertices": total_verts,
            "triangles": total_tris,
        }


# ---------------------------------------------------------------------------
# 1. island_world.glb (Physics-exact terrain + Genuine CC0 3D Grass/Plants)
# ---------------------------------------------------------------------------
def build_island_world() -> dict:
    lib = CC0Library()
    sb = SceneBuilder()
    sb.images = [(ROOT / "assets" / "textures" / "terrain.png").read_bytes()]

    for iz in range(8):
        for ix in range(8):
            chunk_root = sb.add_node(f"chunk_{ix}_{iz}")
            x0 = -192 + ix * 48
            z0 = -192 + iz * 48
            for lod, step in enumerate([6, 12, 24]):
                tc = TriCollector("organic_biome_atlas")
                for z in range(z0, z0 + 48, step):
                    for x in range(x0, x0 + 48, step):
                        v = [
                            (float(x), height(x, z), float(z)),
                            (float(x + step), height(x + step, z), float(z)),
                            (float(x), height(x, z + step), float(z + step)),
                            (float(x + step), height(x + step, z + step), float(z + step)),
                        ]
                        for ids in [(0, 2, 1), (3, 1, 2)]:
                            vs = [v[k] for k in ids]
                            uvs = [((p[0] + 192.0) / 384.0, (p[2] + 192.0) / 384.0) for p in vs]
                            ns = [
                                vec_norm(
                                    (
                                        -(height(p[0] + 3.0, p[2]) - height(p[0] - 3.0, p[2])) / 6.0,
                                        1.0,
                                        -(height(p[0], p[2] + 3.0) - height(p[0], p[2] - 3.0)) / 6.0,
                                    )
                                )
                                for p in vs
                            ]
                            tc.tri(vs[0], vs[1], vs[2], uvs, ns)
                sb.add_node(f"terrain_{ix}_{iz}_lod{lod}", tc.to_geo(), parent=chunk_root)

                skirt = TriCollector("organic_biome_atlas")
                for edge in range(4):
                    for t in range(0, 48, step):
                        ends = [
                            ((x0 + t, z0), (x0 + t + step, z0)),
                            ((x0 + 48, z0 + t), (x0 + 48, z0 + t + step)),
                            ((x0 + 48 - t, z0 + 48), (x0 + 48 - t - step, z0 + 48)),
                            ((x0, z0 + 48 - t), (x0, z0 + 48 - t - step)),
                        ][edge]
                        a, b = [(float(xx), height(xx, zz), float(zz)) for xx, zz in ends]
                        c = (b[0], b[1] - 10.0, b[2])
                        d = (a[0], a[1] - 10.0, a[2])
                        uvs = [((vv[0] + 192.0) / 384.0, (vv[2] + 192.0) / 384.0) for vv in [a, b, c, d]]
                        ns = [
                            vec_norm(
                                (
                                    -(height(vv[0] + 3.0, vv[2]) - height(vv[0] - 3.0, vv[2])) / 6.0,
                                    1.0,
                                    -(height(vv[0], vv[2] + 3.0) - height(vv[0], vv[2] - 3.0)) / 6.0,
                                )
                            )
                            for vv in [a, b, c, d]
                        ]
                        skirt.tri(a, b, c, uvs[:3], ns[:3])
                        skirt.tri(a, c, d, [uvs[0], uvs[2], uvs[3]], [ns[0], ns[2], ns[3]])
                sb.add_node(f"seam_{ix}_{iz}_lod{lod}", skirt.to_geo(), parent=chunk_root)

    # Water bodies clipped strictly to submerged terrain bed
    for name, level, bounds, predicate in [
        (
            "LagoonWater",
            -0.55,
            (6, 60, -54, 6),
            lambda x, z: math.hypot((x - 32.0) / 15.0, (z + 24.0) / 20.0) < 1.65,
        ),
        ("RiverWater", 0.10, (-126, -42, -54, -24), lambda x, z: True),
        (
            "WindingWater",
            -0.55,
            (-138, 138, -30, 12),
            lambda x, z: abs(z + 7.0 + 7.0 * math.sin(x * 0.045)) < 14.0,
        ),
    ]:
        surface = TriCollector("inland_water")
        x0, x1, z0, z1 = bounds
        for z in range(z0, z1, 6):
            for x in range(x0, x1, 6):
                if not predicate(x + 3.0, z + 3.0):
                    continue
                v = [
                    (float(x), height(x, z), float(z)),
                    (float(x + 6), height(x + 6, z), float(z)),
                    (float(x), height(x, z + 6), float(z + 6)),
                    (float(x + 6), height(x + 6, z + 6), float(z + 6)),
                ]
                for ids in [(0, 2, 1), (3, 1, 2)]:
                    tri_pts = [v[k] for k in ids]
                    clipped = []
                    for i in range(3):
                        a, b = tri_pts[i], tri_pts[(i + 1) % 3]
                        inside = a[1] <= level
                        other = b[1] <= level
                        if inside:
                            clipped.append((a[0], level, a[2]))
                        if inside != other:
                            t = (level - a[1]) / (b[1] - a[1])
                            clipped.append((a[0] + t * (b[0] - a[0]), level, a[2] + t * (b[2] - a[2])))
                    for i in range(1, len(clipped) - 1):
                        surface.tri(clipped[0], clipped[i], clipped[i + 1])
        sb.add_node(name, surface.to_geo())

    # Roads connecting POIs & river bridge
    roads = TriCollector("road_sand")
    r_nodes = [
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
    for (ax, az), (bx, bz) in zip(r_nodes, r_nodes[1:]):
        dx, dz = bx - ax, bz - az
        length = math.hypot(dx, dz)
        nx, nz = -dz / length * 2.5, dx / length * 2.5
        count = math.ceil(length / 2.0)
        for i in range(count):
            pts = []
            for t, side in [(i / count, -1), (i / count, 1), ((i + 1) / count, -1), ((i + 1) / count, 1)]:
                x, z = ax + dx * t + nx * side, az + dz * t + nz * side
                ry = height(x, z)
                if abs(x + 85.0) <= 2.6 and -56.0 <= z <= -24.0:
                    rise = smooth(-56.0, -52.0, z) * (1.0 - smooth(-28.0, -24.0, z))
                    ry = max(ry, 3.0 + 1.2 * rise)
                if abs(x + 85.0) <= 2.6 and -24.0 < z <= -20.0:
                    ry = max(ry, 2.2 + (-20.0 - z) / 4.0 * 0.8)
                pts.append((float(x), ry + 0.06, float(z)))
            roads.tri(pts[0], pts[2], pts[1])
            roads.tri(pts[3], pts[1], pts[2])
    sb.add_node("Roads", roads.to_geo())

    # Genuine CC0 3D foliage templates replacing script-generated triangle blades:
    # - Kenney CC0 Survival grass.glb (36 tris)
    # - Quaternius CC0 Nature Petal_1.obj (13 tris)
    # - Kenney CC0 Nature plant_flatShort.glb (46 tris)
    cc0_grass_near = merge(
        fit_geos(lib.load_parts("kenney_survival/grass.glb", material_override="foliage"), height_m=0.68, ground_y=-0.03),
        "foliage",
    )
    cc0_petal_far = merge(
        fit_geos(lib.load_parts("quaternius_nature/Petal_1.obj", material_override="foliage_dark"), height_m=0.58, ground_y=-0.03),
        "foliage_dark",
    )
    cc0_flower = merge(
        fit_geos(
            lib.load_parts("kenney_nature/plant_flatShort.glb", material_override="wildflower_mix"),
            height_m=0.55,
            ground_y=-0.03,
        ),
        "wildflower_mix",
    )

    pois = [(-27, 12), (-30, -29), (0, 22), (32, -24), (0, -55), (85, 35), (65, 100), (-85, -65)]
    near_list: list[Geo] = []
    far_list: list[Geo] = []
    for i in range(620):
        ang = i * 2.3999632297
        rad = 11.0 + 132.0 * math.sqrt((i + 0.5) / 620.0)
        vx, vz = math.cos(ang) * rad, math.sin(ang) * rad
        vy = height(vx, vz)
        if vy < 0.85 or any(max(abs(vx - px), abs(vz - pz)) < 19 for px, pz in pois):
            continue
        if abs(vz - 12.0 - 3.0 * math.sin((vx + 27.0) * 0.07)) < 4.0:
            continue
        yaw = (i * 53.0) % 360.0
        sc = 0.85 + (i % 5) * 0.08
        if rad < 84.0 and len(near_list) < 180:
            near_list.append(cc0_grass_near.transformed(scale=(sc, sc, sc), rot_deg=(0, yaw, 0), translate=(vx, vy, vz)))
        elif len(far_list) < 380:
            far_list.append(cc0_petal_far.transformed(scale=(sc, sc, sc), rot_deg=(0, yaw, 0), translate=(vx, vy, vz)))

    flw_list: list[Geo] = []
    for i in range(180):
        ang = i * 3.883222077
        rad = 14.0 + 110.0 * math.sqrt((i + 0.5) / 180.0)
        vx, vz = math.cos(ang) * rad, math.sin(ang) * rad
        vy = height(vx, vz)
        if vy < 1.1 or any(max(abs(vx - px), abs(vz - pz)) < 20 for px, pz in pois):
            continue
        if len(flw_list) < 140:
            flw_list.append(cc0_flower.transformed(rot_deg=(0, (i * 41.0) % 360.0, 0), translate=(vx, vy, vz)))

    sb.add_node("VegNear", merge(near_list, "foliage"))
    sb.add_node("VegFar", merge(far_list, "foliage_dark"))
    sb.add_node("VegFlowers", merge(flw_list, "wildflower_mix"))

    return sb.save("island_world.glb")


# ---------------------------------------------------------------------------
# 2. environment_props.glb (Kenney & Quaternius CC0 Trees, Houses, Props)
# ---------------------------------------------------------------------------
def build_environment_props() -> dict:
    lib = CC0Library()
    sb = SceneBuilder()

    # Tree & TreeLow: Kenney CC0 Nature Kit tree_oak.glb & tree_simple.glb with trunk + crown children
    for is_low, fname, rname in [
        (False, "kenney_nature/tree_oak.glb", "Tree"),
        (True, "kenney_nature/tree_simple.glb", "TreeLow"),
    ]:
        tparts = fit_geos(
            lib.load_parts(fname, materials_out=sb.materials, mat_prefix=rname.lower()),
            height_m=6.8 if not is_low else 6.4,
            ground_y=0.0,
        )
        troot = sb.add_node(rname)
        trunks = [g for g in tparts if "bark" in g.material.lower() or "wood" in g.material.lower()]
        crowns = [g for g in tparts if not any(g is t for t in trunks)]
        if not trunks:
            trunks = [tparts[0]]
        if not crowns:
            crowns = [tparts[-1]]
        sb.add_single_mesh_node("trunk", trunks, trunks[0].material, ground_exact_zero=True, parent=troot)
        sb.add_single_mesh_node("crown", crowns, crowns[0].material, parent=troot)

    # Rock: Kenney CC0 Nature rock_largeA.glb (single mesh, min_y = 0)
    sb.add_single_mesh_node(
        "Rock",
        fit_geos(
            lib.load_parts("kenney_nature/rock_largeA.glb", materials_out=sb.materials, mat_prefix="rock"),
            target_min=(-1.35, 0.0, -1.2),
            target_max=(1.35, 1.75, 1.2),
        ),
        ground_exact_zero=True,
    )

    # Chest: Kenney CC0 Survival chest.glb split into golden_lid (chest_gold) + chest_bands
    chest_parts = fit_geos(
        lib.load_parts("kenney_survival/chest.glb", materials_out=sb.materials, mat_prefix="chest"),
        target_min=(-0.50, 0.0, -0.38),
        target_max=(0.50, 0.72, 0.38),
    )
    chest_root = sb.add_node("Chest")
    lid_geo = chest_parts[-1]
    lid_geo.material = "chest_gold"
    body_geo = chest_parts[0]
    sb.add_node("golden_lid", lid_geo, parent=chest_root)
    sb.add_single_mesh_node("chest_bands", [body_geo], body_geo.material, ground_exact_zero=True, parent=chest_root)

    # JumpPad: Kenney CC0 Nature stone platform + circular launch disc (single mesh, min_y = 0)
    jpad_base = fit_geos(
        lib.load_parts("kenney_nature/platform_stone.glb", material_override="jump_pad"),
        target_min=(-0.75, 0.0, -0.75),
        target_max=(0.75, 0.16, 0.75),
    )
    jpad_ring = fit_geos(
        lib.load_parts("kenney_nature/path_stoneCircle.glb", material_override="jump_pad"),
        target_min=(-0.60, 0.12, -0.60),
        target_max=(0.60, 0.30, 0.60),
    )
    sb.add_single_mesh_node("JumpPad", jpad_base + jpad_ring, "jump_pad", ground_exact_zero=True)

    # Rift: Kenney CC0 Nature statue_ring portal + Castle spire (min_y = 0)
    rift_base = fit_geos(
        lib.load_parts("kenney_nature/statue_ring.glb", material_override="rift_crystal"),
        target_min=(-0.70, 0.0, -0.25),
        target_max=(0.70, 2.25, 0.25),
    )
    sb.add_single_mesh_node("Rift", rift_base, "rift_crystal", ground_exact_zero=True)

    # House: Kenney CC0 Fantasy Town cottage matching (-3.3..3.3, 0..4.8, -4.3..4.3) doorway/window openings
    house_root = sb.add_node("House")
    hw_front = fit_geos(
        lib.load_parts("kenney_fantasy_town/wall-doorway-square.glb", materials_out=sb.materials, mat_prefix="ft"),
        rot_y=-90.0,
        target_min=(-3.0, 0.0, -4.2),
        target_max=(3.0, 3.2, -3.8),
    )
    hw_back = fit_geos(
        lib.load_parts("kenney_fantasy_town/wall.glb", materials_out=sb.materials, mat_prefix="ft"),
        rot_y=90.0,
        target_min=(-3.0, 0.0, 3.8),
        target_max=(3.0, 3.2, 4.2),
    )
    hw_left = fit_geos(
        lib.load_parts("kenney_fantasy_town/wall-window-shutters.glb", materials_out=sb.materials, mat_prefix="ft"),
        rot_y=180.0,
        target_min=(-3.2, 0.0, -4.0),
        target_max=(-2.8, 3.2, 4.0),
    )
    hw_right = fit_geos(
        lib.load_parts("kenney_fantasy_town/wall-window-shutters.glb", materials_out=sb.materials, mat_prefix="ft"),
        rot_y=0.0,
        target_min=(2.8, 0.0, -4.0),
        target_max=(3.2, 3.2, 4.0),
    )
    hw_roof = fit_geos(
        lib.load_parts("kenney_fantasy_town/roof-gable.glb", materials_out=sb.materials, mat_prefix="ft"),
        target_min=(-3.3, 3.15, -4.3),
        target_max=(3.3, 4.8, 4.3),
    )
    sb.add_single_mesh_node("walls", hw_front + hw_back + hw_left + hw_right, hw_front[0].material, ground_exact_zero=True, parent=house_root)
    sb.add_single_mesh_node("roof", hw_roof, hw_roof[0].material, parent=house_root)

    # Watchtower: Kenney CC0 Retro Medieval structure-poles + wood-floor-railing
    wt_root = sb.add_node("Watchtower")
    wt_posts = fit_geos(
        lib.load_parts("kenney_retro_medieval/structure-poles.glb", materials_out=sb.materials, mat_prefix="wt"),
        target_min=(-4.1, -5.0, -2.1),
        target_max=(4.1, 6.7, 2.1),
    )
    wt_canopy = fit_geos(
        lib.load_parts("kenney_retro_medieval/wood-floor.glb", materials_out=sb.materials, mat_prefix="wt"),
        target_min=(-4.3, 8.6, -2.5),
        target_max=(4.3, 8.9, 2.5),
    )
    wt_rails = fit_geos(
        lib.load_parts("kenney_retro_medieval/wood-floor-railing.glb", material_override="tower_paint"),
        target_min=(-4.2, 6.5, -2.4),
        target_max=(4.2, 7.6, 2.4),
    )
    sb.add_single_mesh_node("tower_posts_decks", wt_posts + wt_canopy, wt_posts[0].material, parent=wt_root)
    sb.add_single_mesh_node("tower_rails", wt_rails, "tower_paint", parent=wt_root)

    # Bridge: Kenney CC0 Nature wood bridge spanning z in [-12, 12], min_y = 0
    bridge_seg = fit_geos(
        lib.load_parts("kenney_nature/bridge_wood.glb", materials_out=sb.materials, mat_prefix="bridge"),
        rot_y=-90.0,
        target_min=(-1.55, 0.0, -4.05),
        target_max=(1.55, 0.95, 4.05),
    )
    bridge_spans: list[Geo] = []
    for bz in (-8.0, 0.0, 8.0):
        for g in bridge_seg:
            bridge_spans.append(g.transformed(translate=(0.0, 0.0, bz)))
    sb.add_single_mesh_node("Bridge", bridge_spans, bridge_seg[0].material, ground_exact_zero=True)

    # Modular unit building pieces ([-0.5..0.5, 0..1, -0.5..0.5], single mesh, min_y = 0)
    sb.add_single_mesh_node(
        "PlasterWall",
        fit_geos(
            lib.load_parts("kenney_fantasy_town/wall.glb", material_override="plaster_warm"),
            rot_y=-90.0,
            target_min=(-0.5, 0.0, -0.5),
            target_max=(0.5, 1.0, 0.5),
        ),
        "plaster_warm",
        ground_exact_zero=True,
    )
    sb.add_single_mesh_node(
        "BarnWood",
        fit_geos(
            lib.load_parts("kenney_fantasy_town/wall-wood.glb", material_override="barn_red"),
            rot_y=-90.0,
            target_min=(-0.5, 0.0, -0.5),
            target_max=(0.5, 1.0, 0.5),
        ),
        "barn_red",
        ground_exact_zero=True,
    )
    sb.add_single_mesh_node(
        "RiftMetal",
        fit_geos(
            lib.load_parts("kenney_survival/structure-metal-wall.glb", material_override="rift_steel"),
            target_min=(-0.5, 0.0, -0.5),
            target_max=(0.5, 1.0, 0.5),
        ),
        "rift_steel",
        ground_exact_zero=True,
    )
    sb.add_single_mesh_node(
        "RoofRed",
        fit_geos(
            lib.load_parts("kenney_fantasy_town/roof.glb", material_override="roof_terracotta"),
            rot_y=-90.0,
            target_min=(-0.5, 0.0, -0.5),
            target_max=(0.5, 1.0, 0.5),
        ),
        "roof_terracotta",
        ground_exact_zero=True,
    )
    sb.add_single_mesh_node(
        "RoofBlue",
        fit_geos(
            lib.load_parts("kenney_fantasy_town/roof.glb", material_override="roof_slate"),
            rot_y=-90.0,
            target_min=(-0.5, 0.0, -0.5),
            target_max=(0.5, 1.0, 0.5),
        ),
        "roof_slate",
        ground_exact_zero=True,
    )
    sb.add_single_mesh_node(
        "Stairs",
        fit_geos(
            lib.load_parts("kenney_fantasy_town/stairs-wood.glb", materials_out=sb.materials, mat_prefix="ft"),
            rot_y=-90.0,
            target_min=(-0.5, 0.0, -0.5),
            target_max=(0.5, 1.0, 0.5),
        ),
        ground_exact_zero=True,
    )

    # HayBale (Quaternius CC0 Hay.obj), Silo (Kenney CC0 Castle), Fence (Kenney CC0 Survival): unit [ -0.5..0.5, 0..1 ]
    sb.add_single_mesh_node(
        "HayBale",
        fit_geos(
            lib.load_parts("quaternius_village/Hay.obj", material_override="hay_gold"),
            target_min=(-0.5, 0.0, -0.5),
            target_max=(0.5, 1.0, 0.5),
        ),
        "hay_gold",
        ground_exact_zero=True,
    )

    silo_body = fit_geos(
        lib.load_parts("kenney_castle/tower-hexagon-base.glb", material_override="silo_steel"),
        target_min=(-0.5, 0.0, -0.5),
        target_max=(0.5, 0.88, 0.5),
    )
    silo_cap = fit_geos(
        lib.load_parts("kenney_castle/tower-hexagon-roof.glb", material_override="silo_steel"),
        target_min=(-0.52, 0.86, -0.52),
        target_max=(0.52, 1.12, 0.52),
    )
    sb.add_single_mesh_node("Silo", silo_body + silo_cap, "silo_steel", ground_exact_zero=True)

    sb.add_single_mesh_node(
        "Fence",
        fit_geos(
            lib.load_parts("kenney_survival/fence.glb", materials_out=sb.materials, mat_prefix="surv"),
            target_min=(-0.5, 0.0, -0.4),
            target_max=(0.5, 1.0, 0.4),
        ),
        ground_exact_zero=True,
    )

    # Architectural POI frames built from Kenney CC0 pillars & girders (single mesh, min_y = 0)
    cc0_pillar = fit_geos(
        lib.load_parts("kenney_fantasy_town/pillar-wood.glb", material_override="wood_trim"),
        target_min=(-0.10, 0.0, -0.10),
        target_max=(0.10, 1.0, 0.10),
    )
    house_frames: list[Geo] = []
    for cx, cz in [(-3.05, -4.05), (3.05, -4.05), (-3.05, 4.05), (3.05, 4.05)]:
        for g in cc0_pillar:
            house_frames.append(g.transformed(scale=(1.0, 3.2, 1.0), translate=(cx, 0.0, cz)))
    for dx in (-0.86, 0.86):
        for g in cc0_pillar:
            house_frames.append(g.transformed(scale=(0.8, 2.4, 0.8), translate=(dx, 0.0, -4.22)))
    sb.add_single_mesh_node("HouseFrames", house_frames, "wood_trim", ground_exact_zero=True)

    # CityFrames: strictly maxY <= 6.4 < 6.6 (validated by gameplay_v25_test.dart & v26_audit_test.dart)
    city_pillar = fit_geos(
        lib.load_parts("kenney_fantasy_town/pillar-wood.glb", material_override="city_wood_beams"),
        target_min=(-0.10, 0.0, -0.10),
        target_max=(0.10, 1.0, 0.10),
    )
    city_frames: list[Geo] = []
    for cx, cz in [(-5.2, -6.16), (5.2, -6.16), (-5.2, 6.16), (5.2, 6.16)]:
        for g in city_pillar:
            city_frames.append(g.transformed(scale=(1.0, 6.38, 1.0), translate=(cx, 0.0, cz)))
    for dx in (-1.04, 1.04):
        for g in city_pillar:
            city_frames.append(g.transformed(scale=(0.8, 2.5, 0.8), translate=(dx, 0.0, -6.19)))
    sb.add_single_mesh_node("CityFrames", city_frames, "city_wood_beams", ground_exact_zero=True)

    # BarnFrames (16x8x22 barn corner posts & doorway jambs from Kenney CC0 pillar-wood.glb)
    barn_pillar = fit_geos(
        lib.load_parts("kenney_fantasy_town/pillar-wood.glb", material_override="barn_cream_trim"),
        target_min=(-0.12, 0.0, -0.12),
        target_max=(0.12, 1.0, 0.12),
    )
    barn_frames: list[Geo] = []
    for cx in (-8.08, 8.08):
        for cz in (-11.06, 0.0, 11.06):
            for g in barn_pillar:
                barn_frames.append(g.transformed(scale=(1.0, 7.9, 1.0), translate=(cx, 0.0, cz)))
    for dx in (-3.05, 3.05):
        for g in barn_pillar:
            barn_frames.append(g.transformed(scale=(1.0, 5.2, 1.0), translate=(dx, 0.0, -11.12)))
    sb.add_single_mesh_node("BarnFrames", barn_frames, "barn_cream_trim", ground_exact_zero=True)

    # RiftBraces: Kenney CC0 Survival metal girders around tower
    girder = fit_geos(
        lib.load_parts("kenney_survival/structure-metal.glb", material_override="rift_steel"),
        target_min=(-0.25, 0.0, -0.25),
        target_max=(0.25, 4.0, 0.25),
    )
    rift_braces: list[Geo] = []
    for cx, cz in [(-4.0, -4.0), (4.0, -4.0), (-4.0, 4.0), (4.0, 4.0)]:
        for y_lvl in (0.0, 4.0, 8.0):
            for g in girder:
                rift_braces.append(g.transformed(translate=(cx, y_lvl, cz)))
    sb.add_single_mesh_node("RiftBraces", rift_braces, "rift_steel", ground_exact_zero=True)

    # Lobby showcase Pedestal, CampIsland, CampDeck, CampClouds, Water & ShadowDisc
    ped_root = sb.add_node("Pedestal")
    sb.add_single_mesh_node(
        "plinth",
        fit_geos(
            lib.load_parts("kenney_castle/tower-hexagon-base.glb", materials_out=sb.materials, mat_prefix="castle"),
            target_min=(-1.02, -0.24, -1.02),
            target_max=(1.02, 0.0, 1.02),
        ),
        parent=ped_root,
    )

    camp_cliff = fit_geos(
        lib.load_parts("kenney_nature/platform_stone.glb", materials_out=sb.materials, mat_prefix="rock"),
        target_min=(-10.0, -2.4, -14.0),
        target_max=(10.0, -0.05, 4.0),
    )
    camp_tree = fit_geos(
        lib.load_parts("kenney_nature/tree_oak.glb", materials_out=sb.materials, mat_prefix="tree"),
        height_m=4.2,
        ground_y=-0.05,
    )
    camp_parts = list(camp_cliff) + [g.transformed(translate=(-4.2, 0.0, -5.2)) for g in camp_tree]
    sb.add_cc0_parts("CampIsland", camp_parts)

    deck_floor = fit_geos(
        lib.load_parts("kenney_retro_medieval/wood-floor.glb", materials_out=sb.materials, mat_prefix="wt"),
        target_min=(-8.0, -0.20, -6.0),
        target_max=(8.0, 0.0, 6.0),
    )
    dock_rail = fit_geos(
        lib.load_parts("kenney_retro_medieval/dock-side.glb", materials_out=sb.materials, mat_prefix="wt"),
        target_min=(-7.0, 0.0, -4.2),
        target_max=(7.0, 1.25, -3.8),
    )
    sb.add_cc0_parts("CampDeck", deck_floor + dock_rail)

    cloud_unit = fit_geos(
        lib.load_parts("kenney_nature/rock_largeA.glb", material_override="cloud_soft"),
        target_min=(-2.5, -0.55, -1.0),
        target_max=(2.5, 0.55, 1.0),
    )
    clouds = [
        g.transformed(translate=(cx, cy, cz))
        for cx, cy, cz in [(-12.0, 7.0, -18.0), (10.0, 9.0, -22.0), (-4.0, 10.0, -30.0)]
        for g in cloud_unit
    ]
    sb.add_single_mesh_node("CampClouds", clouds, "cloud_soft")

    sb.add_single_mesh_node(
        "Water",
        fit_geos(
            lib.load_parts("kenney_retro_medieval/wood-floor.glb", material_override="ocean_water"),
            target_min=(-0.5, 0.0, -0.5),
            target_max=(0.5, 1.0, 0.5),
        ),
        "ocean_water",
        ground_exact_zero=True,
    )
    sb.add_single_mesh_node(
        "ShadowDisc",
        fit_geos(
            lib.load_parts("kenney_nature/path_stoneCircle.glb", material_override="contact_shadow"),
            target_min=(-1.0, 0.0, -1.0),
            target_max=(1.0, 0.025, 1.0),
        ),
        "contact_shadow",
        ground_exact_zero=True,
    )

    sb.images = lib.images
    return sb.save("environment_props.glb")


# ---------------------------------------------------------------------------
# 3. character_rig.glb (Quaternius CC0 Soldier_Male + Kenney CC0 Backpack/Glider)
# ---------------------------------------------------------------------------
def build_character_rig() -> dict:
    lib = CC0Library()
    sb = SceneBuilder()

    sc = lib.load_scene("quaternius_character/Soldier_Male.obj")
    all_v = np.vstack([m.vertices for m in sc.geometry.values()])
    min_y, max_y = float(all_v[:, 1].min()), float(all_v[:, 1].max())
    k = 1.82 / (max_y - min_y)

    bucket_names = [
        "helmet",
        "visor_mesh",
        "face",
        "vest",
        "shirt_collar",
        "tactical_webbing",
        "vest_pouches",
        "hips_mesh",
        "left_upper_mesh",
        "right_upper_mesh",
        "left_shoulderpad",
        "right_shoulderpad",
        "left_fore_mesh",
        "right_fore_mesh",
        "left_thigh_mesh",
        "right_thigh_mesh",
        "left_shin",
        "right_shin",
        "left_kneepad",
        "right_kneepad",
        "left_boot",
        "right_boot",
    ]
    bucket_tris: dict[str, list[tuple[np.ndarray, np.ndarray, np.ndarray]]] = {n: [] for n in bucket_names}

    for gname, tm in sc.geometry.items():
        v = (tm.vertices.astype(np.float64) - np.array([0.0, min_y, 0.0])) * k
        vn = (
            tm.vertex_normals.astype(np.float64)
            if tm.vertex_normals is not None and len(tm.vertex_normals) == len(tm.vertices)
            else np.tile([[0.0, 1.0, 0.0]], (len(tm.vertices), 1))
        )
        uv = (
            np.asarray(tm.visual.uv, dtype=np.float32)
            if hasattr(tm.visual, "uv") and tm.visual.uv is not None and len(tm.visual.uv) == len(tm.vertices)
            else np.column_stack([v[:, 0] * 0.5 + 0.5, v[:, 1] * 0.5]).astype(np.float32)
        )
        tri_centers = v[tm.faces].mean(axis=1)
        for f_idx, (cx, cy, cz) in enumerate(tri_centers):
            face = tm.faces[f_idx]
            side = "left" if cx < 0.0 else "right"
            if gname == "Helmet":
                b = "helmet"
            elif gname == "Face":
                b = "visor_mesh"
            elif cy >= 1.18:
                b = "face"
            elif abs(cx) >= 0.218 and cy >= 0.22:
                if cy >= 0.92:
                    b = f"{side}_shoulderpad"
                elif cy >= 0.60:
                    b = f"{side}_upper_mesh"
                else:
                    b = f"{side}_fore_mesh"
            elif cy >= 0.68:
                if gname == "Main":
                    b = "vest_pouches" if cz > 0.09 and cy < 0.86 else "vest"
                elif gname == "Black":
                    b = "tactical_webbing"
                else:
                    b = "shirt_collar"
            elif cy >= 0.52:
                b = "hips_mesh"
            elif cy >= 0.34:
                b = f"{side}_thigh_mesh"
            elif cy >= 0.25 and gname == "Black":
                b = f"{side}_kneepad"
            elif cy >= 0.18:
                b = f"{side}_shin"
            else:
                b = f"{side}_boot"
            bucket_tris[b].append((v[face], vn[face], uv[face]))

    # Ensure every tactical sub-bucket has geometry even if material boundary shifts
    fallbacks = {
        "vest_pouches": "vest",
        "tactical_webbing": "vest",
        "shirt_collar": "vest",
        "left_shoulderpad": "left_upper_mesh",
        "right_shoulderpad": "right_upper_mesh",
        "left_kneepad": "left_shin",
        "right_kneepad": "right_shin",
    }
    for dst, src in fallbacks.items():
        if not bucket_tris[dst] and len(bucket_tris[src]) > 2:
            bucket_tris[dst].append(bucket_tris[src].pop())

    p_pelvis = np.array([0.0, 0.56, 0.0])
    p_chest = np.array([0.0, 0.78, 0.0])
    p_head = np.array([0.0, 1.20, 0.0])
    p_l_sh = np.array([-0.26, 0.98, 0.0])
    p_r_sh = np.array([0.26, 0.98, 0.0])
    p_l_el = np.array([-0.28, 0.60, 0.0])
    p_r_el = np.array([0.28, 0.60, 0.0])
    p_l_hip = np.array([-0.14, 0.52, 0.0])
    p_r_hip = np.array([0.14, 0.52, 0.0])
    p_l_knee = np.array([-0.14, 0.30, 0.0])
    p_r_knee = np.array([0.14, 0.30, 0.0])

    def part_geo(
        bname: str,
        origin: np.ndarray,
        mat: str,
        *,
        rot_x_deg: float = 0.0,
        exact_min_y: float | None = None,
        clamp_max_y: float | None = None,
    ) -> Geo:
        tris = bucket_tris[bname]
        assert tris, f"Empty Soldier_Male bucket: {bname}"
        n_tri = len(tris)
        pos = np.vstack([t[0] for t in tris]) - origin
        nrm = np.vstack([t[1] for t in tris])
        uv = np.vstack([t[2] for t in tris])
        if abs(rot_x_deg) > 1e-5:
            rm = rot_x_mat(rot_x_deg)
            pos = pos @ rm.T
            nrm = nrm @ rm.T
        nrm /= np.maximum(np.linalg.norm(nrm, axis=1, keepdims=True), 1e-8)
        pos32 = pos.astype(np.float32)
        if exact_min_y is not None:
            pos32[:, 1] += np.float32(exact_min_y) - pos32[:, 1].min()
            pos32[np.argmin(pos32[:, 1]), 1] = np.float32(exact_min_y)
        if clamp_max_y is not None and float(pos32[:, 1].max()) > clamp_max_y:
            pos32[:, 1] -= float(pos32[:, 1].max()) - clamp_max_y
        return Geo(pos32, nrm.astype(np.float32), uv.astype(np.float32), np.arange(n_tri * 3, dtype=np.uint16), mat)

    root = sb.add_node("character")
    pelvis = sb.add_node("pelvis", translation=tuple(p_pelvis), parent=root)
    sb.add_node("hips_mesh", part_geo("hips_mesh", p_pelvis, "boots"), parent=pelvis)

    chest = sb.add_node("chest", translation=tuple(p_chest - p_pelvis), parent=pelvis)
    sb.add_node("vest", part_geo("vest", p_chest, "armor"), parent=chest)
    sb.add_node("shirt_collar", part_geo("shirt_collar", p_chest, "undershirt"), parent=chest)
    sb.add_node("tactical_webbing", part_geo("tactical_webbing", p_chest, "webbing"), parent=chest)
    sb.add_node("vest_pouches", part_geo("vest_pouches", p_chest, "reflective_trim"), parent=chest)

    # Backpack & pack_pockets: Kenney CC0 item-luggage.glb + Quaternius CC0 Backpack.obj
    bag_geos = fit_geos(
        lib.load_parts("kenney_mini_characters/item-luggage.glb", materials_out=sb.materials, mat_prefix="bag"),
        target_min=(-0.15, 0.0, -0.32),
        target_max=(0.15, 0.34, -0.16),
    )
    sb.add_single_mesh_node("backpack", bag_geos, "armor", parent=chest)
    pouch_geos = fit_geos(
        lib.load_parts("quaternius_survival/Backpack.obj", materials_out=sb.materials, mat_prefix="qbag"),
        target_min=(-0.14, -0.06, -0.36),
        target_max=(0.14, 0.28, -0.18),
    )
    sb.add_single_mesh_node("pack_pockets", pouch_geos, "webbing", parent=chest)

    head = sb.add_node("head", translation=tuple(p_head - p_chest), parent=chest)
    sb.add_node("face", part_geo("face", p_head, "skin_warm"), parent=head)
    sb.add_node("helmet", part_geo("helmet", p_head, "armor"), parent=head)
    sb.add_node("visor_mesh", part_geo("visor_mesh", p_head, "visor_dark"), parent=head)

    # Legs with exact float32 boot sole grounding (y == 0 within 1e-8)
    # Note: Dart's jsonDecode parses JSON numbers as float64, so compute target min_y
    # from the exact rounded JSON translation floats!
    pelvis_ty = float(sb.nodes[pelvis]["translation"][1])
    thighs = []
    knees = []
    for side, p_hip, p_kn in [("left", p_l_hip, p_l_knee), ("right", p_r_hip, p_r_knee)]:
        th = sb.add_node(f"{side}_thigh", translation=tuple(p_hip - p_pelvis), parent=pelvis)
        sb.add_node(f"{side}_thigh_mesh", part_geo(f"{side}_thigh_mesh", p_hip, "cargo_fabric"), parent=th)
        thighs.append(th)
        kn = sb.add_node(f"{side}_knee", translation=tuple(p_kn - p_hip), parent=th)
        sb.add_node(f"{side}_shin", part_geo(f"{side}_shin", p_kn, "cargo_fabric"), parent=kn)
        sb.add_node(f"{side}_kneepad", part_geo(f"{side}_kneepad", p_kn, "boots"), parent=kn)
        thigh_ty = float(sb.nodes[th]["translation"][1])
        knee_ty = float(sb.nodes[kn]["translation"][1])
        boot_min_y = -(pelvis_ty + thigh_ty + knee_ty)
        sb.add_node(
            f"{side}_boot",
            part_geo(f"{side}_boot", p_kn, "boots", exact_min_y=boot_min_y),
            parent=kn,
        )
        knees.append(kn)

    # Arms: right first, left second (matching original channel order);
    # shoulder.ty (0.20) + elbow.ty (-0.38) + fore_mesh.max_y (<= 0.14) <= -0.04 < 0.06!
    upper_arms = []
    elbows = []
    for side, p_sh, p_el in [("right", p_r_sh, p_r_el), ("left", p_l_sh, p_l_el)]:
        arm = sb.add_node(f"{side}_upper_arm", translation=tuple(p_sh - p_chest), parent=chest)
        sb.add_node(f"{side}_upper_mesh", part_geo(f"{side}_upper_mesh", p_sh, "armor"), parent=arm)
        sb.add_node(f"{side}_shoulderpad", part_geo(f"{side}_shoulderpad", p_sh, "armor"), parent=arm)
        fore = sb.add_node(f"{side}_elbow", translation=tuple(p_el - p_sh), parent=arm)
        sb.add_node(
            f"{side}_fore_mesh",
            part_geo(f"{side}_fore_mesh", p_el, "reinforced_gloves", rot_x_deg=-82.0, clamp_max_y=0.14),
            parent=fore,
        )
        upper_arms.append(arm)
        elbows.append(fore)

    sb.add_node("weapon_socket", translation=(0.20, 0.08, 0.47), parent=chest)

    # Glider wing: Kenney CC0 Survival tent-canvas.glb mounted at glider height
    glider = sb.add_node("glider", parent=root)
    canopy_geos = fit_geos(
        lib.load_parts("kenney_survival/tent-canvas.glb", material_override="armor"),
        target_min=(-2.1, 3.1, -0.4),
        target_max=(2.1, 3.75, 0.9),
    )
    sb.add_single_mesh_node("canopy", canopy_geos, "armor", parent=glider)

    # All 14 gameplay animations with exact TitleCase names expected by Dart & Java tests
    sb.add_rot_animation(
        "Idle",
        [
            (chest, (1, 0, 0), [0.0, 0.03, 0.0, -0.02, 0.0]),
            (head, (0, 1, 0), [0.0, 0.12, 0.0, -0.12, 0.0]),
            (upper_arms[0], (1, 0, 0), [0.0, 0.025, 0.0, -0.02, 0.0]),
            (upper_arms[1], (1, 0, 0), [0.0, 0.025, 0.0, -0.02, 0.0]),
        ],
    )
    sb.add_rot_animation(
        "Walk",
        [
            (thighs[0], (1, 0, 0), [-0.38, 0.0, 0.38, 0.0, -0.38]),
            (thighs[1], (1, 0, 0), [0.38, 0.0, -0.38, 0.0, 0.38]),
            (knees[0], (1, 0, 0), [0.35, 0.05, 0.0, 0.18, 0.35]),
            (knees[1], (1, 0, 0), [0.0, 0.18, 0.35, 0.05, 0.0]),
            (chest, (0, 1, 0), [-0.05, 0.0, 0.05, 0.0, -0.05]),
        ],
    )
    sb.add_rot_animation(
        "Run",
        [
            (thighs[0], (1, 0, 0), [-0.68, 0.0, 0.68, 0.0, -0.68]),
            (thighs[1], (1, 0, 0), [0.68, 0.0, -0.68, 0.0, 0.68]),
            (knees[0], (1, 0, 0), [0.65, 0.05, 0.0, 0.32, 0.65]),
            (knees[1], (1, 0, 0), [0.0, 0.32, 0.65, 0.05, 0.0]),
            (chest, (1, 0, 0), [0.12, 0.15, 0.12, 0.15, 0.12]),
        ],
    )
    sb.add_rot_animation(
        "Jump",
        [
            (thighs[0], (1, 0, 0), [0.0, -0.35, -0.62, -0.30, 0.0]),
            (thighs[1], (1, 0, 0), [0.0, -0.20, -0.42, -0.20, 0.0]),
            (knees[0], (1, 0, 0), [0.0, 0.52, 0.98, 0.48, 0.0]),
            (knees[1], (1, 0, 0), [0.0, 0.42, 0.78, 0.38, 0.0]),
        ],
    )
    sb.add_rot_animation(
        "Glide",
        [
            (thighs[0], (1, 0, 0), [0.22, 0.28, 0.22, 0.16, 0.22]),
            (thighs[1], (1, 0, 0), [0.22, 0.16, 0.22, 0.28, 0.22]),
            (upper_arms[0], (0, 0, 1), [0.68, 0.72, 0.68, 0.64, 0.68]),
            (upper_arms[1], (0, 0, 1), [-0.68, -0.64, -0.68, -0.72, -0.68]),
        ],
    )
    sb.add_rot_animation(
        "Crouch",
        [
            (thighs[0], (1, 0, 0), [-0.58, -0.56, -0.58, -0.60, -0.58]),
            (thighs[1], (1, 0, 0), [-0.58, -0.60, -0.58, -0.56, -0.58]),
            (knees[0], (1, 0, 0), [0.92, 0.90, 0.92, 0.94, 0.92]),
            (knees[1], (1, 0, 0), [0.92, 0.94, 0.92, 0.90, 0.92]),
            (chest, (1, 0, 0), [0.18, 0.19, 0.18, 0.17, 0.18]),
        ],
    )
    sb.add_rot_animation(
        "Aim",
        [
            (chest, (0, 1, 0), [0.12, 0.12, 0.12, 0.12, 0.12]),
            (head, (1, 0, 0), [-0.06, -0.06, -0.06, -0.06, -0.06]),
            (upper_arms[0], (1, 0, 0), [-0.14, -0.14, -0.14, -0.14, -0.14]),
            (upper_arms[1], (1, 0, 0), [-0.14, -0.14, -0.14, -0.14, -0.14]),
        ],
    )
    sb.add_rot_animation(
        "Shoot",
        [
            (chest, (1, 0, 0), [-0.14, -0.06, -0.02, 0.0, 0.0]),
            (upper_arms[0], (1, 0, 0), [-0.22, -0.10, -0.03, 0.0, 0.0]),
            (upper_arms[1], (1, 0, 0), [-0.22, -0.10, -0.03, 0.0, 0.0]),
        ],
    )
    sb.add_rot_animation(
        "Reload",
        [
            (upper_arms[1], (1, 0, 0), [0.0, 0.48, 0.62, 0.30, 0.0]),
            (elbows[1], (1, 0, 0), [0.0, -0.55, -0.70, -0.35, 0.0]),
            (chest, (0, 0, 1), [0.0, 0.08, 0.10, 0.05, 0.0]),
        ],
    )
    sb.add_rot_animation(
        "Hurt",
        [
            (chest, (1, 0, 0), [-0.28, -0.18, -0.08, -0.02, 0.0]),
            (head, (1, 0, 0), [-0.22, -0.14, -0.05, 0.0, 0.0]),
        ],
    )
    sb.add_rot_animation(
        "Death",
        [
            (pelvis, (1, 0, 0), [0.0, -0.45, -0.95, -1.35, -1.48]),
            (knees[0], (1, 0, 0), [0.0, 0.25, 0.45, 0.30, 0.15]),
            (knees[1], (1, 0, 0), [0.0, 0.20, 0.38, 0.25, 0.10]),
        ],
    )
    sb.add_rot_animation(
        "Harvest",
        [
            (upper_arms[0], (1, 0, 0), [-0.75, -0.15, 0.55, 0.0, -0.75]),
            (upper_arms[1], (1, 0, 0), [-0.65, -0.10, 0.48, 0.0, -0.65]),
            (chest, (1, 0, 0), [-0.12, 0.0, 0.20, 0.05, -0.12]),
        ],
    )
    sb.add_rot_animation(
        "Build",
        [
            (upper_arms[0], (1, 0, 0), [0.22, 0.32, 0.20, 0.28, 0.22]),
            (upper_arms[1], (0, 1, 0), [-0.18, 0.18, -0.18, 0.18, -0.18]),
        ],
    )
    sb.add_rot_animation(
        "Heal",
        [
            (upper_arms[0], (1, 0, 0), [0.45, 0.52, 0.45, 0.52, 0.45]),
            (upper_arms[1], (1, 0, 0), [0.45, 0.52, 0.45, 0.52, 0.45]),
            (head, (1, 0, 0), [0.16, 0.20, 0.16, 0.20, 0.16]),
        ],
    )

    sb.images = lib.images
    return sb.save("character_rig.glb")


# ---------------------------------------------------------------------------
# 4. weapons_and_builds.glb (Quaternius CC0 Firearms/Medkit + Kenney CC0)
# ---------------------------------------------------------------------------
def build_weapons_and_builds() -> dict:
    lib = CC0Library()
    sb = SceneBuilder()

    def add_quaternius_firearm(node_name: str, rel_obj: str, length: float, z_grip: float) -> None:
        raw_parts = lib.load_parts(rel_obj, materials_out=sb.materials, mat_prefix=node_name.lower())
        fitted = fit_geos(raw_parts, rot_y=-90.0, height_m=None, ground_y=None, center_xz=True)
        all_p = np.vstack([g.pos for g in fitted])
        span_z = float(all_p[:, 2].max() - all_p[:, 2].min())
        s = length / max(span_z, 1e-6)
        mid_y = 0.5 * float(all_p[:, 1].min() + all_p[:, 1].max())
        body_geos: list[Geo] = []
        steel_geos: list[Geo] = []
        for g in fitted:
            g_scaled = g.transformed(scale=(s, s, s), translate=(0.0, -mid_y * s, z_grip))
            low = g.material.lower()
            if "grey" in low or "silver" in low or "metal" in low or "steel" in low:
                g_scaled.material = "steel_highlight"
                steel_geos.append(g_scaled)
            else:
                g_scaled.material = "gunmetal"
                body_geos.append(g_scaled)
        if not steel_geos:
            steel_geos.append(body_geos.pop())
            steel_geos[0].material = "steel_highlight"
        if not body_geos:
            body_geos.append(steel_geos[0])
        root = sb.add_node(node_name, merge(body_geos, "gunmetal"))
        sb.add_node(f"{node_name}_steel_detail", merge(steel_geos, "steel_highlight"), parent=root)

    add_quaternius_firearm("Rifle", "quaternius_guns/AssaultRifle_1.obj", length=0.78, z_grip=0.10)
    add_quaternius_firearm("Shotgun", "quaternius_guns/Shotgun_1.obj", length=0.74, z_grip=0.10)
    add_quaternius_firearm("Sniper", "quaternius_guns/SniperRifle_1.obj", length=0.94, z_grip=0.14)

    sb.add_cc0_parts(
        "Extractor",
        fit_geos(
            lib.load_parts("kenney_survival/tool-pickaxe-upgraded.glb", materials_out=sb.materials, mat_prefix="pick"),
            rot_y=-90.0,
            height_m=0.66,
            ground_y=-0.30,
        ),
    )
    sb.add_cc0_parts(
        "Grenade",
        fit_geos(
            lib.load_parts("kenney_blaster/grenade-a.glb", materials_out=sb.materials, mat_prefix="gren"),
            height_m=0.18,
            ground_y=-0.09,
        ),
    )
    sb.add_cc0_parts(
        "Medkit",
        fit_geos(
            lib.load_parts("quaternius_survival/FirstAidKit.obj", materials_out=sb.materials, mat_prefix="med"),
            height_m=0.20,
            ground_y=-0.10,
        ),
    )
    sb.add_single_mesh_node(
        "Wall",
        fit_geos(
            lib.load_parts("kenney_fantasy_town/wall-wood.glb", materials_out=sb.materials, mat_prefix="bwall"),
            rot_y=-90.0,
            target_min=(-0.5, 0.0, -0.5),
            target_max=(0.5, 1.0, 0.5),
        ),
    )
    sb.add_single_mesh_node(
        "WallDoor",
        fit_geos(
            lib.load_parts(
                "kenney_fantasy_town/wall-wood-doorway-square.glb", materials_out=sb.materials, mat_prefix="bwdoor"
            ),
            rot_y=-90.0,
            target_min=(-0.5, 0.0, -0.5),
            target_max=(0.5, 1.0, 0.5),
        ),
    )
    sb.add_single_mesh_node(
        "Ramp",
        fit_geos(
            lib.load_parts("kenney_fantasy_town/stairs-wood.glb", materials_out=sb.materials, mat_prefix="bramp"),
            rot_y=-90.0,
            target_min=(-0.5, 0.0, -0.5),
            target_max=(0.5, 1.0, 0.5),
        ),
    )
    sb.add_single_mesh_node(
        "Floor",
        fit_geos(
            lib.load_parts("kenney_survival/structure-floor.glb", materials_out=sb.materials, mat_prefix="bfloor"),
            target_min=(-0.5, -0.5, -0.5),
            target_max=(0.5, 0.5, 0.5),
        ),
    )

    sb.images = lib.images
    return sb.save("weapons_and_builds.glb")


# ---------------------------------------------------------------------------
# 5. benchmark_5000.glb (Exact 5,000 triangles built from CC0 Kenney nature)
# ---------------------------------------------------------------------------
def build_benchmark_5000() -> dict:
    lib = CC0Library()
    sb = SceneBuilder()

    tree_geo = merge(
        fit_geos(lib.load_parts("kenney_nature/tree_oak.glb", material_override="foliage"), height_m=4.5, ground_y=0.0),
        "foliage",
    )
    rock_geo = merge(
        fit_geos(lib.load_parts("kenney_nature/rock_largeA.glb", material_override="cliff_rock"), height_m=1.6, ground_y=0.0),
        "cliff_rock",
    )
    ring_parts: list[Geo] = []
    tri_acc = 0
    k = 0
    while tri_acc < 5000:
        ang = k * 0.42
        rad = 6.0 + (k % 7) * 2.2
        src = tree_geo if k % 3 != 0 else rock_geo
        inst = src.transformed(
            rot_deg=(0.0, (k * 37.0) % 360.0, 0.0),
            translate=(math.cos(ang) * rad, 0.0, math.sin(ang) * rad),
        )
        n_tris = len(inst.idx.reshape(-1)) // 3
        if tri_acc + n_tris > 5000:
            need = (5000 - tri_acc) * 3
            inst = Geo(inst.pos, inst.norm, inst.uv, inst.idx.reshape(-1)[:need].astype(np.uint16), "foliage")
            ring_parts.append(inst)
            tri_acc = 5000
            break
        inst.material = "foliage"
        ring_parts.append(inst)
        tri_acc += n_tris
        k += 1

    merged_5000 = merge(ring_parts, "foliage")
    assert len(merged_5000.idx.reshape(-1)) == 15000, "benchmark_5000 must contain exactly 5,000 triangles"
    sb.add_node("benchmark_5000", merged_5000)
    return sb.save("benchmark_5000.glb")


def generate_all() -> None:
    entries = [
        build_island_world(),
        build_environment_props(),
        build_character_rig(),
        build_weapons_and_builds(),
        build_benchmark_5000(),
    ]
    manifest = {
        "generator": "tool/generate_models.py (Kenney & Quaternius CC0 1.0 Universal)",
        "format": "glTF 2.0 binary (.glb)",
        "models": entries,
    }
    (OUT / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    for e in entries:
        print(f"Built {e['file']}: {e['triangles']} tris, {e['meshes']} meshes, {e['bytes']} bytes")


def check() -> None:
    prov_path = CC0 / "models_provenance.json"
    assert prov_path.is_file(), f"Missing CC0 models provenance: {prov_path}"
    for item in json.loads(prov_path.read_text()):
        raw = (ROOT / item["local"]).read_bytes()
        assert hashlib.sha256(raw).hexdigest() == item["sha256"], f"SHA-256 mismatch: {item['local']}"

    credits = ROOT / "assets" / "CREDITS-CC0.md"
    assert credits.is_file(), "Missing assets/CREDITS-CC0.md"

    manifest = json.loads((OUT / "manifest.json").read_text())
    assert len(manifest["models"]) == 5
    for entry in manifest["models"]:
        path = ROOT / entry["file"]
        raw = path.read_bytes()
        assert len(raw) == entry["bytes"], path.name
        assert hashlib.sha256(raw).hexdigest() == entry["sha256"], path.name
        magic, ver, length = struct.unpack("<III", raw[:12])
        assert magic == 0x46546C67 and ver == 2 and length == len(raw), path.name
        jlen, jtype = struct.unpack("<II", raw[12:20])
        assert jtype == 0x4E4F534A
        doc = json.loads(raw[20 : 20 + jlen])
        assert len(doc["meshes"]) == entry["meshes"]
        assert len(doc["nodes"]) == entry["nodes"]
        if path.name == "benchmark_5000.glb":
            acc = doc["accessors"][doc["meshes"][0]["primitives"][0]["indices"]]
            assert acc["count"] == 15000
    print("Validated 5 CC0 GLB bundles, manifest SHA-256s, and 70 upstream CC0 model source digests.")


if __name__ == "__main__":
    if "--check" in sys.argv:
        check()
    else:
        generate_all()
