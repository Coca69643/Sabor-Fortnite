import 'dart:math' as math;
import 'dart:ui';

import '../entities/entities.dart';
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
        (o.stone ? const Color(0xFF96A7BA) : const Color(0xFFBF8F59));
    switch (o.kind) {
      case ObstacleKind.tree:
        return [
          ...box(p, Vec3(0.7, o.size.y * 0.65, 0.7), const Color(0xFF946447)),
          ...cone(
            p + Vec3(0, o.size.y * 0.28, 0),
            2.5,
            o.size.y * 0.55,
            const Color(0xFF239A76),
          ),
          ...cone(
            p + Vec3(0, o.size.y * 0.55, 0),
            1.9,
            o.size.y * 0.5,
            const Color(0xFF46BC81),
          ),
        ];
      case ObstacleKind.rock:
        return cone(
          p,
          o.size.x * 0.75,
          o.size.y,
          const Color(0xFFA5B5C4),
          sides: 5,
        );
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

  static List<Face3> actor(
    Actor actor, {
    bool enemy = false,
    double time = 0,
    bool moving = false,
  }) {
    final p = actor.position;
    final yaw = actor.yaw;
    final shirt = enemy ? const Color(0xFFF27470) : const Color(0xFF35D9D0);
    const pants = Color(0xFF263E62);
    final step = moving ? math.sin(time * 13) * 0.23 : 0.0;
    Vec3 at(double x, double y, double z) => p + Vec3(x, y, z).rotateY(yaw);
    return [
      ...box(
        at(-0.22, 0.08, step),
        const Vec3(0.32, 0.7, 0.38),
        pants,
        yaw: yaw,
      ),
      ...box(
        at(0.22, 0.08, -step),
        const Vec3(0.32, 0.7, 0.38),
        pants,
        yaw: yaw,
      ),
      ...box(at(0, 0.75, 0), const Vec3(0.82, 0.68, 0.46), shirt, yaw: yaw),
      ...box(
        at(0, 1.46, 0),
        const Vec3(0.46, 0.44, 0.45),
        const Color(0xFFF3BE92),
        yaw: yaw,
      ),
      ...box(at(0, 1.78, -0.015), const Vec3(0.5, 0.19, 0.49), pants, yaw: yaw),
      ...box(
        at(0, 1.58, 0.24),
        const Vec3(0.4, 0.12, 0.03),
        const Color(0xFF19314B),
        yaw: yaw,
      ),
      ...box(
        at(-0.46, 0.98, 0.12),
        const Vec3(0.22, 0.4, 0.55),
        shirt,
        yaw: yaw,
      ),
      ...box(
        at(0.46, 0.98, 0.24),
        const Vec3(0.22, 0.4, 0.64),
        shirt,
        yaw: yaw,
      ),
      ...box(
        at(0.4, 1.25, 0.65),
        const Vec3(0.18, 0.22, 0.98),
        const Color(0xFF273145),
        yaw: yaw,
      ),
      ...box(
        at(0.4, 1.12, 0.45),
        const Vec3(0.13, 0.3, 0.24),
        const Color(0xFFEAC269),
        yaw: yaw,
      ),
      if (!enemy)
        ...box(
          at(0, 0.92, -0.35),
          const Vec3(0.6, 0.47, 0.3),
          const Color(0xFFE5AD4C),
          yaw: yaw,
        ),
    ];
  }

  static Color lootColor(LootKind kind) => switch (kind) {
        LootKind.health => const Color(0xFF63F19A),
        LootKind.shield => const Color(0xFF62D8FF),
        LootKind.ammo => const Color(0xFFFFD45A),
        LootKind.wood => const Color(0xFFDD9B60),
        LootKind.stone => const Color(0xFFBDCCEA),
      };
}
