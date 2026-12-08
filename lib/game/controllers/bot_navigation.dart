import 'dart:math' as math;
import '../engine/math3d.dart';
import '../engine/world.dart';
import '../engine/world_regions.dart';
import '../entities/entities.dart';

/// Front/side swept feet sensors plus a net-progress watchdog, shared by all FSM states.
class _LootRoute {
  _LootRoute(this.loot, this.points);
  final Loot loot;
  final List<Vec3> points;
  int index = 0;
}

class BotNavigation {
  final Map<int, _LootRoute> _routes = {};
  Vec3 lootWaypoint(GameWorld world, Bot bot, Loot loot) {
    var route = _routes[bot.id];
    if (route == null || route.loot != loot) {
      final points = <Vec3>[];
      for (final center in WorldRegions.houses) {
        if ((loot.position.x - center.x).abs() > 5 ||
            (loot.position.z - center.z).abs() > 6) {
          continue;
        }
        final base = GameWorld.terrainHeight(center.x, center.z);
        Vec3 at(double x, double y, double z) =>
            Vec3(center.x + x, base + y, center.z + z);
        if ((bot.position.x - center.x).abs() > 4.7 ||
            (bot.position.z - center.z).abs() > 5.8) {
          points.addAll([at(0, 0, -7.2), at(0, 0, -4.8)]);
        }
        if (loot.position.y > base + 2 && bot.position.y < base + 3.2) {
          points.addAll([at(3.8, 0, -4.9), at(3.8, 3.4, 1.8)]);
        }
        if (loot.position.y > base + 5 && bot.position.y < base + 6.6) {
          points.addAll([
            at(0, 3.4, 1.8),
            at(0, 3.4, -4.9),
            at(-3.8, 3.4, -4.9),
            at(-3.8, 6.8, 1.8)
          ]);
        }
        break;
      }
      if (horizontalDistance(loot.position, WorldRegions.rifts) < 22 &&
          loot.position.y > 10) {
        final center = WorldRegions.rifts +
            Vec3(loot.position.x < WorldRegions.rifts.x ? -12 : 12, 0, 0);
        final base = GameWorld.terrainHeight(center.x, center.z);
        points.addAll([
          Vec3(center.x + 3, base, center.z - 22.2),
          Vec3(center.x + 3, base + 6.2, center.z - 9),
          Vec3(center.x + 3, base + 12, center.z + 4)
        ]);
      }
      points.add(loot.position);
      route = _LootRoute(loot, points);
      _routes[bot.id] = route;
    }
    while (route.index < route.points.length - 1 &&
        bot.position.distanceTo(route.points[route.index]) < 1.1) {
      route.index++;
    }
    return route.points[route.index];
  }

  void rest(Bot bot) {
    bot.stuckTime = 0;
    bot.progressAnchor = bot.position;
  }

  Vec3 steer(GameWorld world, Bot bot, Vec3 target, double dt) {
    final desired =
        Vec3(target.x - bot.position.x, 0, target.z - bot.position.z)
            .normalized;
    bot.progressAnchor ??= bot.position;
    if (horizontalDistance(bot.position, bot.progressAnchor!) > .4) {
      bot.progressAnchor = bot.position;
      bot.stuckTime = 0;
    } else {
      bot.stuckTime += dt;
    }
    bot.avoidRemaining = math.max(0, bot.avoidRemaining - dt);
    if (bot.stuckTime >= .8) {
      bot.avoidDirection =
          desired.rotateY(bot.id.isEven ? math.pi / 2 : -math.pi / 2);
      bot.yaw = math.atan2(bot.avoidDirection.x, bot.avoidDirection.z);
      bot.avoidRemaining = .85;
      bot.unstuckCount++;
      if (bot.grounded) {
        bot.verticalSpeed = 9;
        bot.grounded = false;
      }
      bot.stuckTime = 0;
      bot.progressAnchor = bot.position;
    }
    bot.sensorTime -= dt;
    if (bot.sensorTime > 0) {
      return bot.steering;
    }
    bot.sensorTime = .10;
    final preferred = bot.avoidRemaining > 0 ? bot.avoidDirection : desired;
    Vec3 best = Vec3.zero;
    var score = -double.infinity;
    // Rays include actor-radius collision and support-height/slope lookahead.
    for (final angle in const [
      0.0,
      .55,
      -.55,
      1.1,
      -1.1,
      1.57,
      -1.57,
      2.35,
      -2.35,
      3.14
    ]) {
      final direction = preferred.rotateY(angle);
      var clearance = 0.0;
      for (final distance in const [.35, .75, 1.3, 2.0]) {
        final point = bot.position + direction * distance;
        if (!world.traversable(bot, point)) {
          break;
        }
        clearance = distance;
      }
      if (clearance < .35) {
        continue;
      }
      final candidate = direction.dot(preferred) * 2 + clearance;
      if (candidate > score) {
        score = candidate;
        best = direction;
      }
    }
    if (best.length > 0 &&
        preferred.dot(best) < .8 &&
        bot.avoidRemaining <= 0) {
      bot.avoidDirection = best;
      bot.avoidRemaining = .35;
    }
    bot.steering = best;
    return best;
  }
}
