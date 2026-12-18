import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../entities/entities.dart';
import 'building_generator.dart';
import 'math3d.dart';
import 'mesh.dart';
import 'render_resources.dart';
import 'terrain.dart';
import 'world_regions.dart';

/// Deterministic POI clusters backed by [BuildingGenerator].
/// Collision and visual geometry share the exact same [Obstacle] instances.
class IslandPois {
  static const Vec3 village = Vec3(-27, 0, 12);
  static const Vec3 forest = Vec3(-30, 0, -29);
  static const Vec3 tower = Vec3(0, 0, 22);
  static const Vec3 lagoon = Vec3(32, 0, -24);

  static const List<Vec3> centers = <Vec3>[
    village,
    forest,
    tower,
    lagoon,
    WorldRegions.city,
    WorldRegions.farm,
    WorldRegions.rifts,
    WorldRegions.forest,
  ];

  static const List<String> names = <String>[
    'VILA SOLAR',
    'BOSQUE ANTIGO',
    'TORRE DO VIGIA',
    'LAGOA CRISTALINA',
    'CIDADE CENTRAL',
    'FAZENDA DOS CELEIROS',
    'TORRES DA FENDA',
    'FLORESTA E PONTE',
  ];

  static String nameAt(Vec3 p) {
    for (var i = 0; i < centers.length; i++) {
      if (horizontalDistance(p, centers[i]) < (i >= 4 ? 28 : 22)) {
        return names[i];
      }
    }
    return 'ILHA DO ECO';
  }

  static IslandLayout populate(
    List<Obstacle> obstacles,
    List<Loot> loot, {
    int seed = 42,
  }) {
    final layout = BuildingGenerator.generate(seed: seed);
    final allBuildings = layout.allBuildings;
    WorldRegions.houses = List<Vec3>.of(layout.twoStoryHouseCenters);

    // Clear natural scatter obstacles/loot overlapping water, POI clusters, or building footprints.
    obstacles.removeWhere((o) =>
        Terrain.height(o.position.x, o.position.z) <
            BuildingGenerator.waterRejectLevel ||
        centers.any((c) => horizontalDistance(c, o.position) < 20) ||
        _insideAnyBuilding(o.position.x, o.position.z, 3.6, allBuildings));
    loot.removeWhere((l) =>
        centers.any((c) => horizontalDistance(c, l.position) < 17) ||
        _insideAnyBuilding(l.position.x, l.position.z, 3.2, allBuildings));

    // Woodland trees & boulders around Bosque Antigo, strictly clear of cabins/camp.
    final random = math.Random(703);
    for (var i = 0; i < 10; i++) {
      final a = i * 2.399963;
      final r = 5 + random.nextDouble() * 15;
      final px = forest.x + math.sin(a) * r;
      final pz = forest.z + math.cos(a) * r;
      final gy = Terrain.height(px, pz);
      if (gy < BuildingGenerator.waterRejectLevel) continue;
      if (_insideAnyBuilding(px, pz, 5.5, allBuildings)) continue;
      final isRock = i % 4 == 0;
      obstacles.add(Obstacle(
        position: Vec3(px, gy, pz),
        size: isRock
            ? const Vec3(2.8, 1.9, 2.8)
            : Vec3(3.4, 7 + random.nextDouble() * 3.5, 3.4),
        kind: isRock ? ObstacleKind.rock : ObstacleKind.tree,
        stone: isRock,
      ));
    }

    WorldRegions.populateNature(obstacles, allBuildings);

    for (final building in allBuildings) {
      for (final piece in building.pieces) {
        obstacles.add(piece.obstacle);
      }
    }
    for (final spec in layout.lootSpecs) {
      loot.add(Loot(spec.position, spec.kind, rarity: spec.rarity));
    }
    return layout;
  }

  static bool _insideAnyBuilding(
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

  static List<Face3> scenery(
    double time,
    double Function(double, double) height,
  ) {
    final faces = <Face3>[];
    final towerRiftY = height(tower.x, tower.z) + 9.25;
    final signalRiftY = height(65, 106) + 7.25;
    faces.addAll(Meshes.box(
      Vec3(tower.x, towerRiftY, tower.z),
      const Vec3(0.55, 0.95, 0.55),
      const Color(0xFF7AD7FF),
    ));
    faces.addAll(Meshes.box(
      Vec3(65, signalRiftY, 106),
      const Vec3(0.65, 1.10, 0.65),
      const Color(0xFF7AD7FF),
    ));
    return faces;
  }

  static List<Face3> water(double time) {
    final faces = <Face3>[];
    final waterY = .38 + math.sin(time * .7) * .025;
    for (var i = 0; i < 20; i++) {
      final a = i * math.pi * 2 / 20, b = (i + 1) * math.pi * 2 / 20;
      faces.add(Face3([
        lagoon + Vec3(0, waterY, 0),
        lagoon + Vec3(math.cos(a) * 11, waterY, math.sin(a) * 12),
        lagoon + Vec3(math.cos(b) * 11, waterY, math.sin(b) * 12),
      ], const Color(0xFFFFFFFF), material: SurfaceMaterial.water));
    }
    return faces;
  }
}
