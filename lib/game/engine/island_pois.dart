import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../entities/entities.dart';
import 'math3d.dart';
import 'mesh.dart';
import 'render_resources.dart';
import 'terrain.dart';
import 'world_regions.dart';

/// Small, deterministic POI recipes. Collision and visual geometry share bases.
class IslandPois {
  static const village = Vec3(-27, 0, 12);
  static const forest = Vec3(-30, 0, -29);
  static const tower = Vec3(0, 0, 22);
  static const lagoon = Vec3(32, 0, -24);
  static const centers = [
    village,
    forest,
    tower,
    lagoon,
    WorldRegions.city,
    WorldRegions.farm,
    WorldRegions.rifts,
    WorldRegions.forest
  ];
  static const names = [
    'VILA SOLAR',
    'BOSQUE ANTIGO',
    'TORRE DO VIGIA',
    'LAGOA CRISTALINA',
    'CIDADE CENTRAL',
    'FAZENDA DOS CELEIROS',
    'TORRES DA FENDA',
    'FLORESTA E PONTE'
  ];

  static String nameAt(Vec3 p) {
    for (var i = 0; i < centers.length; i++) {
      if (horizontalDistance(p, centers[i]) < (i == 1 ? 20 : 17)) {
        return names[i];
      }
    }
    return 'ILHA DO ECO';
  }

  static void populate(List<Obstacle> obstacles, List<Loot> loot) {
    obstacles.removeWhere(
        (o) => centers.any((c) => horizontalDistance(c, o.position) < 20));
    loot.removeWhere(
        (l) => centers.any((c) => horizontalDistance(c, l.position) < 17));
    // Two houses with entrances and continuous external ramp-to-roof access.
    for (final center in [
      village + const Vec3(-6, 0, 0),
      village + const Vec3(7, 0, 3)
    ]) {
      // Window openings are physical voids: side wall base/sill/header and
      // two piers. The front doorway remains fully open for touch navigation.
      for (final x in [-3.0, 3.0]) {
        for (final segment in const [
          [0.0, 0.0, 8.0, 1.0],
          [0.0, 2.3, 8.0, .9],
          [-2.4, 1.0, 3.2, 1.3],
          [2.4, 1.0, 3.2, 1.3]
        ]) {
          obstacles.add(Obstacle(
              position: center + Vec3(x, segment[1], segment[0]),
              size: Vec3(.4, segment[3], segment[2]),
              kind: ObstacleKind.wall,
              visual: 1));
        }
      }
      obstacles.add(Obstacle(
          position: center + const Vec3(0, 0, 4),
          size: const Vec3(6, 3.2, .4),
          kind: ObstacleKind.wall,
          visual: 1));
      for (final x in [-1.9, 1.9]) {
        obstacles.add(Obstacle(
            position: center + Vec3(x, 0, -4),
            size: const Vec3(2.2, 3.2, .4),
            kind: ObstacleKind.wall,
            visual: 1));
      }
      obstacles.add(Obstacle(
          position: center + const Vec3(0, 2.3, -4),
          size: const Vec3(1.6, .9, .4),
          kind: ObstacleKind.wall,
          visual: 1));
      obstacles.add(Obstacle(
          position: center + const Vec3(0, 3.2, 0),
          size: const Vec3(6.4, .2, 8.4),
          kind: ObstacleKind.floor));
      obstacles.add(Obstacle(
          position: center + const Vec3(2.2, 0, -7.8),
          size: const Vec3(1.4, 3.4, 6),
          kind: ObstacleKind.ramp));
      // Short landing reaches roof height before the doorway header's
      // actor-radius-expanded front face. Otherwise walking sticks on the lip.
      obstacles.add(Obstacle(
          position: center + const Vec3(2.2, 3.2, -4.5),
          size: const Vec3(1.4, .2, .6),
          kind: ObstacleKind.floor));
      loot.add(Loot(center + const Vec3(1, 0, 1), LootKind.chest,
          rarity: WeaponRarity.rare));
    }
    final west = village + const Vec3(-6, 0, 0);
    for (final side in [-1.0, 1.0]) {
      obstacles.add(Obstacle(
          position: west + Vec3(side * 1.6, 3.4, 2),
          size: const Vec3(4.2, 1.4, 3.2),
          kind: ObstacleKind.ramp,
          yaw: side > 0 ? -math.pi / 2 : math.pi / 2,
          visual: 3));
    }
    final east = village + const Vec3(7, 0, 3);
    obstacles.add(Obstacle(
        position: east + const Vec3(-1.6, 3.4, 0),
        size: const Vec3(8.4, 1.4, 3.2),
        kind: ObstacleKind.ramp,
        yaw: math.pi / 2,
        visual: 2));
    obstacles.add(Obstacle(
        position: east + const Vec3(1.6, 3.4, 0),
        size: const Vec3(8.4, 1.4, 3.2),
        kind: ObstacleKind.ramp,
        yaw: -math.pi / 2,
        visual: 2));
    final random = math.Random(703);
    for (var i = 0; i < 30; i++) {
      final a = i * 2.399963;
      final r = 4 + random.nextDouble() * 14;
      final p = forest + Vec3(math.sin(a) * r, 0, math.cos(a) * r);
      obstacles.add(Obstacle(
          position: p,
          size: i % 4 == 0
              ? const Vec3(3, 2, 3)
              : Vec3(3.5, 7 + random.nextDouble() * 4, 3.5),
          kind: i % 4 == 0 ? ObstacleKind.rock : ObstacleKind.tree,
          stone: i % 4 == 0));
    }
    loot.add(Loot(forest, LootKind.chest, rarity: WeaponRarity.rare));
    // A low platform never seals access to the central guaranteed high-tier loot.
    for (final x in [-5.0, 5.0]) {
      obstacles.add(Obstacle(
          position: tower + Vec3(x, 0, 0),
          size: const Vec3(.8, 7, .8),
          kind: ObstacleKind.wall,
          metal: false));
    }
    obstacles.addAll([
      Obstacle(
          position: tower + const Vec3(0, 6.5, 0),
          size: const Vec3(8.4, .25, 4.8),
          kind: ObstacleKind.floor),
      Obstacle(
          position: tower + const Vec3(0, 8.7, 0),
          size: const Vec3(8.6, .2, 5),
          kind: ObstacleKind.floor),
      Obstacle(
          position: Vec3(4, -Terrain.height(4, 10), 10),
          size: Vec3(2.5, Terrain.height(0, 22) + 6.75, 24),
          kind: ObstacleKind.ramp),
      Obstacle(
          position:
              Vec3(3, Terrain.height(0, 22) + 6.75 - Terrain.height(3, 22), 22),
          size: const Vec3(2, 2.15, 4.8),
          kind: ObstacleKind.ramp),
    ]);
    loot.add(Loot(tower + const Vec3(-1.3, 0, 0), LootKind.chest,
        rarity: WeaponRarity.epic));
    loot.add(Loot(tower + const Vec3(1.3, 0, 0), LootKind.chest,
        rarity: WeaponRarity.legendary));
    // Low broad bridge; short ramps connect its ends to the bank.
    obstacles.add(Obstacle(
        position: lagoon + Vec3(0, .75 - Terrain.height(lagoon.x, lagoon.z), 0),
        size: const Vec3(3, .2, 25),
        kind: ObstacleKind.floor));
    obstacles.add(Obstacle(
        position:
            lagoon + Vec3(0, -Terrain.height(lagoon.x, lagoon.z - 14.5), -14.5),
        size: const Vec3(3, .95, 4),
        kind: ObstacleKind.ramp));
    obstacles.add(Obstacle(
        position:
            lagoon + Vec3(0, -Terrain.height(lagoon.x, lagoon.z + 14.5), 14.5),
        size: const Vec3(3, .95, 4),
        kind: ObstacleKind.ramp,
        yaw: math.pi));
    loot.add(Loot(lagoon + Vec3(0, .95 - Terrain.height(lagoon.x, lagoon.z), 0),
        LootKind.chest,
        rarity: WeaponRarity.epic));
    WorldRegions.populate(obstacles, loot);
  }

  static List<Face3> scenery(
      double time, double Function(double, double) height) {
    final faces = <Face3>[];
    final y = height(tower.x, tower.z);
    // Solid timber watchtower, replacing the floating energy crystals.
    faces.addAll(Meshes.box(tower + Vec3(0, y + 6, 0), const Vec3(8, .35, 5),
        const Color(0xFFA17B4C)));
    faces.addAll(Meshes.box(tower + Vec3(0, y + 7.4, 0),
        const Vec3(8.4, .25, 5.4), const Color(0xFF9C754A)));
    // Pitched, walkable roof on the east house; west house keeps its terrace.
    final house = village + const Vec3(7, 0, 3);
    final base = height(house.x, house.z) + 3.4;
    final left = house + Vec3(-3.2, base, 0),
        right = house + Vec3(3.2, base, 0),
        ridge = house + Vec3(0, base + 1.4, 0);
    faces.add(Face3([
      left + const Vec3(0, 0, -4.2),
      left + const Vec3(0, 0, 4.2),
      ridge + const Vec3(0, 0, 4.2),
      ridge + const Vec3(0, 0, -4.2)
    ], const Color(0xff9b7755), material: SurfaceMaterial.wood));
    faces.add(Face3([
      ridge + const Vec3(0, 0, -4.2),
      ridge + const Vec3(0, 0, 4.2),
      right + const Vec3(0, 0, 4.2),
      right + const Vec3(0, 0, -4.2)
    ], const Color(0xff9b7755), material: SurfaceMaterial.wood));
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
        lagoon + Vec3(math.cos(b) * 11, waterY, math.sin(b) * 12)
      ], const Color(0xFFFFFFFF), material: SurfaceMaterial.water));
    }
    return faces;
  }
}
