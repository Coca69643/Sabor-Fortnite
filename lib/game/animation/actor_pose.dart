import 'dart:math' as math;
import '../fsm/player_fsm.dart';
import '../fsm/actor_hfsm.dart';

double damp(double current, double target, double rate, double dt) =>
    current + (target - current) * (1 - math.exp(-rate * dt));

/// Interpolated rig parameters, kept independent of render frame rate.
class ActorPose {
  double stride = 0, gait = 0, lean = 0, crouch = 0, combat = 0;
  double recoil = 0, landing = 0, breath = 0, build = 0, reload = 0;
  bool wasGrounded = true;

  void shot() => recoil = 1;

  void update(
      {required double dt,
      required double time,
      required double speed,
      required bool grounded,
      required double turn,
      required PlayerState state,
      bool backpedal = false,
      ActorHfsm? hfsm}) {
    if ((!wasGrounded && grounded) || hfsm?.motion.state == Motion.landing) {
      landing = 1;
    }
    wasGrounded = grounded;
    stride = damp(
        stride, grounded ? (speed / 9).clamp(0.0, 1.0).toDouble() : 0, 12, dt);
    gait += speed * dt * 1.8 * (backpedal ? -1 : 1);
    breath = math.sin(time * 2.3) * 0.018;
    lean = damp(lean, (turn * 1.7).clamp(-.24, .24).toDouble(), 8, dt);
    crouch = damp(crouch, !grounded ? .24 : landing * .18, 15, dt);
    combat = damp(
        combat,
        hfsm != null
            ? (hfsm.action.isIn(Action.combat) ? 1 : 0)
            : state == PlayerState.aiming || state == PlayerState.shooting
                ? 1
                : 0,
        12,
        dt);
    build = damp(
        build,
        (hfsm?.action.state == Action.building || state == PlayerState.building)
            ? 1
            : 0,
        10,
        dt);
    reload = damp(
        reload,
        (hfsm?.action.state == Action.reloading ||
                state == PlayerState.reloading)
            ? 1
            : 0,
        8,
        dt);
    recoil = damp(recoil, 0, 19, dt);
    landing = damp(landing, 0, 10, dt);
  }
}
