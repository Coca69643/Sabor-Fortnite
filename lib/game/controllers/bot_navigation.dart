import 'dart:math' as math;
import '../engine/math3d.dart';
import '../engine/world.dart';
import '../entities/entities.dart';

/// Front/side swept feet sensors plus a net-progress watchdog, shared by all FSM states.
class BotNavigation {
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
        if (!world.traversable(bot, point)) break;
        clearance = distance;
      }
      if (clearance < .35) continue;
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
    return best;
  }
}
