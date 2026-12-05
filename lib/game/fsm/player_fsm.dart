import 'state_machine.dart';

enum PlayerState {
  idle,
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

  void update(PlayerSignals s, double dt) {
    final next = !s.alive
        ? PlayerState.eliminated
        : !s.grounded
            ? (s.verticalSpeed > 0 ? PlayerState.jumping : PlayerState.falling)
            : s.reloading
                ? PlayerState.reloading
                : s.building
                    ? PlayerState.building
                    : s.shooting
                        ? PlayerState.shooting
                        : s.aiming
                            ? PlayerState.aiming
                            : s.speed > 7.6
                                ? PlayerState.sprinting
                                : s.speed > 0.1
                                    ? PlayerState.running
                                    : PlayerState.idle;
    transition(next);
    tick(dt);
  }
}
