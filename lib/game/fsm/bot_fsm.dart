import '../entities/entities.dart';
import 'state_machine.dart';
import 'actor_hfsm.dart';

enum BotState {
  patrol,
  seekLoot,
  openChest,
  evadeStorm,
  investigate,
  engage,
  strafe,
  takeCover,
  flee,
  heal,
  eliminated,
  airDrop
}

class BotSignals {
  const BotSignals(
      {required this.health,
      required this.distance,
      required this.visible,
      this.target,
      this.heardShot = false,
      this.recentlyHurt = false,
      this.lootAvailable = false,
      this.atChest = false,
      this.stormThreat = false,
      this.safeToHeal = false});
  final Actor? target;
  final bool lootAvailable, atChest, stormThreat;
  final double health, distance;
  final bool visible, heardShot, recentlyHurt, safeToHeal;
}

class BotFsm extends StateMachine<BotState> {
  BotFsm() : super(BotState.patrol, terminal: BotState.eliminated);

  final hfsm = BotHfsm();
  Actor? currentTarget;

  void update(BotSignals s, double dt) => step(
      health: s.health,
      distance: s.distance,
      visible: s.visible,
      target: s.target,
      heardShot: s.heardShot,
      recentlyHurt: s.recentlyHurt,
      lootAvailable: s.lootAvailable,
      atChest: s.atChest,
      stormThreat: s.stormThreat,
      safeToHeal: s.safeToHeal,
      dt: dt);
  void step(
      {required double health,
      required double distance,
      required bool visible,
      Actor? target,
      bool heardShot = false,
      bool recentlyHurt = false,
      bool lootAvailable = false,
      bool atChest = false,
      bool stormThreat = false,
      bool safeToHeal = false,
      bool airDrop = false,
      required double dt}) {
    currentTarget = health > 0 ? target : null;
    hfsm.step(
        dt: dt,
        alive: health > 0,
        airDrop: airDrop,
        storm: stormThreat,
        hurt: recentlyHurt || (state == BotState.takeCover && elapsed < 1.4),
        combat: visible || heardShot || health < 32,
        looting: lootAvailable || atChest,
        healing: health < 32 && safeToHeal);
    final BotState next;
    switch (hfsm.tactical.state) {
      case Tactic.eliminated:
        next = BotState.eliminated;
      case Tactic.airDrop:
        next = BotState.airDrop;
      case Tactic.stormEscape:
        next = BotState.evadeStorm;
      case Tactic.defensiveBuild:
        next = health < 32 ? BotState.flee : BotState.takeCover;
      case Tactic.healing:
        next = BotState.heal;
      case Tactic.looting:
        next = atChest ? BotState.openChest : BotState.seekLoot;
      case Tactic.combatStrafe:
        next = health < 32
            ? BotState.flee
            : !visible
                ? BotState.investigate
                : state == BotState.strafe && elapsed < 1.8
                    ? BotState.strafe
                    : state == BotState.engage && elapsed > .8
                        ? BotState.strafe
                        : BotState.engage;
      default:
        next = BotState.patrol;
    }
    transition(next);
    tick(dt);
  }
}
