import 'dart:math' as math;

import '../entities/entities.dart';
import 'math3d.dart';

class GameWorld {
  GameWorld({int seed = 42}) {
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
  }

  final player = Actor(const Vec3(0, 0, -5))..shield = 50;
  final List<Obstacle> obstacles = [];
  final List<Bot> bots = [];
  final List<Loot> loot = [];
  final List<Tracer> tracers = [];
  double elapsed = 0;
  double get stormRadius =>
      73 - 65 * ((elapsed - 20) / 200).clamp(0.0, 1.0).toDouble();
  double get stormCountdown => math.max(0, 220 - elapsed);
  int get aliveBots => bots.where((b) => b.alive).length;

  /// Ramps rise from local -Z to +Z. Their actual triangular volume is used
  /// for bullets and their inclined plane is used for grounded movement.
  double floorAt(Vec3 point, double currentY) {
    var floor = 0.0;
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
        final height = (p.z / o.size.z + 0.5) * o.size.y;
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
          if (surface > point.y + 0.65) return true;
        }
        continue;
      }
      if (point.y >= o.size.y + o.position.y) continue;
      final tree = o.kind == ObstacleKind.tree;
      final halfX = tree ? 0.38 : o.size.x / 2;
      final halfZ = tree ? 0.38 : o.size.z / 2;
      if (p.x.abs() < halfX + radius && p.z.abs() < halfZ + radius) return true;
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
    // The ground also stops downward shots.
    if (direction.y < -0.0001 && origin.y > 0) {
      final ground = -origin.y / direction.y;
      if (ground < closest) closest = ground;
    }
    return closest;
  }
}
