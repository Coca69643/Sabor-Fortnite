import 'dart:typed_data';

/// Each region walks the least common ancestor on transition. Paths are fixed
/// buffers allocated at actor creation, not lists created on a simulation tick.
class HfsmRegion<S extends Enum> {
  HfsmRegion(this.values, this.parents, this.state,
      {this.onEnter, this.onExit});
  final void Function(S)? onEnter, onExit;
  final List<S> values;
  final List<int> parents;
  final Int32List _entries = Int32List(16);
  S state;
  double elapsed = 0;
  int transitions = 0, entries = 0, exits = 0;
  bool isIn(S ancestor) {
    var node = state.index;
    while (node >= 0) {
      if (node == ancestor.index) {
        return true;
      }
      node = parents[node];
    }
    return false;
  }

  void enter(S next) {
    if (state == next) {
      return;
    }
    var ancestor = state.index;
    while (ancestor >= 0) {
      var candidate = next.index;
      while (candidate >= 0 && candidate != ancestor) {
        candidate = parents[candidate];
      }
      if (candidate == ancestor) {
        break;
      }
      onExit?.call(values[ancestor]);
      ancestor = parents[ancestor];
      exits++;
    }
    var cursor = next.index, count = 0;
    while (cursor != ancestor && cursor >= 0) {
      _entries[count++] = cursor;
      cursor = parents[cursor];
    }
    while (count > 0) {
      entries++;
      final node = _entries[--count];
      onEnter?.call(values[node]);
    }
    state = next;
    elapsed = 0;
    transitions++;
  }

  void tick(double dt) {
    elapsed += dt;
  }
}

enum Motion {
  root,
  alive,
  airborne,
  grounded,
  moving,
  skydiving,
  gliding,
  idle,
  walk,
  run,
  sprint,
  jump,
  fall,
  landing,
  eliminated
}

enum Action {
  root,
  active,
  combat,
  work,
  ready,
  aiming,
  firing,
  reloading,
  harvesting,
  building,
  healing,
  disabled
}

enum Tactic {
  root,
  alive,
  aerial,
  navigation,
  combat,
  airDrop,
  looting,
  patrol,
  combatStrafe,
  defensiveBuild,
  stormEscape,
  healing,
  eliminated
}

/// Orthogonal locomotion and action regions. Death terminates both; being in
/// mid-air does not overwrite reload/ADS. Landing has an explicit dwell time.
class ActorHfsm {
  final motion = HfsmRegion(Motion.values,
      const [-1, 0, 1, 1, 3, 2, 2, 3, 4, 4, 4, 2, 2, 3, 0], Motion.idle);
  final action = HfsmRegion(
      Action.values, const [-1, 0, 1, 1, 1, 2, 2, 2, 3, 3, 3, 0], Action.ready);
  bool _wasAirborne = false, terminated = false;
  void step(
      {required bool alive,
      required bool grounded,
      required double speed,
      required double verticalSpeed,
      required double dt,
      bool skydiving = false,
      bool gliding = false,
      bool aiming = false,
      bool firing = false,
      bool reloading = false,
      bool harvesting = false,
      bool building = false,
      bool healing = false}) {
    if (!dt.isFinite || dt <= 0) {
      return;
    }
    if (!alive || terminated) {
      terminated = true;
      motion.enter(Motion.eliminated);
      action.enter(Action.disabled);
    } else {
      final airborne = !grounded || gliding;
      final landing = !airborne &&
          (_wasAirborne ||
              (motion.state == Motion.landing && motion.elapsed < .16));
      motion.enter(skydiving
          ? Motion.skydiving
          : gliding
              ? Motion.gliding
              : airborne
                  ? (verticalSpeed > 0 ? Motion.jump : Motion.fall)
                  : landing
                      ? Motion.landing
                      : speed > 9
                          ? Motion.sprint
                          : speed > 4.8
                              ? Motion.run
                              : speed > .12
                                  ? Motion.walk
                                  : Motion.idle);
      action.enter(gliding || skydiving
          ? Action.disabled
          : healing
              ? Action.healing
              : reloading
                  ? Action.reloading
                  : building
                      ? Action.building
                      : harvesting
                          ? Action.harvesting
                          : firing
                              ? Action.firing
                              : aiming
                                  ? Action.aiming
                                  : Action.ready);
      _wasAirborne = airborne;
    }
    motion.tick(dt);
    action.tick(dt);
  }
}

class BotHfsm {
  final tactical = HfsmRegion(Tactic.values,
      const [-1, 0, 1, 1, 1, 2, 3, 3, 4, 4, 3, 3, 0], Tactic.patrol);
  bool terminated = false;
  void step(
      {required double dt,
      required bool alive,
      bool airDrop = false,
      bool storm = false,
      bool hurt = false,
      bool combat = false,
      bool looting = false,
      bool healing = false}) {
    if (!dt.isFinite || dt <= 0) {
      return;
    }
    terminated = terminated || !alive;
    tactical.enter(terminated
        ? Tactic.eliminated
        : airDrop
            ? Tactic.airDrop
            : storm
                ? Tactic.stormEscape
                : hurt
                    ? Tactic.defensiveBuild
                    : healing
                        ? Tactic.healing
                        : combat
                            ? Tactic.combatStrafe
                            : looting
                                ? Tactic.looting
                                : Tactic.patrol);
    tactical.tick(dt);
  }
}
