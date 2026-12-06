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

  void update(BotSignals s, double dt) {
    BotState next;
    if (s.health <= 0) {
      next = BotState.eliminated;
    } else if (s.stormThreat) {
      next = BotState.evadeStorm;
    } else if (s.health < 32) {
      next = s.safeToHeal ? BotState.heal : BotState.flee;
    } else if (s.recentlyHurt ||
        (state == BotState.takeCover && elapsed < 1.4)) {
      next = BotState.takeCover;
    } else if (s.visible && s.distance < 32) {
      // Alternate tactical firing/movement phases without per-frame flapping.
      next = state == BotState.strafe && elapsed < 1.8
          ? BotState.strafe
          : state == BotState.engage && elapsed > 0.8
              ? BotState.strafe
              : BotState.engage;
    } else if (s.heardShot) {
      next = BotState.investigate;
    } else if (s.atChest) {
      next = BotState.openChest;
    } else if (s.lootAvailable) {
      next = BotState.seekLoot;
    } else {
      next = BotState.patrol;
    }
    transition(next);
    tick(dt);
  }
}
