import 'dart:math' as math;
import '../engine/math3d.dart';
import '../engine/world.dart';
import '../entities/entities.dart';

/// Fixed-step kinematic capsule controller; feet use the same triangles as GLES.
class CharacterController {
  double coyote = .1, jumpBuffer = 0;
  void requestJump() => jumpBuffer = .12;

  void move(GameWorld world, Vec3 input, double speed, double dt) {
    final actor = world.player;
    coyote = actor.grounded ? .1 : math.max(0, coyote - dt);
    jumpBuffer = math.max(0, jumpBuffer - dt);
    if (jumpBuffer > 0 && coyote > 0 && !actor.gliding) {
      actor.verticalSpeed = 9;
      actor.grounded = false;
      jumpBuffer = coyote = 0;
    }
    final target = input * speed;
    final rate = input.length > .03 ? (actor.grounded ? 15.0 : 5.0) : 20.0;
    actor.velocity += (target - actor.velocity) * (1 - math.exp(-rate * dt));
    if (actor.velocity.length < .015) {
      actor.velocity = Vec3.zero;
    }
    world.move(actor, actor.velocity * dt);
  }

  static void vertical(GameWorld world, Actor actor, double dt) {
    final floor = world.floorAt(actor.position, actor.position.y);
    actor.groundNormal = world.groundNormal(actor.position);
    if (actor.skydiving && actor.position.y - floor < 22) {
      actor.skydiving = false;
      actor.verticalSpeed = -4.8;
    }
    if (actor.skydiving) {
      actor.verticalSpeed = math.max(-20, actor.verticalSpeed - 36 * dt);
    } else if (actor.gliding) {
      actor.verticalSpeed = actor.verticalSpeed > 0
          ? math.max(-4.8, actor.verticalSpeed - 19 * dt)
          : -4.8;
    } else if (actor.verticalSpeed <= 0 && actor.position.y <= floor + .18) {
      actor.position = Vec3(actor.position.x, floor, actor.position.z);
      actor.verticalSpeed = 0;
      actor.grounded = true;
      return;
    } else {
      actor.verticalSpeed = math.max(-48, actor.verticalSpeed - 28 * dt);
    }
    var y = actor.position.y + actor.verticalSpeed * dt;
    if (actor.verticalSpeed > 0 && !actor.gliding) {
      final ceiling = world.ceilingAt(actor);
      if (y > ceiling) {
        y = math.max(actor.position.y, ceiling);
        actor.verticalSpeed = 0;
      }
    }
    actor.grounded = y <= floor && actor.verticalSpeed <= 0;
    actor.position =
        Vec3(actor.position.x, math.max(floor, y), actor.position.z);
    if (actor.grounded) {
      actor.verticalSpeed = 0;
      actor.gliding = false;
      actor.skydiving = false;
    }
  }
}
