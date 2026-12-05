import 'dart:math' as math;

import '../entities/entities.dart';
import 'math3d.dart';
import 'island_pois.dart';

class GameWorld {
  GameWorld({int seed = 42, this.quick = false}) {
    final random = math.Random(seed);
    // A readable central combat arena; no random obstruction at spawn.
    obstacles.addAll(const [
      Obstacle(
        position: Vec3(-8, 0, 13),
        size: Vec3(5, 2.7, 1),
        kind: ObstacleKind.wall,
      ),
      Obstacle(
        position: Vec3(9, 0, 19),
        size: Vec3(5, 3, 7),
        kind: ObstacleKind.ramp,
        yaw: -0.4,
      ),
      Obstacle(
        position: Vec3(-14, 0, 26),
        size: Vec3(3, 3, 3),
        kind: ObstacleKind.crate,
      ),
      Obstacle(
        position: Vec3(17, 0, -9),
        size: Vec3(4, 2, 3),
        kind: ObstacleKind.rock,
      ),
      Obstacle(
        position: Vec3(-5, 0, -12),
        size: Vec3(3, 2.5, 3),
        kind: ObstacleKind.crate,
      ),
    ]);
    for (var i = 0; i < 48; i++) {
      final angle = random.nextDouble() * math.pi * 2;
      final radius = 23 + random.nextDouble() * 48;
      final tree = i % 3 != 0;
      obstacles.add(
        Obstacle(
          position: Vec3(math.sin(angle) * radius, 0, math.cos(angle) * radius),
          size: tree
              ? Vec3(3.5, 6 + random.nextDouble() * 3, 3.5)
              : const Vec3(3, 2, 3),
          kind: tree ? ObstacleKind.tree : ObstacleKind.rock,
          yaw: random.nextDouble() * math.pi,
        ),
      );
    }
    for (var i = 0; i < 7; i++) {
      final angle = (i / 7) * math.pi * 2;
      final radius = i == 0 ? 22.0 : 29.0 + random.nextDouble() * 18;
      var p = Vec3(math.sin(angle) * radius, 0, math.cos(angle) * radius);
      for (var attempt = 0; attempt < 20 && blocked(p); attempt++) {
        p = p + const Vec3(2, 0, -2);
      }
      bots.add(Bot(p, id: i, patrolTarget: p + const Vec3(5, 0, 4)));
    }
    loot.addAll([
      Loot(const Vec3(-3, 0, 5), LootKind.shield),
      Loot(const Vec3(4, 0, 9), LootKind.ammo),
      Loot(const Vec3(7, 0, 5), LootKind.wood),
      Loot(const Vec3(-7, 0, -4), LootKind.health),
      Loot(const Vec3(12, 0, 2), LootKind.stone),
    ]);
    for (var i = 0; i < 15; i++) {
      final angle = i * 2.4;
      final radius = 12.0 + (i % 4) * 8;
      loot.add(
        Loot(
          Vec3(math.sin(angle) * radius, 0, math.cos(angle) * radius),
          LootKind.values[i % LootKind.values.length],
        ),
      );
    }
    // Navigable ruins: broken walls, an entry gap and a ramp to a terrace.
    for (final center in ruinCenters) {
      obstacles.removeWhere((o) => horizontalDistance(o.position, center) < 7);
      for (final dx in [-4.0, 4.0]) {
        obstacles.add(Obstacle(
            position: center + Vec3(dx, 0, 0),
            size: const Vec3(.7, 4, 8),
            kind: ObstacleKind.wall,
            stone: true));
      }
      obstacles.add(Obstacle(
          position: center + const Vec3(0, 0, 4),
          size: const Vec3(8, 3, .7),
          kind: ObstacleKind.wall,
          stone: true));
      obstacles.add(Obstacle(
          position: center + const Vec3(3, 0, -7),
          size: const Vec3(3, 3.2, 6),
          kind: ObstacleKind.ramp,
          stone: true));
      loot.add(Loot(center, LootKind.chest, rarity: WeaponRarity.epic));
    }
    loot.addAll([
      Loot(const Vec3(2, 0, 4), LootKind.weapon, rarity: WeaponRarity.rare),
      Loot(const Vec3(-10, 0, 17), LootKind.weapon,
          rarity: WeaponRarity.legendary),
      Loot(const Vec3(8, 0, -2), LootKind.chest, rarity: WeaponRarity.rare),
    ]);
    IslandPois.populate(obstacles, loot);
    for (var i = 0; i < obstacles.length; i++) {
      final o = obstacles[i];
      obstacles[i] = Obstacle(
          position: Vec3(
              o.position.x,
              terrainHeight(o.position.x, o.position.z) + o.position.y,
              o.position.z),
          size: o.size,
          kind: o.kind,
          yaw: o.yaw,
          built: o.built,
          stone: o.stone,
          metal: o.metal);
    }
    for (final bot in bots) {
      bot.position = Vec3(bot.position.x,
          terrainHeight(bot.position.x, bot.position.z), bot.position.z);
      if (blocked(bot.position)) {
        for (var attempt = 0;
            attempt < 40 && blocked(bot.position);
            attempt++) {
          final x = bot.position.x + 1.5, z = bot.position.z + 1;
          bot.position = Vec3(x, terrainHeight(x, z), z);
        }
      }
      bot.shield = 25;
    }
    for (var i = 0; i < loot.length; i++) {
      final l = loot[i];
      loot[i] = Loot(
          Vec3(
              l.position.x,
              terrainHeight(l.position.x, l.position.z) + l.position.y,
              l.position.z),
          l.kind,
          rarity: l.rarity);
    }
  }

  final bool quick;
  static const ruinCenters = [
    Vec3(-23, 0, 7),
    Vec3(24, 0, 31),
    Vec3(-17, 0, -29)
  ];
  String poiAt(Vec3 p) => IslandPois.nameAt(p);
  static const terrainCell = 6.0;

  /// Barycentric height on the EXACT triangles drawn by the ground pass.
  /// Rendering and physics cannot disagree on the surface between grid nodes.
  static double terrainHeight(double x, double z) {
    final x0 = (x / terrainCell).floor() * terrainCell;
    final z0 = (z / terrainCell).floor() * terrainCell;
    final u = (x - x0) / terrainCell, v = (z - z0) / terrainCell;
    final a = _elevation(x0, z0), b = _elevation(x0 + terrainCell, z0);
    final c = _elevation(x0, z0 + terrainCell),
        d = _elevation(x0 + terrainCell, z0 + terrainCell);
    return u + v <= 1
        ? a + (b - a) * u + (c - a) * v
        : d + (c - d) * (1 - u) + (b - d) * (1 - v);
  }

  static double _elevation(double x, double z) {
    // Flat construction pads guarantee continuous roof/bridge traversal.
    if ((x - IslandPois.village.x).abs() < 17 &&
        (z - IslandPois.village.z).abs() < 17) {
      return 0;
    }
    final lakeX = (x - IslandPois.lagoon.x) / 12,
        lakeZ = (z - IslandPois.lagoon.z) / 17;
    if (lakeX * lakeX + lakeZ * lakeZ < 1.15) return 0;
    final radius = math.sqrt(x * x + z * z);
    final blend = ((radius - 18) / 20).clamp(0.0, 1.0).toDouble();
    return blend * (1.4 + math.sin(x * .09) * math.cos(z * .08) * 1.4);
  }

  final player = Actor(const Vec3(0, 0, -5))..shield = 50;
  final List<Obstacle> obstacles = [];
  final List<Bot> bots = [];
  final List<Loot> loot = [];
  final List<Tracer> tracers = [];
  double elapsed = 0;
  double get stormRadius => quick
      ? 48 - 40 * ((elapsed - 10) / 90).clamp(0.0, 1.0).toDouble()
      : 73 - 65 * ((elapsed - 20) / 200).clamp(0.0, 1.0).toDouble();
  double get stormCountdown => math.max(0, (quick ? 100 : 220) - elapsed);
  int get aliveBots => bots.where((b) => b.alive).length;

  /// Ramps rise from local -Z to +Z. Their actual triangular volume is used
  /// for bullets and their inclined plane is used for grounded movement.
  double floorAt(Vec3 point, double currentY) {
    var floor = terrainHeight(point.x, point.z);
    for (final o in obstacles) {
      final p = (point - o.position).rotateY(-o.yaw);
      if (o.kind != ObstacleKind.ramp) {
        final top = o.position.y + o.size.y;
        if (o.kind != ObstacleKind.tree &&
            p.x.abs() <= o.size.x / 2 &&
            p.z.abs() <= o.size.z / 2 &&
            currentY >= top - 0.12) {
          floor = math.max(floor, top);
        }
        continue;
      }
      if (p.x.abs() <= o.size.x / 2 + 0.25 && p.z.abs() <= o.size.z / 2) {
        final height = o.position.y + (p.z / o.size.z + 0.5) * o.size.y;
        if (height <= currentY + 0.65) floor = math.max(floor, height);
      }
    }
    return floor;
  }

  bool blocked(Vec3 point, {double radius = 0.48}) {
    if (point.x.abs() > 79 || point.z.abs() > 79) return true;
    for (final o in obstacles) {
      final p = (point - o.position).rotateY(-o.yaw);
      if (o.kind == ObstacleKind.ramp) {
        if (p.x.abs() < o.size.x / 2 + radius &&
            p.z.abs() < o.size.z / 2 + radius) {
          final surface = (p.z / o.size.z + 0.5).clamp(0.0, 1.0) * o.size.y;
          if (surface + o.position.y > point.y + 0.65) return true;
        }
        continue;
      }
      if (point.y >= o.size.y + o.position.y) continue;
      // Thin roof/bridge lips are walkable steps, not full-height walls.
      if (o.kind == ObstacleKind.floor &&
          point.y >= o.position.y + o.size.y - .3) {
        continue;
      }
      final tree = o.kind == ObstacleKind.tree;
      final halfX = tree ? 0.38 : o.size.x / 2;
      final halfZ = tree ? 0.38 : o.size.z / 2;
      // Do not expand thin platform edges: a ramp joins the actual edge, not
      // the actor-radius-inflated side. Expanding it blocks feet prematurely.
      final padding = o.kind == ObstacleKind.floor ? 0.0 : radius;
      if (p.x.abs() < halfX + padding && p.z.abs() < halfZ + padding) {
        return true;
      }
    }
    return false;
  }

  void move(Actor actor, Vec3 delta) {
    final x = actor.position + Vec3(delta.x, 0, 0);
    if (!blocked(x)) actor.position = x;
    final z = actor.position + Vec3(0, 0, delta.z);
    if (!blocked(z)) actor.position = z;
  }

  double? obstacleHit(Vec3 origin, Vec3 direction, Obstacle obstacle) {
    final o = obstacle;
    if (o.kind == ObstacleKind.ramp) {
      // Clip a ray against five half-spaces of a triangular prism.
      final local = (origin - o.position).rotateY(-o.yaw);
      final ray = direction.rotateY(-o.yaw);
      var enter = 0.0;
      var exit = double.infinity;
      final slope = o.size.y / o.size.z;
      final planes = <(Vec3, double)>[
        (const Vec3(1, 0, 0), o.size.x / 2),
        (const Vec3(-1, 0, 0), o.size.x / 2),
        (const Vec3(0, -1, 0), 0),
        (const Vec3(0, 0, 1), o.size.z / 2),
        (Vec3(0, 1, -slope), o.size.y / 2),
      ];
      for (final (normal, offset) in planes) {
        final denominator = normal.dot(ray);
        final distance = offset - normal.dot(local);
        if (denominator.abs() < 0.000001) {
          if (distance < 0) return null;
        } else {
          final t = distance / denominator;
          if (denominator < 0) {
            enter = math.max(enter, t);
          } else {
            exit = math.min(exit, t);
          }
          if (enter > exit) return null;
        }
      }
      return exit < 0 ? null : enter;
    }
    final size =
        o.kind == ObstacleKind.tree ? Vec3(0.8, o.size.y, 0.8) : o.size;
    return rayBox(origin, direction, o.center, size, o.yaw);
  }

  double raycastObstacles(Vec3 origin, Vec3 direction, double maxDistance) {
    var closest = maxDistance;
    for (final o in obstacles) {
      final hit = obstacleHit(origin, direction, o);
      if (hit != null && hit < closest) closest = hit;
    }
    if (direction.y < .1) {
      for (var t = .25; t < closest; t += .5) {
        final p = origin + direction * t;
        if (p.y <= terrainHeight(p.x, p.z)) {
          var low = math.max(0.0, t - .5), high = t;
          for (var i = 0; i < 7; i++) {
            final mid = (low + high) / 2;
            final q = origin + direction * mid;
            if (q.y <= terrainHeight(q.x, q.z)) {
              high = mid;
            } else {
              low = mid;
            }
          }
          closest = high;
          break;
        }
      }
    }
    return closest;
  }
}
