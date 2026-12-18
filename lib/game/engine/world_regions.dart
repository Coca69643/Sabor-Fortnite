import 'dart:math' as math;

import '../entities/entities.dart';
import 'building_generator.dart';
import 'math3d.dart';
import 'terrain.dart';

/// Regional POI anchors and natural forest scatter.
/// Modular buildings are generated deterministically by [BuildingGenerator].
abstract final class WorldRegions {
  static const Vec3 city = Vec3(0, 0, -55),
      farm = Vec3(85, 0, 35),
      rifts = Vec3(65, 0, 100),
      forest = Vec3(-85, 0, -65);

  /// Active two-story urban building centers for [BotNavigation] stair routing.
  static List<Vec3> houses = <Vec3>[
    const Vec3(-18, 0, -72),
    const Vec3(18, 0, -72),
  ];

  static void populateNature(
    List<Obstacle> obstacles,
    List<PlacedBuilding> buildings,
  ) {
    final random = math.Random(2309);
    for (var i = 0; i < 20; i++) {
      final c = forest +
          Vec3(random.nextDouble() * 54 - 27, 0, random.nextDouble() * 54 - 27);
      final groundY = Terrain.height(c.x, c.z);
      if (groundY < BuildingGenerator.waterRejectLevel) continue;
      if (_nearAnyBuilding(c.x, c.z, 3.6, buildings)) continue;
      final isRock = i % 5 == 0;
      obstacles.add(Obstacle(
        position: Vec3(c.x, groundY, c.z),
        size: isRock
            ? const Vec3(4.5, 2.8, 4.5)
            : Vec3(3.8, 8 + random.nextDouble() * 3.5, 3.8),
        kind: isRock ? ObstacleKind.rock : ObstacleKind.tree,
        stone: isRock,
      ));
    }

    // Outer farm boundary fence line with road gates, clear of all buildings.
    for (var i = 0; i < 5; i++) {
      if (i == 2) continue;
      for (final side in const <double>[-1.0, 1.0]) {
        final fx = farm.x - 12 + i * 6.0;
        final fz = farm.z + side * 27.5;
        if (_nearAnyBuilding(fx, fz, 3.6, buildings)) continue;
        final centerY = Terrain.height(fx, fz);
        if (centerY < BuildingGenerator.waterRejectLevel) continue;
        var low = centerY;
        for (final dx in const <double>[-2.4, 0.0, 2.4]) {
          for (final dz in const <double>[-0.1, 0.1]) {
            low = math.min(low, Terrain.height(fx + dx, fz + dz));
          }
        }
        final footY = low - 0.18;
        obstacles.add(Obstacle(
          position: Vec3(fx, footY, fz),
          size: Vec3(4.8, (centerY + 1.15) - footY, 0.20),
          kind: ObstacleKind.wall,
          visual: 8,
        ));
      }
    }
  }

  static bool _nearAnyBuilding(
    double x,
    double z,
    double pad,
    List<PlacedBuilding> buildings,
  ) {
    for (final b in buildings) {
      final dx = x - b.center.x, dz = z - b.center.z;
      final c = math.cos(b.yaw), s = math.sin(b.yaw);
      final lx = (dx * c - dz * s).abs();
      final lz = (dx * s + dz * c).abs();
      if (lx < b.boundWidth * 0.5 + pad && lz < b.boundDepth * 0.5 + pad) {
        return true;
      }
    }
    return false;
  }
}
