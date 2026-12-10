import 'dart:math' as math;
import '../animation/actor_pose.dart';
import 'math3d.dart';
import '../fsm/actor_hfsm.dart';
import 'world.dart';

class GameCamera {
  GameCamera(this.position, this.yaw, this.pitch, {this.focalScale = .94})
      : _cy = math.cos(yaw),
        _sy = math.sin(yaw),
        _cp = math.cos(pitch),
        _sp = math.sin(pitch);
  final double _cy, _sy, _cp, _sp;
  final Vec3 position;
  final double yaw, pitch, focalScale;

  factory GameCamera.follow(GameWorld world, double pitch,
      {bool aiming = false, double zoom = 1}) {
    final player = world.player;
    final back =
        Vec3(aiming ? 2.5 : 3.0, aiming ? .75 : 1.25, aiming ? -6.8 : -7.8)
            .rotateY(player.yaw);
    final anchor = player.position + const Vec3(0, 1.8, 0);
    final distance =
        world.raycastObstacles(anchor, back.normalized, back.length);
    return GameCamera(anchor + back.normalized * math.max(.3, distance - .25),
        player.yaw, pitch,
        focalScale: aiming ? 1.04 * zoom : .94);
  }
  Vec3 get forward => Vec3(math.sin(yaw) * math.cos(pitch), math.sin(pitch),
      math.cos(yaw) * math.cos(pitch));
  Vec3 toView(Vec3 worldPoint) {
    final x = worldPoint.x - position.x,
        y = worldPoint.y - position.y,
        z = worldPoint.z - position.z;
    final vx = x * _cy - z * _sy, vz = x * _sy + z * _cy;
    return Vec3(vx, y * _cp - vz * _sp, y * _sp + vz * _cp);
  }
}

/// A single camera snapshot is shared by aiming and rendering each frame.
/// Shake is deterministic, never random per getter, so the reticle stays honest.
class CameraRig {
  GameCamera? _camera;
  double trauma = 0;
  void kick(double strength) => trauma = math.min(1, trauma + strength);
  void reset() => _camera = null;
  GameCamera get(GameWorld world, double pitch, bool aiming,
          {double zoom = 1}) =>
      _camera ?? GameCamera.follow(world, pitch, aiming: aiming, zoom: zoom);
  void update(
      GameWorld world, double pitch, bool aiming, bool sprinting, double dt,
      {double zoom = 1}) {
    final target = GameCamera.follow(world, pitch, aiming: aiming, zoom: zoom);
    final old = _camera ?? target;
    final t = 1 - math.exp(-16 * dt);
    var position = old.position + (target.position - old.position) * t;
    // Re-clip the smoothed path so damping cannot interpolate through a wall.
    final anchor = world.player.position + const Vec3(0, 1.8, 0);
    final back = position - anchor;
    final clear = world.raycastObstacles(anchor, back.normalized, back.length);
    if (clear < back.length) {
      position = anchor + back.normalized * math.max(.2, clear - .12);
    }
    trauma = damp(trauma, 0, 12, dt);
    final shake = math.sin(world.elapsed * 113) * trauma * .012;
    _camera = GameCamera(position, world.player.yaw + shake, pitch + shake * .8,
        focalScale: damp(
            old.focalScale,
            aiming
                ? 1.04 * zoom
                : world.player.fsm.hfsm.motion.state == Motion.skydiving
                    ? .78
                    : world.player.fsm.hfsm.motion.state == Motion.gliding
                        ? .87
                        : sprinting
                            ? .80
                            : .94,
            9,
            dt));
  }
}
