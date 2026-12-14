import 'dart:math' as math;
import '../fsm/player_fsm.dart';
import '../fsm/actor_hfsm.dart';

double damp(double current, double target, double rate, double dt) =>
    current + (target - current) * (1 - math.exp(-rate * dt));

/// Interpolated rig parameters, kept independent of render frame rate.
/// Supports all 14 glTF character clips plus zero-blend additive hit flinch.
class ActorPose {
  double stride = 0, gait = 0, lean = 0, crouch = 0, combat = 0;
  double recoil = 0, landing = 0, breath = 0, build = 0, reload = 0;
  double hurtFlinch = 0, deathProgress = 0, strafe = 0;
  bool wasGrounded = true;

  void shot() => recoil = 1;

  /// Immediate zero-blend-time additive reaction when taking damage.
  void triggerHurt([double intensity = 1.0]) {
    hurtFlinch = math.max(hurtFlinch, intensity.clamp(0.25, 1.0));
  }

  void reset() {
    stride = 0;
    gait = 0;
    lean = 0;
    crouch = 0;
    combat = 0;
    recoil = 0;
    landing = 0;
    breath = 0;
    build = 0;
    reload = 0;
    hurtFlinch = 0;
    deathProgress = 0;
    strafe = 0;
    wasGrounded = true;
  }

  String activeClipName({
    required bool alive,
    required bool grounded,
    required bool gliding,
    bool crouching = false,
    ActorHfsm? hfsm,
  }) {
    if (!alive) return 'Death';
    if (hurtFlinch > 0.35) return 'Hurt';
    if (gliding) return 'Glide';
    if (!grounded) return 'Jump';
    final act = hfsm?.action.state;
    if (act == Action.healing) return 'Heal';
    if (act == Action.building) return 'Build';
    if (act == Action.harvesting) return 'Harvest';
    if (act == Action.reloading) return 'Reload';
    if (act == Action.firing || recoil > 0.35) return 'Shoot';
    if (crouching || crouch > 0.55) return 'Crouch';
    if (act == Action.aiming) return 'Aim';
    if (stride > 0.52) return 'Run';
    if (stride > 0.08) return 'Walk';
    return 'Idle';
  }

  void update({
    required double dt,
    required double time,
    required double speed,
    required bool grounded,
    required double turn,
    required PlayerState state,
    bool backpedal = false,
    bool crouching = false,
    bool alive = true,
    double strafeInput = 0,
    ActorHfsm? hfsm,
  }) {
    if (!alive) {
      deathProgress = (deathProgress + dt * 1.55).clamp(0.0, 1.0).toDouble();
      hurtFlinch = damp(hurtFlinch, 0, 10, dt);
      recoil = damp(recoil, 0, 19, dt);
      return;
    }
    deathProgress = 0;
    if ((!wasGrounded && grounded) || hfsm?.motion.state == Motion.landing) {
      landing = 1;
    }
    wasGrounded = grounded;
    stride = damp(
        stride, grounded ? (speed / 9).clamp(0.0, 1.0).toDouble() : 0, 12, dt);
    gait += speed * dt * 1.8 * (backpedal ? -1 : 1);
    breath = math.sin(time * 2.3) * 0.018;
    lean = damp(lean, (turn * 1.7).clamp(-.24, .24).toDouble(), 8, dt);
    strafe = damp(strafe, strafeInput.clamp(-1.0, 1.0).toDouble(), 10, dt);
    final crouchTarget =
        crouching && grounded ? 1.0 : (!grounded ? .24 : landing * .18);
    crouch = damp(crouch, crouchTarget, 14, dt);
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
    hurtFlinch = damp(hurtFlinch, 0, 11, dt);
  }
}
