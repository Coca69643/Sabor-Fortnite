import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sabor_royale/game/controllers/bot_navigation.dart';
import 'package:sabor_royale/game/controllers/character_controller.dart';
import 'package:sabor_royale/game/controllers/game_controller.dart';
import 'package:sabor_royale/game/engine/building_generator.dart';
import 'package:sabor_royale/game/engine/island_pois.dart';
import 'package:sabor_royale/game/engine/math3d.dart';
import 'package:sabor_royale/game/engine/renderer.dart';
import 'package:sabor_royale/game/engine/terrain.dart';
import 'package:sabor_royale/game/engine/world.dart';
import 'package:sabor_royale/game/entities/entities.dart';

bool _obb2dOverlap(Obstacle a, Obstacle b, {double eps = 0.008}) {
  final hxA = math.max(0.0, a.size.x * 0.5 - eps);
  final hzA = math.max(0.0, a.size.z * 0.5 - eps);
  final hxB = math.max(0.0, b.size.x * 0.5 - eps);
  final hzB = math.max(0.0, b.size.z * 0.5 - eps);
  if (hxA <= 0 || hzA <= 0 || hxB <= 0 || hzB <= 0) return false;
  final ca = math.cos(a.yaw), sa = math.sin(a.yaw);
  final cb = math.cos(b.yaw), sb = math.sin(b.yaw);
  final dx = b.position.x - a.position.x;
  final dz = b.position.z - a.position.z;
  for (final axis in <(double, double)>[
    (ca, -sa),
    (sa, ca),
    (cb, -sb),
    (sb, cb),
  ]) {
    final ux = axis.$1, uz = axis.$2;
    final dist = (dx * ux + dz * uz).abs();
    final ra = hxA * (ca * ux - sa * uz).abs() +
        hzA * (sa * ux + ca * uz).abs();
    final rb = hxB * (cb * ux - sb * uz).abs() +
        hzB * (sb * ux + cb * uz).abs();
    if (dist >= ra + rb) return false;
  }
  return true;
}

bool _piecesOverlap3d(Obstacle a, Obstacle b, {double eps = 0.008}) {
  if (a.position.y + a.size.y <= b.position.y + eps ||
      b.position.y + b.size.y <= a.position.y + eps) {
    return false;
  }
  if (!_obb2dOverlap(a, b, eps: eps)) return false;

  // Ramps/stairs are triangular wedges rising from local -Z to +Z.
  for (final pair in <(Obstacle, Obstacle)>[(a, b), (b, a)]) {
    final ramp = pair.$1, box = pair.$2;
    if (ramp.kind == ObstacleKind.ramp && box.kind != ObstacleKind.ramp) {
      final cb = math.cos(box.yaw), sb = math.sin(box.yaw);
      final cr = math.cos(ramp.yaw), sr = math.sin(ramp.yaw);
      var anyInXz = false;
      var intersectsWedge = false;
      for (final ix in const <double>[-1, -0.5, 0, 0.5, 1]) {
        for (final iz in const <double>[-1, -0.5, 0, 0.5, 1]) {
          final bxL = ix * math.max(0.0, box.size.x * 0.5 - eps);
          final bzL = iz * math.max(0.0, box.size.z * 0.5 - eps);
          final wx = box.position.x + bxL * cb + bzL * sb;
          final wz = box.position.z - bxL * sb + bzL * cb;
          final rx = (wx - ramp.position.x) * cr - (wz - ramp.position.z) * sr;
          final rz = (wx - ramp.position.x) * sr + (wz - ramp.position.z) * cr;
          if (rx.abs() < ramp.size.x * 0.5 - eps &&
              rz.abs() < ramp.size.z * 0.5 - eps) {
            anyInXz = true;
            final t = ((rz + ramp.size.z * 0.5) / ramp.size.z).clamp(0.0, 1.0);
            final wedgeTop = ramp.position.y + t * ramp.size.y;
            if (box.position.y < wedgeTop - eps &&
                box.position.y + box.size.y > ramp.position.y + eps) {
              intersectsWedge = true;
              break;
            }
          }
        }
        if (intersectsWedge) break;
      }
      if (anyInXz && !intersectsWedge) return false;
    }
  }
  return true;
}

Vec3 _findExteriorStart(GameWorld world, Loot target) {
  PlacedBuilding? host;
  for (final b in world.islandLayout.allBuildings) {
    final dx = target.position.x - b.center.x;
    final dz = target.position.z - b.center.z;
    final c = math.cos(b.yaw), s = math.sin(b.yaw);
    final lx = (dx * c - dz * s).abs();
    final lz = (dx * s + dz * c).abs();
    if (lx <= b.boundWidth * 0.5 + 1.0 && lz <= b.boundDepth * 0.5 + 1.0) {
      host = b;
      break;
    }
  }
  if (host != null && host.type == BuildingType.ponte) {
    // Spawn on dry south bank aligned with the bridge approach ramp.
    final south = Vec3(host.center.x, 0, host.center.z - 22.5);
    final gy = Terrain.height(south.x, south.z);
    final fy = world.floorAtXZ(south.x, south.z, gy + 0.6);
    return Vec3(south.x, fy, south.z);
  }
  if (host != null && host.type == BuildingType.cais) {
    final shore = Vec3(host.center.x - 8.5, 0, host.center.z);
    final gy = Terrain.height(shore.x, shore.z);
    return Vec3(shore.x, world.floorAtXZ(shore.x, shore.z, gy + 0.6), shore.z);
  }

  final anchorX = host?.center.x ?? target.position.x;
  final anchorZ = host?.center.z ?? target.position.z;
  final baseYaw = host?.yaw ?? 0.0;
  for (final dist in const <double>[11.5, 14.5, 18.0]) {
    for (final dir in const <(double, double)>[
      (0, -1),
      (0, 1),
      (-1, 0),
      (1, 0),
      (-0.7071, -0.7071),
      (0.7071, -0.7071),
      (-0.7071, 0.7071),
      (0.7071, 0.7071),
    ]) {
      final off = Vec3(dir.$1 * dist, 0, dir.$2 * dist).rotateY(baseYaw);
      final sx = anchorX + off.x;
      final sz = anchorZ + off.z;
      if (sx.abs() > 168 || sz.abs() > 168) continue;
      if (world.islandLayout.allBuildings.any((b) {
        final dx = sx - b.center.x, dz = sz - b.center.z;
        final c = math.cos(b.yaw), s = math.sin(b.yaw);
        return (dx * c - dz * s).abs() < b.boundWidth * 0.5 + 1.4 &&
            (dx * s + dz * c).abs() < b.boundDepth * 0.5 + 1.4;
      })) {
        continue;
      }
      final gy = Terrain.height(sx, sz);
      if (gy < BuildingGenerator.waterRejectLevel) continue;
      final fy = world.floorAtXZ(sx, sz, gy + 0.5);
      if ((fy - gy).abs() > 0.30) continue;
      final p = Vec3(sx, fy, sz);
      if (!world.blocked(p, radius: 1.1) &&
          horizontalDistance(p, target.position) >= 7.5) {
        return p;
      }
    }
  }
  final fallbackY = Terrain.height(0, -5);
  return Vec3(0, fallbackY, -5);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('evaluateSite rejects placements in water and on steep slopes', () {
    final inLagoon = BuildingGenerator.evaluateSite(
      x: 32,
      z: -24,
      width: 6,
      depth: 8,
      yaw: 0,
    );
    expect(inLagoon.accepted, isFalse);
    expect(inLagoon.rejectionReason, 'in_water');

    final inOcean = BuildingGenerator.evaluateSite(
      x: 170,
      z: 0,
      width: 6,
      depth: 8,
      yaw: 0,
    );
    expect(inOcean.accepted, isFalse);

    final steepHill = BuildingGenerator.evaluateSite(
      x: 34,
      z: 2,
      width: 8,
      depth: 10,
      yaw: 0,
    );
    expect(steepHill.accepted, isFalse);
    expect(steepHill.rejectionReason, 'steep_slope');
  });

  test(
      '300 seeds uphold modular structural invariants, slope/water grounding, POI roles, and zero overlap',
      () {
    for (var seed = 0; seed < 300; seed++) {
      final layout = BuildingGenerator.generate(seed: seed);
      if (seed < 5) {
        final repeat = BuildingGenerator.generate(seed: seed);
        expect(repeat.allBuildings.length, layout.allBuildings.length);
        for (var i = 0; i < layout.allBuildings.length; i++) {
          expect(repeat.allBuildings[i].center.x, layout.allBuildings[i].center.x);
          expect(repeat.allBuildings[i].center.z, layout.allBuildings[i].center.z);
          expect(repeat.allBuildings[i].yaw, layout.allBuildings[i].yaw);
        }
      }

      // Every POI has 3..8 buildings, long-range silhouette, >=2 entrances, and climb access.
      expect(layout.pois.length, 8);
      for (final poi in layout.pois) {
        expect(
          poi.buildings.length,
          inInclusiveRange(3, 8),
          reason: 'seed=$seed POI ${poi.id} must have 3..8 buildings',
        );
        final maxSilhouette = poi.buildings
            .map((b) => b.silhouetteHeight)
            .reduce(math.max);
        expect(
          maxSilhouette,
          greaterThanOrEqualTo(4.4),
          reason: 'seed=$seed POI ${poi.id} must have readable silhouette',
        );
        for (final b in poi.buildings) {
          expect(b.entranceCount, greaterThanOrEqualTo(2),
              reason: 'seed=$seed ${b.type} in ${poi.id} must have >=2 entrances');
          expect(b.hasClimbAccess, isTrue);
          expect(
            b.pieces.any((p) =>
                p.modularKind == ModularPieceKind.stairs ||
                p.modularKind == ModularPieceKind.ramp),
            isTrue,
            reason: 'seed=$seed ${b.type} must have stairs or ramp',
          );
        }
      }

      // Distinct POI roles & required building types present on every seed.
      final presentTypes = layout.allBuildings.map((b) => b.type).toSet();
      expect(
        presentTypes,
        containsAll(<BuildingType>[
          BuildingType.casa,
          BuildingType.predioBaixo,
          BuildingType.celeiro,
          BuildingType.silo,
          BuildingType.galpao,
          BuildingType.torreVigia,
          BuildingType.torreSinal,
          BuildingType.ponte,
          BuildingType.cais,
          BuildingType.acampamento,
          BuildingType.ruina,
          BuildingType.estacaoMetal,
        ]),
      );
      expect(layout.signalRiftAnchor, isNotNull);

      // Structural rules on every building & piece.
      final allBuildings = layout.allBuildings;
      for (final b in allBuildings) {
        if (!b.spansWater) {
          expect(
            b.minTerrainY,
            greaterThanOrEqualTo(BuildingGenerator.waterRejectLevel),
            reason: 'seed=$seed ${b.type} placed in water',
          );
          expect(b.baseY, closeTo(b.maxTerrainY, 0.001));
          if (b.maxTerrainY - b.minTerrainY > 0.06) {
            expect(
              b.pieces.any((p) => p.modularKind == ModularPieceKind.foundation),
              isTrue,
              reason: 'seed=$seed sloped ${b.type} must emit foundation',
            );
          }
        }

        if (b.enclosed) {
          expect(
            b.doorways.length,
            greaterThanOrEqualTo(2),
            reason: 'seed=$seed enclosed ${b.type} needs >=1 doorway (>=2 entrances)',
          );
          for (final d in b.doorways) {
            expect(d.height, greaterThanOrEqualTo(BuildingGenerator.minDoorwayHeight));
            expect(d.width, greaterThanOrEqualTo(1.55));
          }
          expect(b.ceilingClearance, inInclusiveRange(2.95, 6.60));
        }

        final obstacles = b.pieces.map((p) => p.obstacle).toList();
        for (var i = 0; i < b.pieces.length; i++) {
          final p = b.pieces[i];
          final o = p.obstacle;

          // 1. Every wall is supported (grounded across footprint OR resting on lower structure).
          if (o.kind == ObstacleKind.wall) {
            var maxCorner = Terrain.height(o.position.x, o.position.z);
            var minCorner = maxCorner;
            for (final dx in <double>[-o.size.x * 0.5, 0, o.size.x * 0.5]) {
              for (final dz in <double>[-o.size.z * 0.5, 0, o.size.z * 0.5]) {
                final c = Vec3(dx, 0, dz).rotateY(o.yaw) + o.position;
                final th = Terrain.height(c.x, c.z);
                if (th > maxCorner) maxCorner = th;
                if (th < minCorner) minCorner = th;
              }
            }
            final submergeAnchored = maxCorner < 0.38 && o.position.y <= 0.38;
            final grounded = o.position.y <= maxCorner + 0.05 || submergeAnchored;
            if (!grounded) {
              final rO = math.sqrt(o.size.x * o.size.x + o.size.z * o.size.z) * 0.5;
              final supported = obstacles.any((s) {
                if (identical(s, o)) return false;
                final rS = math.sqrt(s.size.x * s.size.x + s.size.z * s.size.z) * 0.5;
                final dx = o.position.x - s.position.x;
                final dz = o.position.z - s.position.z;
                if (dx * dx + dz * dz > (rO + rS + 0.25) * (rO + rS + 0.25)) {
                  return false;
                }
                final sTop = s.position.y + s.size.y;
                return (o.position.y - sTop).abs() <= 0.06;
              });
              expect(
                supported,
                isTrue,
                reason: 'seed=$seed unsupported wall in ${b.type} at ${o.position}',
              );
            } else if (!b.spansWater && p.story == 0 && o.position.y < minCorner) {
              expect(o.position.y, lessThanOrEqualTo(minCorner + 0.001));
            }
          }

          // 2. Every roof rests on walls, pillars, or a roof deck below it.
          if (p.modularKind == ModularPieceKind.roof && !b.spansWater) {
            final supportedRoof = obstacles.any((s) {
              if (identical(s, o)) return false;
              if (s.kind != ObstacleKind.wall && s.kind != ObstacleKind.floor) {
                return false;
              }
              final sTop = s.position.y + s.size.y;
              return (o.position.y - sTop).abs() <= 0.06;
            });
            expect(
              supportedRoof,
              isTrue,
              reason: 'seed=$seed roof in ${b.type} must rest on walls/pillars',
            );
          }

          // 3. Zero intra-building 3D piece overlaps.
          for (var j = i + 1; j < obstacles.length; j++) {
            expect(
              _piecesOverlap3d(o, obstacles[j]),
              isFalse,
              reason:
                  'seed=$seed overlap in ${b.type} between ${p.modularKind} ($i) and ${b.pieces[j].modularKind} ($j)',
            );
          }
        }
      }

      // 4. Zero inter-building 3D piece overlaps across each POI cluster.
      for (final poi in layout.pois) {
        for (var a = 0; a < poi.buildings.length; a++) {
          for (var c = a + 1; c < poi.buildings.length; c++) {
            final ba = poi.buildings[a], bc = poi.buildings[c];
            if (horizontalDistance(ba.center, bc.center) >
                (ba.boundDepth + bc.boundDepth)) {
              continue;
            }
            for (final pa in ba.pieces) {
              for (final pc in bc.pieces) {
                expect(
                  _piecesOverlap3d(pa.obstacle, pc.obstacle),
                  isFalse,
                  reason:
                      'seed=$seed inter-building overlap in ${poi.id}: ${ba.type} vs ${bc.type}',
                );
              }
            }
          }
        }
      }
    }
  });

  test(
      'every enclosed building has an outside-reachable doorway & ~3m ceiling, and Torres da Fenda redeploys glider',
      () {
    for (final seed in const <int>[42, 7, 99, 211]) {
      final world = GameWorld(seed: seed);
      for (final b in world.islandLayout.allBuildings.where((x) => x.enclosed)) {
        var anyDoorWalkable = false;
        for (final door in b.doorways) {
          final outside = Vec3(
            door.worldCenter.x + door.outwardNormal.x * 3.2,
            0,
            door.worldCenter.z + door.outwardNormal.z * 3.2,
          );
          final startY = world.floorAtXZ(
            outside.x,
            outside.z,
            Terrain.height(outside.x, outside.z) + 0.6,
          );
          final probe = Actor(Vec3(outside.x, startY, outside.z));
          if (world.blocked(probe.position)) continue;
          final insideGoal = Vec3(
            door.worldCenter.x - door.outwardNormal.x * 1.4,
            b.baseY,
            door.worldCenter.z - door.outwardNormal.z * 1.4,
          );
          for (var step = 0; step < 90; step++) {
            final d = insideGoal - probe.position;
            final horiz = Vec3(d.x, 0, d.z);
            if (horiz.length < 0.12) break;
            world.move(probe, horiz.normalized * math.min(0.12, horiz.length));
            CharacterController.vertical(world, probe, 1 / 60);
          }
          if (horizontalDistance(probe.position, insideGoal) < 0.45 &&
              (probe.position.y - b.baseY).abs() < 0.35) {
            anyDoorWalkable = true;
            // Verify head clearance inside room (~3.0m floor-to-ceiling; actor height 1.85m).
            final headLimit = world.ceilingAt(probe);
            expect(
              headLimit - b.baseY,
              greaterThanOrEqualTo(1.10),
              reason: 'seed=$seed ${b.type} interior ceiling clearance >= 2.95m',
            );
            break;
          }
        }
        expect(
          anyDoorWalkable,
          isTrue,
          reason: 'seed=$seed ${b.type} at ${b.center} must be reachable from outside',
        );
      }
    }

    // Verify Torres da Fenda Signal Tower glider redeploy + central Watchtower Rift.
    final game = GameController(aerialDrop: false);
    addTearDown(game.dispose);
    final signalRift = game.world.signalRiftAnchor!;
    expect(horizontalDistance(signalRift, const Vec3(65, 0, 106)), lessThan(6));
    game.world.player.position = signalRift;
    game.world.player.grounded = true;
    game.world.player.gliding = false;
    game.update(1 / 60);
    expect(game.world.player.gliding, isTrue);
    expect(game.world.player.position.y, greaterThan(signalRift.y + 35));
    expect(game.message, contains('Fenda'));
  });

  test('bots reach every loot item across 300 seeds with existing BotNavigation',
      () {
    var totalLootChecked = 0;
    for (var seed = 0; seed < 300; seed++) {
      final world = GameWorld(seed: seed);
      expect(world.obstacles.length, lessThan(767));
      expect(world.loot.length, lessThanOrEqualTo(96));

      for (var li = 0; li < world.loot.length; li++) {
        final nav = BotNavigation();
        final targetLoot = world.loot[li];
        final start = _findExteriorStart(world, targetLoot);
        final bot = Bot(
          start,
          id: li % 8,
          patrolTarget: targetLoot.position,
        );
        bot.grounded = true;
        bot.verticalSpeed = 0;

        var reached = false;
        const dt = 1.0 / 30.0;
        for (var step = 0; step < 480; step++) {
          final wp = nav.lootWaypoint(world, bot, targetLoot);
          final dir = nav.steer(world, bot, wp, dt);
          world.move(bot, dir * (7.8 * dt));
          CharacterController.vertical(world, bot, dt);
          if (horizontalDistance(bot.position, targetLoot.position) < 2.1 &&
              (targetLoot.position.y - bot.position.y).abs() < 2.0) {
            reached = true;
            break;
          }
        }
        expect(
          reached,
          isTrue,
          reason:
              'seed=$seed loot[$li] (${targetLoot.kind} at (${targetLoot.position.x.toStringAsFixed(2)},${targetLoot.position.y.toStringAsFixed(2)},${targetLoot.position.z.toStringAsFixed(2)})) unreachable from (${start.x.toStringAsFixed(2)},${start.y.toStringAsFixed(2)},${start.z.toStringAsFixed(2)}) (ended at (${bot.position.x.toStringAsFixed(2)},${bot.position.y.toStringAsFixed(2)},${bot.position.z.toStringAsFixed(2)}))',
        );
        totalLootChecked++;
      }
    }
    expect(totalLootChecked, greaterThan(9000));
  });

  test('software WorldRenderer draw-call telemetry across all 8 POIs', () async {
    final game = GameController(aerialDrop: false);
    addTearDown(game.dispose);
    final renderer = WorldRenderer(game);
    addTearDown(renderer.dispose);
    final drawsByPoi = <String, int>{};
    for (var i = 0; i < IslandPois.centers.length; i++) {
      final c = IslandPois.centers[i];
      final gy = Terrain.height(c.x, c.z - 32);
      game.world.player.position = Vec3(c.x, gy, c.z - 32);
      game.world.player.yaw = 0;
      game.pitch = -0.06;
      game.cameraRig.reset();
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder);
      renderer.paint(canvas, const Size(640, 360));
      recorder.endRecording().dispose();
      drawsByPoi[IslandPois.names[i]] = renderer.upload.drawCalls;
      expect(renderer.upload.drawCalls, greaterThan(0));
    }
    // ignore: avoid_print
    print('SOFTWARE-RENDERER-DRAW-CALLS $drawsByPoi');
  });
}
