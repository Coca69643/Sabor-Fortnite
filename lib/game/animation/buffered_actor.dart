import '../../core/profile/player_profile.dart';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';
import '../engine/math3d.dart';
import '../engine/mesh.dart';
import '../engine/mesh_buffer.dart';
import '../engine/render_resources.dart';
import '../engine/weapon_mesh.dart';
import '../entities/entities.dart';

/// Fixed skeleton and local anatomical meshes. Construction happens on match
/// setup, not paint. Each frame only numeric matrices/positions are rewritten.
class BufferedActor {
  BufferedActor(Actor actor, {bool low = false}) : output = MeshBuffer(2400) {
    final skin = Color(actor is Bot
        ? 0xffb57858
        : Appearance.skinColors[actor.appearance.skin]);
    final sides = low ? 5 : 7, rings = low ? 2 : 3;
    void shape(int bone, Vec3 center, Vec3 radius, Color color,
        {SurfaceMaterial material = SurfaceMaterial.fabric}) {
      _bones.add(bone);
      _parts.add(MeshBuffer.compile(Meshes.ellipsoid(center, radius, color,
          sides: sides, rings: rings, material: material)));
    }

    shape(1, const Vec3(0, 0, 0), const Vec3(.34, .23, .22),
        const Color(0xff51584b));
    shape(2, const Vec3(0, .17, 0), const Vec3(.46, .36, .26), skin);
    shape(2, const Vec3(0, .12, .2), const Vec3(.34, .25, .11),
        const Color(0xff66745a));
    shape(16, Vec3.zero, const Vec3(.3, .36, .18), const Color(0xff8d8167));
    shape(3, Vec3.zero, const Vec3(.24, .28, .23), const Color(0xffc6a17e),
        material: SurfaceMaterial.skin);
    shape(3, const Vec3(0, .12, -.02), const Vec3(.29, .22, .28), skin);
    shape(3, const Vec3(0, .02, .215), const Vec3(.23, .09, .065),
        const Color(0xff7e9b9e),
        material: SurfaceMaterial.metal);
    for (final b in [4, 7]) {
      shape(b, const Vec3(0, -.15, 0), const Vec3(.18, .28, .18), skin);
    }
    for (final b in [5, 8]) {
      shape(b, const Vec3(0, -.17, 0), const Vec3(.13, .23, .14),
          const Color(0xff7b826e));
    }
    for (final b in [6, 9]) {
      shape(b, Vec3.zero, const Vec3(.105, .12, .13), const Color(0xffb89a7b),
          material: SurfaceMaterial.skin);
    }
    for (final b in [10, 13]) {
      shape(b, const Vec3(0, -.19, 0), const Vec3(.17, .27, .18),
          const Color(0xff4f5c4e));
    }
    for (final b in [11, 14]) {
      shape(b, Vec3.zero, const Vec3(.15, .12, .17), skin);
      shape(b, const Vec3(0, -.19, 0), const Vec3(.13, .25, .14),
          const Color(0xff77816a));
    }
    for (final b in [12, 15]) {
      shape(b, const Vec3(0, .025, .08), const Vec3(.15, .10, .26),
          const Color(0xff4b5348));
    }
    _bones.add(17);
    _parts.add(
        MeshBuffer.compile(Meshes.glider(Actor(Vec3.zero)), doubleSided: true));
    for (final slot in WeaponSlot.values) {
      _weapons.add(
          MeshBuffer.compile(WeaponMeshes.make(slot, const Color(0xffc5ad75))));
    }
  }
  final MeshBuffer output;
  final List<int> _bones = [];
  final List<MeshBuffer> _parts = [], _weapons = [];
  final Float64List _matrix = Float64List(18 * 12);
  static const _parents = [
    -1,
    0,
    1,
    2,
    2,
    4,
    5,
    2,
    7,
    8,
    1,
    10,
    11,
    1,
    13,
    14,
    2,
    0
  ];
  void _bone(
      int b, double tx, double ty, double tz, double rx, double ry, double rz) {
    final a = b * 12, parent = _parents[b];
    final cx = math.cos(rx),
        sx = math.sin(rx),
        cy = math.cos(ry),
        sy = math.sin(ry),
        cz = math.cos(rz),
        sz = math.sin(rz);
    // Y * Z * X local rotation. All 12 components are scalars, not matrices/Vec3 objects.
    final r00 = cy * cz,
        r01 = -cy * sz * cx + sy * sx,
        r02 = cy * sz * sx + sy * cx;
    final r10 = sz, r11 = cz * cx, r12 = -cz * sx;
    final r20 = -sy * cz,
        r21 = sy * sz * cx + cy * sx,
        r22 = -sy * sz * sx + cy * cx;
    if (parent < 0) {
      _matrix[a] = r00;
      _matrix[a + 1] = r01;
      _matrix[a + 2] = r02;
      _matrix[a + 3] = tx;
      _matrix[a + 4] = r10;
      _matrix[a + 5] = r11;
      _matrix[a + 6] = r12;
      _matrix[a + 7] = ty;
      _matrix[a + 8] = r20;
      _matrix[a + 9] = r21;
      _matrix[a + 10] = r22;
      _matrix[a + 11] = tz;
      return;
    }
    final p = parent * 12;
    for (var row = 0; row < 3; row++) {
      final q = p + row * 4, d = a + row * 4;
      final x = _matrix[q], y = _matrix[q + 1], z = _matrix[q + 2];
      _matrix[d] = x * r00 + y * r10 + z * r20;
      _matrix[d + 1] = x * r01 + y * r11 + z * r21;
      _matrix[d + 2] = x * r02 + y * r12 + z * r22;
      _matrix[d + 3] = x * tx + y * ty + z * tz + _matrix[q + 3];
    }
  }

  void update(Actor actor) {
    final pose = actor.pose;
    final stride = math.sin(pose.gait) * pose.stride * .65;
    final lift = actor.grounded ? 0.0 : .08;
    _bone(0, actor.position.x, actor.position.y + lift, actor.position.z, 0,
        actor.yaw, 0);
    _bone(1, 0, .94 - pose.crouch * .12 + pose.breath, 0, 0,
        actor.legsYaw - actor.yaw, 0);
    _bone(
        2, 0, .23, 0, pose.stride * .07, actor.yaw - actor.legsYaw, pose.lean);
    _bone(3, 0, .65, 0, -pose.combat * .08, 0, 0);
    _bone(16, 0, .2, -.3, 0, 0, 0);
    // Support hand reaches across to the fore-end; main hand owns the weapon.
    _bone(4, -.4, .4, 0, actor.gliding ? -2.6 : -1.05 - pose.combat * .15, -.55,
        actor.gliding ? -.3 : .48);
    _bone(5, 0, -.33, 0, -.82 - pose.reload * .7, .25, 0);
    _bone(6, 0, -.32, .02, 0, 0, 0);
    _bone(
        7,
        .4,
        .4,
        0,
        actor.gliding
            ? -2.6
            : -.9 -
                pose.combat * .3 -
                (actor.extracting ? pose.recoil * 1.8 : 0),
        .1,
        actor.gliding ? .3 : -.18);
    _bone(8, 0, -.33, 0, -.9 - pose.reload, .05, 0);
    _bone(9, 0, -.32, .02, 0, 0, 0);
    _bone(10, -.2, 0, 0, stride, 0, 0);
    _bone(11, 0, -.4, 0, math.max(0, -stride) * 1.1 + pose.crouch * .3, 0, 0);
    _bone(12, 0, -.43, .02, 0, 0, 0);
    _bone(13, .2, 0, 0, -stride, 0, 0);
    _bone(14, 0, -.4, 0, math.max(0, stride) * 1.1 + pose.crouch * .3, 0, 0);
    _bone(15, 0, -.43, .02, 0, 0, 0);
    _bone(17, 0, 0, 0, 0, 0, 0);
    output.count = 0;
    for (var i = 0; i < _parts.length; i++) {
      final bone = _bones[i];
      if (bone == 17 && !actor.gliding) {
        continue;
      }
      _write(_parts[i], bone, actor);
    }
    _write(_weapons[actor.extracting ? 0 : actor.weapon.index], 9, actor,
        weapon: true);
    // Align soles to physics even during stride/crouch, without a mesh/list rebuild.
    if (actor.grounded) {
      var min = double.infinity;
      for (var i = 1; i < output.count * 9; i += 3) {
        if (output.xyz[i] < min) min = output.xyz[i];
      }
      final dy = actor.position.y - min;
      for (var i = 1; i < output.count * 9; i += 3) {
        output.xyz[i] += dy;
      }
    }
    output.cx = actor.position.x;
    output.cy = actor.position.y + 1;
    output.cz = actor.position.z;
    output.radius = actor.gliding ? 4.5 : 1.7;
  }

  void _write(MeshBuffer mesh, int bone, Actor actor, {bool weapon = false}) {
    final m = bone * 12;
    for (var t = 0; t < mesh.count; t++) {
      if (output.count == output.capacity) return;
      final out = output.count++;
      output.materials[out] = mesh.materials[t];
      output.twoSided[out] = mesh.twoSided[t];
      for (var k = 0; k < 3; k++) {
        final a = t * 9 + k * 3, b = out * 9 + k * 3;
        final x = mesh.xyz[a], yy = mesh.xyz[a + 1], zz = mesh.xyz[a + 2];
        final y = weapon ? -zz : yy, z = weapon ? yy - poseRecoil(actor) : zz;
        output.xyz[b] = _matrix[m] * x +
            _matrix[m + 1] * y +
            _matrix[m + 2] * z +
            _matrix[m + 3];
        output.xyz[b + 1] = _matrix[m + 4] * x +
            _matrix[m + 5] * y +
            _matrix[m + 6] * z +
            _matrix[m + 7];
        output.xyz[b + 2] = _matrix[m + 8] * x +
            _matrix[m + 9] * y +
            _matrix[m + 10] * z +
            _matrix[m + 11];
        output.uv[out * 6 + k * 2] = mesh.uv[t * 6 + k * 2];
        output.uv[out * 6 + k * 2 + 1] = mesh.uv[t * 6 + k * 2 + 1];
        final color = mesh.colors[t * 3 + k];
        output.colors[out * 3 + k] = actor.alive
            ? color
            : (((255 * (1 - actor.dissolve)).round().clamp(0, 255) << 24) |
                (color & 0xffffff));
      }
      output.computeNormal(out);
    }
  }

  double poseRecoil(Actor actor) => actor.pose.recoil * .1;
}
