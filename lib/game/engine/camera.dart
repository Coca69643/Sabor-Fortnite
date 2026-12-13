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
    final crouchDrop = player.pose.crouch * .28;
    final back =
        Vec3(aiming ? 2.5 : 3.0, aiming ? .75 : 1.25, aiming ? -6.8 : -7.8)
            .rotateY(player.yaw);
    final anchor = player.position + Vec3(0, 1.8 - crouchDrop, 0);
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

/// Over-the-shoulder camera rig with short velocity lag arm, hysteresis wall
/// collision (instant pull-in, smooth recovery — zero wall bounce), and
/// smooth-envelope weapon-weight trauma shake.
class CameraRig {
  GameCamera? _camera;
  double trauma = 0;
  double recoilPitch = 0;
  double _armDistance = 8.4;
  Vec3 _lagOffset = Vec3.zero;

  void kick(double strength, {double verticalKick = 0.0}) {
    trauma = math.min(1.0, trauma + strength);
    recoilPitch = math.min(0.065, recoilPitch + verticalKick);
  }

  void reset() {
    _camera = null;
    _armDistance = 8.4;
    _lagOffset = Vec3.zero;
    recoilPitch = 0;
  }

  GameCamera get(GameWorld world, double pitch, bool aiming,
          {double zoom = 1}) =>
      _camera ?? GameCamera.follow(world, pitch, aiming: aiming, zoom: zoom);

  void update(
      GameWorld world, double pitch, bool aiming, bool sprinting, double dt,
      {double zoom = 1}) {
    final player = world.player;
    final crouchDrop = player.pose.crouch * .28;
    // Short lag arm trails player velocity subtly without shifting idle framing.
    final desiredLag = Vec3(-player.velocity.x * .018, 0, -player.velocity.z * .018);
    final lagAlpha = 1 - math.exp(-11 * dt);
    _lagOffset = _lagOffset + (desiredLag - _lagOffset) * lagAlpha;
    if (_lagOffset.length > .22) {
      _lagOffset = _lagOffset.normalized * .22;
    }

    final anchor = player.position + Vec3(0, 1.8 - crouchDrop, 0) + _lagOffset;
    final idealBack =
        Vec3(aiming ? 2.5 : 3.0, aiming ? .75 : 1.25, aiming ? -6.8 : -7.8)
            .rotateY(player.yaw);
    final desiredLen = idealBack.length;
    final dir = idealBack * (1 / desiredLen);
    final clear = world.raycastObstacles(anchor, dir, desiredLen);
    final safeDist = math.max(.30, clear - .22);
    // Asymmetric hysteresis: pull in immediately on wall contact, ease out slowly.
    if (safeDist < _armDistance) {
      _armDistance = damp(_armDistance, safeDist, 32, dt);
      if (_armDistance > safeDist + .04) {
        _armDistance = safeDist;
      }
    } else {
      _armDistance = damp(_armDistance, math.min(desiredLen, safeDist), 7.5, dt);
    }

    final desiredPos = anchor + dir * _armDistance;
    final old = _camera;
    final posAlpha = 1 - math.exp(-18 * dt);
    var position = old == null
        ? desiredPos
        : old.position + (desiredPos - old.position) * posAlpha;
    final verifyBack = position - anchor;
    final verifyLen = verifyBack.length;
    if (verifyLen > .01) {
      final verifyDir = verifyBack * (1 / verifyLen);
      final recheck =
          world.raycastObstacles(anchor, verifyDir, verifyLen);
      if (recheck < verifyLen) {
        position = anchor + verifyDir * math.max(.24, recheck - .14);
      }
    }

    trauma = damp(trauma, 0, 9.5, dt);
    recoilPitch = damp(recoilPitch, 0, 14, dt);
    // Smooth quadratic envelope prevents high-frequency jitter.
    final envelope = trauma * trauma;
    final waveYaw = (math.sin(world.elapsed * 33) * .65 +
            math.cos(world.elapsed * 19) * .35) *
        envelope *
        .018;
    final wavePitch = (math.cos(world.elapsed * 29) * .7 +
            math.sin(world.elapsed * 43) * .3) *
        envelope *
        .015;

    _camera = GameCamera(
        position, player.yaw + waveYaw, pitch + wavePitch + recoilPitch,
        focalScale: damp(
            old?.focalScale ?? .94,
            aiming
                ? 1.04 * zoom
                : player.fsm.hfsm.motion.state == Motion.skydiving
                    ? .78
                    : player.fsm.hfsm.motion.state == Motion.gliding
                        ? .87
                        : sprinting
                            ? .80
                            : .94,
            9,
            dt));
  }
}
