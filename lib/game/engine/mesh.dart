import 'dart:math' as math;
import 'dart:ui';

import '../entities/entities.dart';
import '../animation/rig.dart';
import '../../core/profile/player_profile.dart';
import 'math3d.dart';
import 'render_resources.dart';
import 'weapon_mesh.dart';

class Face3 {
  const Face3(this.vertices, this.color,
      {this.material = SurfaceMaterial.fabric, this.uv});
  final SurfaceMaterial material;
  final List<Offset>? uv;

  /// Object-space planar mapping, preserved by the rig as vertices animate.
  List<Offset> get textureUV {
    if (uv != null) return uv!;
    final n = (vertices[1] - vertices[0]).cross(vertices[2] - vertices[0]);
    return vertices
        .map((p) => n.y.abs() >= n.x.abs() && n.y.abs() >= n.z.abs()
            ? Offset(p.x * .5, p.z * .5)
            : n.x.abs() > n.z.abs()
                ? Offset(p.z * .5, p.y * .5)
                : Offset(p.x * .5, p.y * .5))
        .toList(growable: false);
  }

  final List<Vec3> vertices;
  final Color color;
}

/// Articulated, UV-mapped meshes. Assets are generated locally, never fetched at runtime.
abstract final class Meshes {
  static Color shade(Color color, double factor) => Color.fromARGB(
        (color.a * 255).round(),
        (color.r * 255 * factor).round().clamp(0, 255).toInt(),
        (color.g * 255 * factor).round().clamp(0, 255).toInt(),
        (color.b * 255 * factor).round().clamp(0, 255).toInt(),
      );

  static List<Face3> box(Vec3 base, Vec3 size, Color color, {double yaw = 0}) {
    final x = size.x / 2;
    final z = size.z / 2;
    final v = <Vec3>[
      Vec3(-x, 0, -z),
      Vec3(x, 0, -z),
      Vec3(x, 0, z),
      Vec3(-x, 0, z),
      Vec3(-x, size.y, -z),
      Vec3(x, size.y, -z),
      Vec3(x, size.y, z),
      Vec3(-x, size.y, z),
    ].map((p) => base + p.rotateY(yaw)).toList(growable: false);
    return [
      Face3([v[0], v[1], v[5], v[4]], shade(color, 0.75)),
      Face3([v[1], v[2], v[6], v[5]], shade(color, 0.85)),
      Face3([v[2], v[3], v[7], v[6]], color),
      Face3([v[3], v[0], v[4], v[7]], shade(color, 0.9)),
      Face3([v[4], v[5], v[6], v[7]], shade(color, 1.15)),
    ];
  }

  static List<Face3> cone(
    Vec3 base,
    double radius,
    double height,
    Color color, {
    int sides = 6,
  }) {
    return List.generate(sides, (i) {
      final a = i * math.pi * 2 / sides;
      final b = (i + 1) * math.pi * 2 / sides;
      return Face3([
        base + Vec3(math.cos(a) * radius, 0, math.sin(a) * radius),
        base + Vec3(0, height, 0),
        base + Vec3(math.cos(b) * radius, 0, math.sin(b) * radius),
      ], shade(color, 0.78 + (i % 3) * 0.13));
    });
  }

  static List<Face3> obstacle(Obstacle o,
          {Color? overrideColor, bool low = false}) =>
      _obstacleGeometry(o, overrideColor: overrideColor, low: low)
          .map((f) => Face3(f.vertices, f.color,
              uv: f.textureUV,
              material:
                  o.kind == ObstacleKind.tree && f.color.g > f.color.r * 1.1
                      ? SurfaceMaterial.grass
                      : o.metal
                          ? SurfaceMaterial.metal
                          : o.stone || o.kind == ObstacleKind.rock
                              ? SurfaceMaterial.stone
                              : SurfaceMaterial.wood))
          .toList(growable: false);

  static List<Face3> _obstacleGeometry(Obstacle o,
      {Color? overrideColor, bool low = false}) {
    final p = o.position;
    final color = overrideColor ??
        (o.metal
            ? const Color(0xFF909B98)
            : o.stone
                ? const Color(0xFFA6A18D)
                : const Color(0xFFBF8F59));
    if (low && o.kind == ObstacleKind.tree)
      { return [
        ...armor(p, .7, o.size.y * .65, .7, const Color(0xff886651)),
        ...ellipsoid(p + Vec3(0, o.size.y * .7, 0), const Vec3(2.6, 2.3, 2.3),
            const Color(0xff6e934d),
            sides: 5, rings: 2)
      ]; }
    if (low && o.kind == ObstacleKind.rock)
      { return ellipsoid(
          p + Vec3(0, o.size.y * .4, 0),
          Vec3(o.size.x * .65, o.size.y * .65, o.size.z * .6),
          const Color(0xff9c9988),
          sides: 5,
          rings: 2); }
    switch (o.kind) {
      case ObstacleKind.tree:
        return [
          ...armor(p, .70, o.size.y * .65, .70, const Color(0xFF886651)),
          ...ellipsoid(p + Vec3(0, o.size.y * .58, 0),
              const Vec3(2.6, 1.8, 2.3), const Color(0xFF587B43),
              sides: 7, rings: 3),
          ...ellipsoid(p + Vec3(.3, o.size.y * .78, .2),
              const Vec3(2.0, 1.7, 1.9), const Color(0xFF849B57),
              sides: 6, rings: 3),
          ...ellipsoid(p + Vec3(-.6, o.size.y * .62, .5),
              const Vec3(1.8, 1.5, 1.8), const Color(0xFF6B8849),
              sides: 5, rings: 2),
        ];
      case ObstacleKind.rock:
        return [
          ...ellipsoid(
              p + Vec3(0, o.size.y * .4, 0),
              Vec3(o.size.x * .65, o.size.y * .65, o.size.z * .6),
              const Color(0xFF9C9988),
              sides: 6,
              rings: 3),
          if (o.stone)
            { ...ellipsoid(
                p + Vec3(0, o.size.y * .88, 0),
                Vec3(o.size.x * .5, .16, o.size.z * .45),
                const Color(0xFF639D73),
                sides: 5,
                rings: 2),
        ]; }
      case ObstacleKind.ramp:
        final w = o.size.x / 2;
        final d = o.size.z / 2;
        final h = o.size.y;
        final v = [
          Vec3(-w, 0, -d),
          Vec3(w, 0, -d),
          Vec3(-w, h, d),
          Vec3(w, h, d),
          Vec3(-w, 0, d),
          Vec3(w, 0, d),
        ].map((v) => p + v.rotateY(o.yaw)).toList(growable: false);
        return [
          Face3([v[0], v[1], v[3], v[2]], Meshes.shade(color, 1.12)),
          Face3([v[0], v[2], v[4]], Meshes.shade(color, 0.85)),
          Face3([v[1], v[5], v[3]], Meshes.shade(color, 0.72)),
          Face3([v[4], v[2], v[3], v[5]], color),
          // Narrow planks make the inclined surface legible.
          for (var i = 1; i < 8; i++)
            Face3([
              p +
                  Vec3(
                    -w,
                    h * i / 8 + 0.012,
                    -d + o.size.z * i / 8,
                  ).rotateY(o.yaw),
              p +
                  Vec3(
                    w,
                    h * i / 8 + 0.012,
                    -d + o.size.z * i / 8,
                  ).rotateY(o.yaw),
              p +
                  Vec3(
                    w,
                    h * i / 8 + 0.012,
                    -d + o.size.z * i / 8 + 0.06,
                  ).rotateY(o.yaw),
              p +
                  Vec3(
                    -w,
                    h * i / 8 + 0.012,
                    -d + o.size.z * i / 8 + 0.06,
                  ).rotateY(o.yaw),
            ], Meshes.shade(color, 0.7)),
        ];
      case ObstacleKind.floor:
      case ObstacleKind.crate:
      case ObstacleKind.wall:
        return [
          ...box(p, o.size, color, yaw: o.yaw),
          if (overrideColor == null)
            { for (final offset in [-0.3, 0.3])
              ...box(
                p +
                    Vec3(
                      o.size.x * offset,
                      0,
                      -o.size.z / 2 - 0.035,
                    ).rotateY(o.yaw),
                Vec3(0.13, o.size.y, 0.1),
                shade(color, 0.72),
                yaw: o.yaw,
              ),
        ]; }
    }
  }

  static List<Face3> ellipsoid(Vec3 center, Vec3 radius, Color color,
      {int sides = 7,
      int rings = 3,
      SurfaceMaterial material = SurfaceMaterial.fabric}) {
    Vec3 vertex(int ring, int side) {
      final a = math.pi * ring / rings;
      final b = math.pi * 2 * side / sides;
      return center +
          Vec3(math.sin(a) * math.cos(b) * radius.x, math.cos(a) * radius.y,
              math.sin(a) * math.sin(b) * radius.z);
    }

    return [
      for (var r = 0; r < rings; r++)
        for (var i = 0; i < sides; i++)
          Face3(
              [
                vertex(r, i),
                vertex(r + 1, i),
                vertex(r + 1, i + 1),
                vertex(r, i + 1)
              ],
              color,
              material: material,
              uv: [
                Offset(i / sides, r / rings),
                Offset(i / sides, (r + 1) / rings),
                Offset((i + 1) / sides, (r + 1) / rings),
                Offset((i + 1) / sides, r / rings)
              ])
    ];
  }

  static List<Face3> armor(
      Vec3 base, double width, double height, double depth, Color color,
      {double taper = .8}) {
    // Beveled octagonal section; broad shoulders and tapered waist.
    final ring = <Vec3>[];
    for (var i = 0; i < 8; i++) {
      final a = math.pi * 2 * (i + .5) / 8;
      ring.add(Vec3(math.cos(a) * width / 2, 0, math.sin(a) * depth / 2));
    }
    final low =
        ring.map((p) => base + Vec3(p.x * taper, 0, p.z * taper)).toList();
    final high = ring.map((p) => base + Vec3(p.x, height, p.z)).toList();
    return [
      for (var i = 0; i < 8; i++)
        Face3([low[i], low[(i + 1) % 8], high[(i + 1) % 8], high[i]], color),
      Face3(high, color)
    ];
  }

  static List<Face3> actor(Actor actor,
      {bool enemy = false, double time = 0, bool moving = false}) {
    final pose = actor.pose;
    final skin = Color(
        enemy ? 0xFFBD7755 : Appearance.skinColors[actor.appearance.skin]);
    final accent = Color(Appearance.weaponColors[actor.appearance.weapon]);
    const dark = Color(0xFF4C554B);
    const joint = Color(0xFF7D7B69);
    final swing = math.sin(pose.gait) * pose.stride * .65;
    RigNode leg(double side) {
      final phase = side < 0 ? swing : -swing;
      return RigNode(
          offset: Vec3(side * .23, 0, 0),
          rotation: Vec3(phase, 0, 0),
          mesh: armor(const Vec3(0, -.43, 0), .30, .43, .32, dark),
          children: [
            RigNode(
                offset: const Vec3(0, -.43, 0),
                rotation: Vec3(math.max(0, -phase) * 1.2 + pose.crouch, 0, 0),
                mesh: [
                  ...ellipsoid(Vec3.zero, const Vec3(.16, .12, .16), skin,
                      sides: 5, rings: 2),
                  ...armor(const Vec3(0, -.39, 0), .25, .39, .27, joint)
                ],
                children: [
                  RigNode(
                      offset: const Vec3(0, -.39, .07),
                      mesh: ellipsoid(
                          Vec3.zero, const Vec3(.18, .12, .29), dark,
                          sides: 6, rings: 2)),
                ]),
          ]);
    }

    RigNode arm(double side) {
      final angle = actor.gliding
          ? -2.7
          : -.65 -
              pose.combat * .45 -
              pose.build * .3 +
              (side < 0 ? swing : -swing) * .55;
      return RigNode(
          offset: Vec3(side * .49, .52, 0),
          rotation: Vec3(angle - (actor.extracting ? pose.recoil * 1.9 : 0), 0,
              actor.gliding ? side * .2 : side * -.12),
          mesh: [
            ...ellipsoid(Vec3.zero, const Vec3(.22, .20, .23), skin,
                sides: 6, rings: 2),
            ...armor(const Vec3(0, -.36, 0), .24, .36, .25, skin)
          ],
          children: [
            RigNode(
                offset: const Vec3(0, -.35, 0),
                rotation: Vec3(-.9 - pose.reload * .9, 0, 0),
                mesh: armor(const Vec3(0, -.34, 0), .22, .34, .24, joint),
                children: [
                  RigNode(
                      offset: const Vec3(0, -.34, 0),
                      mesh: [
                        ...box(const Vec3(0, -.08, -.04),
                            const Vec3(.17, .13, .18), const Color(0xFFC6A17E)),
                        for (var finger = 0; finger < 3; finger++)
                          ...box(
                              Vec3(-.065 + finger * .045, -.08, .1),
                              const Vec3(.035, .07, .11),
                              const Color(0xFFC6A17E)),
                        ...box(const Vec3(.09, -.04, .02),
                            const Vec3(.06, .08, .08), const Color(0xFFC6A17E)),
                      ],
                      children: side > 0 && pose.build < .5
                          ? [
                              RigNode(
                                  rotation: const Vec3(1.55, 0, 0),
                                  offset: Vec3(0, 0, -pose.recoil * .13),
                                  mesh: WeaponMeshes.make(
                                      actor.extracting
                                          ? WeaponSlot.pickaxe
                                          : actor.weapon,
                                      accent)),
                            ]
                          : []),
                ]),
          ]);
    }

    final backpack = actor.appearance.backpack;
    final torso = RigNode(
        offset: Vec3(0, .93 - pose.crouch * .35 + pose.breath, 0),
        rotation: Vec3(pose.stride * .09, 0, pose.lean),
        mesh: [
          ...armor(Vec3.zero, .84, .23, .48, dark, taper: .85),
          ...armor(const Vec3(0, .24, 0), 1.04, .43, .56, skin, taper: .78),
          ...box(const Vec3(-.32, .18, .27), const Vec3(.22, .23, .12), joint),
          ...box(const Vec3(.32, .18, .27), const Vec3(.22, .23, .12), joint),
          ...box(const Vec3(0, .03, .27), const Vec3(.7, .08, .07), joint),
          ...armor(const Vec3(0, .06, .24), .56, .36, .15, dark),
          ...ellipsoid(
              Vec3(0, .31, -.32),
              Vec3(backpack == 1 ? .40 : .29, .33, .21),
              backpack == 2 ? accent : joint,
              sides: 6,
              rings: 2),
          ...box(const Vec3(0, .33, .34), const Vec3(.12, .10, .035), accent),
          if (backpack == 1)
            { ...cone(const Vec3(-.3, .07, -.36), .12, .6, accent, sides: 5),
          if (backpack == 1)
            ...cone(const Vec3(.3, .07, -.36), .12, .6, accent, sides: 5),
        ],
        children: [
          RigNode(
              rotation: Vec3(0, wrapAngle(actor.legsYaw - actor.yaw), 0),
              children: [leg(-1), leg(1)]),
          arm(-1),
          arm(1),
          RigNode(
              offset: const Vec3(0, .84, .015),
              rotation: Vec3(-pose.combat * .08, math.sin(time * .7) * .035, 0),
              mesh: [
                ...ellipsoid(Vec3.zero, const Vec3(.27, .29, .25),
                    const Color(0xFFC6A17E),
                    sides: 7, rings: 3, material: SurfaceMaterial.skin),
                ...ellipsoid(
                    const Vec3(0, .1, -.02), const Vec3(.32, .25, .3), skin,
                    sides: 8, rings: 3),
                ...box(const Vec3(0, .03, .25), const Vec3(.5, .12, .05),
                    const Color(0xFF8FA5A6)),
                ...box(
                    const Vec3(-.3, -.03, 0), const Vec3(.07, .18, .18), joint),
                ...box(
                    const Vec3(.3, -.03, 0), const Vec3(.07, .18, .18), joint),
              ]),
          if (pose.build > .05)
            RigNode(
                offset: const Vec3(0, .05, .8),
                rotation: const Vec3(-.35, 0, 0),
                mesh: [
                  ...box(Vec3.zero, const Vec3(.9, .025, .65),
                      Color.fromRGBO(153, 174, 179, pose.build * .7)),
                  for (var i = 0; } i < 4; i++)
                    ...box(Vec3(-.35 + i * .23, .03, 0),
                        const Vec3(.012, .008, .6), const Color(0xBBE1D7B8)),
                ]),
        ]);
    final root = RigNode(
        offset: actor.position +
            Vec3(
                0,
                moving ? pose.stride * math.sin(pose.gait * 2).abs() * .035 : 0,
                0),
        rotation: Vec3(0, actor.yaw, 0),
        children: [torso]);
    var faces = root.bake();
    if (actor.gliding) {
      faces = [...faces, ...glider(actor)];
    }
    if (actor.grounded && faces.isNotEmpty) {
      var lowest = double.infinity;
      for (final face in faces) {
        for (final v in face.vertices) {
          lowest = math.min(lowest, v.y);
        }
      }
      final lift = actor.position.y - lowest;
      faces = faces
          .map((f) => Face3(
              f.vertices
                  .map((v) => v + Vec3(0, lift, 0))
                  .toList(growable: false),
              f.color,
              uv: f.textureUV,
              material: f.material))
          .toList(growable: false);
    }
    if (!actor.alive) {
      final visible = faces
          .where((f) =>
              f.vertices.first.y - actor.position.y > actor.dissolve * 2.3)
          .toList();
      return visible
          .map((f) => Face3(
              f.vertices,
              f.color.withValues(
                  alpha: (1 - actor.dissolve).clamp(0.0, 1.0).toDouble()),
              uv: f.textureUV,
              material: f.material))
          .toList();
    }
    return faces;
  }

  static List<Face3> glider(Actor actor) {
    final base = actor.position;
    final canopy = <Face3>[];
    for (var i = 0; i < 6; i++) {
      final x = -2.4 + i * .8;
      canopy.add(Face3([
        base + Vec3(x, 3.9 - x * x * .08, -.5).rotateY(actor.yaw),
        base +
            Vec3(x + .8, 3.9 - (x + .8) * (x + .8) * .08, -.5)
                .rotateY(actor.yaw),
        base + Vec3(x + .8, 3.6, 1.2).rotateY(actor.yaw),
        base + Vec3(x, 3.6, 1.2).rotateY(actor.yaw)
      ], i.isEven ? const Color(0xFFDEC57D) : const Color(0xFF7B9393)));
    }
    for (final side in [-1.0, 1.0]) {
      final a = base + Vec3(side * .5, 1.5, 0).rotateY(actor.yaw);
      final b = base + Vec3(side * 2, 3.55, .3).rotateY(actor.yaw);
      final r = const Vec3(.022, 0, .022);
      canopy.add(Face3([a - r, a + r, b + r, b - r], const Color(0xFF6E7565),
          material: SurfaceMaterial.metal));
    }
    return canopy;
  }

  static Color rarityColor(WeaponRarity rarity) => switch (rarity) {
        WeaponRarity.common => const Color(0xFFB8B6A6),
        WeaponRarity.rare => const Color(0xFF728F9A),
        WeaponRarity.epic => const Color(0xFFAF8565),
        WeaponRarity.legendary => const Color(0xFFFFD568),
      };
  static Color lootColor(LootKind kind) => switch (kind) {
        LootKind.health => const Color(0xFF7F9A59),
        LootKind.shield => const Color(0xFF7B9EA6),
        LootKind.ammo => const Color(0xFFFFD45A),
        LootKind.wood => const Color(0xFFDD9B60),
        LootKind.stone => const Color(0xFFBDCCEA),
        LootKind.weapon => const Color(0xFF7B9196),
        LootKind.chest => const Color(0xFFFFD568),
      };
}
