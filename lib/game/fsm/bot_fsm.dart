import 'state_machine.dart';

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
  eliminated
}

class BotSignals {
  const BotSignals(
      {required this.health,
      required this.distance,
      required this.visible,
      this.heardShot = false,
      this.recentlyHurt = false,
      this.lootAvailable = false,
      this.atChest = false,
      this.stormThreat = false,
      this.safeToHeal = false});
  final bool lootAvailable, atChest, stormThreat;
  final double health, distance;
  final bool visible, heardShot, recentlyHurt, safeToHeal;
}

class BotFsm extends StateMachine<BotState> {
  BotFsm() : super(BotState.patrol, terminal: BotState.eliminated);

  void update(BotSignals s, double dt) => step(
      health: s.health,
      distance: s.distance,
      visible: s.visible,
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
      bool heardShot = false,
      bool recentlyHurt = false,
      bool lootAvailable = false,
      bool atChest = false,
      bool stormThreat = false,
      bool safeToHeal = false,
      required double dt}) {
    BotState next;
    if (health <= 0) {
      next = BotState.eliminated;
    } else if (stormThreat) {
      next = BotState.evadeStorm;
    } else if (health < 32) {
      next = safeToHeal ? BotState.heal : BotState.flee;
    } else if (recentlyHurt || (state == BotState.takeCover && elapsed < 1.4)) {
      next = BotState.takeCover;
    } else if (visible && distance < 58) {
      // Alternate tactical firing/movement phases without per-frame flapping.
      next = state == BotState.strafe && elapsed < 1.8
          ? BotState.strafe
          : state == BotState.engage && elapsed > 0.8
              ? BotState.strafe
              : BotState.engage;
    } else if (heardShot) {
      next = BotState.investigate;
    } else if (atChest) {
      next = BotState.openChest;
    } else if (lootAvailable) {
      next = BotState.seekLoot;
    } else {
      next = BotState.patrol;
    }
    transition(next);
    tick(dt);
  }
}
