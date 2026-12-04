import 'dart:math' as math;

import 'math3d.dart';
import 'world.dart';

class GameCamera {
  const GameCamera(this.position, this.yaw, this.pitch);
  final Vec3 position;
  final double yaw;
  final double pitch;

  factory GameCamera.follow(GameWorld world, double pitch) {
    final player = world.player;
    final back = const Vec3(0.7, 1.05, -4.6).rotateY(player.yaw);
    final anchor = player.position + const Vec3(0, 1.6, 0);
    final distance = world.raycastObstacles(
      anchor,
      back.normalized,
      back.length,
    );
    final offset = back.normalized * math.max(0.3, distance - 0.25);
    return GameCamera(anchor + offset, player.yaw, pitch);
  }

  Vec3 get forward => Vec3(
        math.sin(yaw) * math.cos(pitch),
        math.sin(pitch),
        math.cos(yaw) * math.cos(pitch),
      );

  Vec3 toView(Vec3 worldPoint) {
    final p = (worldPoint - position).rotateY(-yaw);
    return Vec3(
      p.x,
      p.y * math.cos(pitch) - p.z * math.sin(pitch),
      p.y * math.sin(pitch) + p.z * math.cos(pitch),
    );
  }
}
