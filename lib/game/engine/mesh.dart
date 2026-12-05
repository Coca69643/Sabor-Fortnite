import 'dart:math' as math;
import 'dart:ui';

import '../entities/entities.dart';
import '../animation/rig.dart';
import '../../core/profile/player_profile.dart';
import 'math3d.dart';

class Face3 {
  const Face3(this.vertices, this.color);
  final List<Vec3> vertices;
  final Color color;
}

/// Small flat-shaded procedural meshes. No textures, models or network assets.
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

  static List<Face3> obstacle(Obstacle o, {Color? overrideColor}) {
    final p = o.position;
    final color = overrideColor ??
        (o.metal
            ? const Color(0xFF909B98)
            : o.stone
                ? const Color(0xFFA6A18D)
                : const Color(0xFFBF8F59));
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
            ...ellipsoid(
                p + Vec3(0, o.size.y * .88, 0),
                Vec3(o.size.x * .5, .16, o.size.z * .45),
                const Color(0xFF639D73),
                sides: 5,
                rings: 2),
        ];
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
            for (final offset in [-0.3, 0.3])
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
        ];
    }
  }

  static List<Face3> ellipsoid(Vec3 center, Vec3 radius, Color color,
      {int sides = 7, int rings = 3}) {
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
          Face3([
            vertex(r, i),
            vertex(r + 1, i),
            vertex(r + 1, i + 1),
            vertex(r, i + 1)
          ], color)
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
      final angle = -.65 -
          pose.combat * .45 -
          pose.build * .3 +
          (side < 0 ? swing : -swing) * .55;
      return RigNode(
          offset: Vec3(side * .49, .52, 0),
          rotation: Vec3(angle - (actor.extracting ? pose.recoil * 1.9 : 0), 0,
              side * -.12),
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
                      mesh: ellipsoid(
                          Vec3.zero, const Vec3(.13, .13, .14), dark,
                          sides: 5, rings: 2),
                      children: side > 0 && pose.build < .5
                          ? [
                              RigNode(
                                  rotation: const Vec3(1.55, 0, 0),
                                  offset: Vec3(0, 0, -pose.recoil * .13),
                                  mesh: actor.extracting
                                      ? [
                                          ...box(
                                              const Vec3(0, -.06, 0),
                                              const Vec3(.10, .12, 1.15),
                                              joint),
                                          ...box(
                                              const Vec3(0, -.15, .85),
                                              const Vec3(.85, .20, .22),
                                              accent),
                                          ...cone(const Vec3(.35, -.18, .85),
                                              .14, .45, accent,
                                              sides: 4),
                                        ]
                                      : [
                                          ...armor(const Vec3(0, -.05, .12),
                                              .20, .20, .72, dark),
                                          ...box(
                                              const Vec3(0, -.03, .45),
                                              const Vec3(.09, .10, .62),
                                              accent),
                                          ...box(const Vec3(0, -.22, .08),
                                              const Vec3(.10, .24, .16), joint),
                                          ...box(
                                              const Vec3(0, .12, .15),
                                              const Vec3(.09, .06, .22),
                                              accent),
                                        ])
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
          ...armor(Vec3.zero, 1.04, .67, .56, skin, taper: .66),
          ...armor(const Vec3(0, .06, .24), .56, .36, .15, dark),
          ...ellipsoid(
              Vec3(0, .31, -.32),
              Vec3(backpack == 1 ? .40 : .29, .33, .21),
              backpack == 2 ? accent : joint,
              sides: 6,
              rings: 2),
          ...box(const Vec3(0, .33, .34), const Vec3(.12, .10, .035), accent),
          if (backpack == 1)
            ...cone(const Vec3(-.3, .07, -.36), .12, .6, accent, sides: 5),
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
                    sides: 7, rings: 3),
                ...armor(const Vec3(0, .1, 0), .61, .2, .55, skin),
                ...box(const Vec3(0, .1, .21), const Vec3(.62, .05, .3), skin),
                ...box(const Vec3(0, -.01, .235), const Vec3(.29, .04, .035),
                    dark),
              ]),
          if (pose.build > .05)
            RigNode(
                offset: const Vec3(0, .05, .8),
                rotation: const Vec3(-.35, 0, 0),
                mesh: [
                  ...box(Vec3.zero, const Vec3(.9, .025, .65),
                      Color.fromRGBO(153, 174, 179, pose.build * .7)),
                  for (var i = 0; i < 4; i++)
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
              f.color))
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
                  alpha: (1 - actor.dissolve).clamp(0.0, 1.0).toDouble())))
          .toList();
    }
    return faces;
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
