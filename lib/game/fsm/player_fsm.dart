import 'state_machine.dart';
import 'actor_hfsm.dart';

enum PlayerState {
  idle,
  gliding,
  running,
  sprinting,
  jumping,
  falling,
  aiming,
  shooting,
  building,
  reloading,
  eliminated
}

class PlayerSignals {
  const PlayerSignals(
      {required this.alive,
      required this.grounded,
      required this.verticalSpeed,
      required this.speed,
      this.aiming = false,
      this.shooting = false,
      this.building = false,
      this.reloading = false});
  final bool alive, grounded, aiming, shooting, building, reloading;
  final double verticalSpeed, speed;
}

class PlayerFsm extends StateMachine<PlayerState> {
  PlayerFsm() : super(PlayerState.idle, terminal: PlayerState.eliminated);

  final hfsm = ActorHfsm();
  LocomotionState locomotion = LocomotionState.grounded;
  PlayerAction action = PlayerAction.none;
  void update(PlayerSignals s, double dt) => step(
      alive: s.alive,
      grounded: s.grounded,
      verticalSpeed: s.verticalSpeed,
      speed: s.speed,
      aiming: s.aiming,
      shooting: s.shooting,
      building: s.building,
      reloading: s.reloading,
      dt: dt);
  void step(
      {required bool alive,
      required bool grounded,
      required double verticalSpeed,
      required double speed,
      bool gliding = false,
      bool skydiving = false,
      bool harvesting = false,
      bool healing = false,
      bool aiming = false,
      bool shooting = false,
      bool building = false,
      bool reloading = false,
      required double dt}) {
    hfsm.step(
        alive: alive,
        grounded: grounded,
        verticalSpeed: verticalSpeed,
        speed: speed,
        gliding: gliding,
        skydiving: skydiving,
        aiming: aiming,
        firing: shooting,
        reloading: reloading,
        harvesting: harvesting,
        building: building,
        healing: healing,
        dt: dt);
    if (state == PlayerState.eliminated) {
      tick(dt);
      return;
    }
    locomotion = !alive
        ? LocomotionState.eliminated
        : gliding
            ? LocomotionState.gliding
            : !grounded
                ? LocomotionState.airborne
                : speed > 7.6
                    ? LocomotionState.sprinting
                    : speed > .1
                        ? LocomotionState.locomotion
                        : LocomotionState.grounded;
    action = !alive || gliding
        ? PlayerAction.none
        : reloading
            ? PlayerAction.reloading
            : building
                ? PlayerAction.building
                : shooting
                    ? PlayerAction.combat
                    : aiming
                        ? PlayerAction.ads
                        : PlayerAction.none;
    final next = !alive
        ? PlayerState.eliminated
        : gliding
            ? PlayerState.gliding
            : !grounded
                ? verticalSpeed > 0
                    ? PlayerState.jumping
                    : PlayerState.falling
                : reloading
                    ? PlayerState.reloading
                    : building
                        ? PlayerState.building
                        : shooting
                            ? PlayerState.shooting
                            : aiming
                                ? PlayerState.aiming
                                : speed > 7.6
                                    ? PlayerState.sprinting
                                    : speed > .1
                                        ? PlayerState.running
                                        : PlayerState.idle;
    transition(next);
    tick(dt);
  }
}

enum LocomotionState {
  grounded,
  locomotion,
  sprinting,
  airborne,
  gliding,
  eliminated
}

enum PlayerAction { none, ads, combat, building, reloading }
