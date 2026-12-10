import 'dart:math' as math;
import '../entities/entities.dart';
import 'math3d.dart';
import 'terrain.dart';

/// All pieces are physical, individually destructible GLB instances, not scenery shells.
abstract final class WorldRegions {
  static const city = Vec3(0, 0, -55),
      farm = Vec3(85, 0, 35),
      rifts = Vec3(65, 0, 100),
      forest = Vec3(-85, 0, -65);
  static final houses = [
    for (final x in [-12.0, 12.0])
      for (final z in [-18.0, 0.0, 18.0]) city + Vec3(x, 0, z)
  ];

  static void populate(List<Obstacle> obstacles, List<Loot> loot) {
    void piece(Vec3 p, Vec3 size,
            {ObstacleKind kind = ObstacleKind.wall,
            int visual = 1,
            double yaw = 0}) =>
        obstacles.add(Obstacle(
            position: p, size: size, kind: kind, visual: visual, yaw: yaw));
    void chest(Vec3 p) =>
        loot.add(Loot(p, LootKind.chest, rarity: WeaponRarity.epic));
    for (var index = 0; index < houses.length; index++) {
      final c = houses[index];
      for (final y in [0.0, 3.4]) {
        // 2m door, 2.5m side windows on both floors.
        for (final x in [-5.0, 5.0]) {
          piece(c + Vec3(x, y, 0), const Vec3(.3, .9, 12));
          piece(c + Vec3(x, y + 2.3, 0), const Vec3(.3, .9, 12));
          for (final z in [-4.25, 4.25]) {
            piece(c + Vec3(x, y + .9, z), const Vec3(.3, 1.4, 3.5));
          }
        }
        for (final x in [-3.0, 3.0]) {
          piece(c + Vec3(x, y, -6), const Vec3(4, 3.2, .3));
        }
        piece(c + Vec3(0, y + 2.5, -6), const Vec3(2, .7, .3));
        piece(c + Vec3(0, y, 6), const Vec3(10, 3.2, .3));
      }
      // Upper floor with a real stairwell on the right; roof stairwell on left.
      for (final level in [1, 2]) {
        final y = level * 3.4 - .2;
        final side = level == 1 ? 1.0 : -1.0;
        piece(c + Vec3(-side * 1.2, y, 0), const Vec3(7.6, .2, 12),
            kind: ObstacleKind.floor, visual: 4);
        piece(c + Vec3(side * 3.8, y, -5.4), const Vec3(2.4, .2, 1.2),
            kind: ObstacleKind.floor, visual: 4);
        piece(c + Vec3(side * 3.8, y, 3.6), const Vec3(2.4, .2, 4.8),
            kind: ObstacleKind.floor, visual: 4);
        // Ascending +Z. Bottom and top are clear of door headers/walls.
        piece(c + Vec3(side * 3.8, (level - 1) * 3.4, -1.8),
            const Vec3(2.2, 3.4, 6),
            kind: ObstacleKind.ramp, visual: 9);
      }
      // Low pitched canopy at rear of otherwise accessible firing rooftop.
      for (final side in [-1.0, 1.0]) {
        piece(c + Vec3(side * 2.6, 6.8, 4.3), const Vec3(3.2, 1.3, 5.2),
            kind: ObstacleKind.ramp,
            yaw: side > 0 ? -math.pi / 2 : math.pi / 2,
            visual: index.isEven ? 2 : 3);
      }
      for (final side in [-1.0, 1.0]) {
        piece(c + Vec3(side * 2.6, 6.8, -4.6), const Vec3(3, 1.25, 5.2),
            kind: ObstacleKind.ramp,
            yaw: side > 0 ? -math.pi / 2 : math.pi / 2,
            visual: index.isEven ? 2 : 3);
      }
      chest(c + const Vec3(-1.5, 0, 1));
      chest(c + const Vec3(1.5, 3.4, 3));
      chest(c + const Vec3(0, 6.8, -2));
    }
    for (final dx in [-14.0, 14.0]) {
      final c = farm + Vec3(dx, 0, 0);
      piece(c + const Vec3(-8, 0, 0), const Vec3(.4, 8, 22), visual: 4);
      piece(c + const Vec3(8, 0, 0), const Vec3(.4, 8, 22), visual: 4);
      piece(c + const Vec3(0, 0, 11), const Vec3(16, 8, .4), visual: 4);
      for (final x in [-5.5, 5.5]) {
        piece(c + Vec3(x, 0, -11), const Vec3(5, 8, .4), visual: 4);
      }
      for (final side in [-1.0, 1.0]) {
        piece(c + Vec3(side * 4, 8, 0), const Vec3(22, 3, 8),
            kind: ObstacleKind.ramp,
            yaw: side > 0 ? -math.pi / 2 : math.pi / 2,
            visual: 2);
      }
      for (var i = 0; i < 4; i++) {
        piece(c + Vec3(-4 + i * 2.5, 0, 6), const Vec3(2, 1.4, 2), visual: 7);
      }
      chest(c);
    }
    for (final x in [-7.0, 7.0]) {
      piece(farm + Vec3(x, 0, 18), const Vec3(5, 12, 5), visual: 6);
    }
    for (var i = 0; i < 9; i++) {
      if (i == 4) {
        continue;
      } // Road gate through both fence lines.
      for (final side in [-1.0, 1.0]) {
        piece(farm + Vec3(-24 + i * 6, 0, side * 26), const Vec3(5, 1.2, .18),
            visual: 8);
      }
    }
    for (final dx in [-12.0, 12.0]) {
      final c = rifts + Vec3(dx, 0, 0);
      for (final x in [-4.0, 4.0]) {
        for (final z in [-4.0, 4.0]) {
          piece(c + Vec3(x, 0, z), const Vec3(.7, 12, .7), visual: 5);
        }
      }
      piece(c + const Vec3(0, 11.8, 0), const Vec3(9, .2, 9),
          kind: ObstacleKind.floor, visual: 5);
      piece(c + const Vec3(3, 0, -16), const Vec3(2.5, 6, 12),
          kind: ObstacleKind.ramp);
      piece(c + const Vec3(3, 6, -9), const Vec3(2.5, .2, 2),
          kind: ObstacleKind.floor, visual: 5);
      piece(c + const Vec3(3, 6, -2), const Vec3(2.5, 6, 12),
          kind: ObstacleKind.ramp);
      chest(c + const Vec3(0, 12, 0));
    }
    final random = math.Random(2309);
    for (var i = 0; i < 70; i++) {
      final c = forest +
          Vec3(random.nextDouble() * 56 - 28, 0, random.nextDouble() * 56 - 28);
      if ((c.x - forest.x).abs() < 4 || (c.z - forest.z).abs() < 4) {
        continue;
      }
      piece(
          c,
          i % 5 == 0
              ? const Vec3(5, 3, 5)
              : Vec3(4, 8 + random.nextDouble() * 4, 4),
          kind: i % 5 == 0 ? ObstacleKind.rock : ObstacleKind.tree,
          visual: 0);
    }
    // Bridge spans the river channel between forest and city; both banks have ramps.
    final bridge = forest + const Vec3(0, 0, 25);
    Vec3 bridgePoint(double x, double y, double z) => Vec3(bridge.x + x,
        y - Terrain.height(bridge.x + x, bridge.z + z), bridge.z + z);
    piece(bridgePoint(0, 4, 0), const Vec3(5, .2, 24),
        kind: ObstacleKind.floor, visual: 4);
    for (final side in [-1.0, 1.0]) {
      piece(bridgePoint(0, 3, side * 14), const Vec3(5, 1.2, 4),
          kind: ObstacleKind.ramp, yaw: side < 0 ? 0 : math.pi);
      piece(bridgePoint(side * 2.5, 4.2, 0), const Vec3(.2, 1, 24), visual: 8);
    }
    piece(bridgePoint(0, 2.2, 18), const Vec3(5, .8, 4),
        kind: ObstacleKind.ramp, yaw: math.pi);
    chest(forest + const Vec3(0, 0, 8));
  }
}
