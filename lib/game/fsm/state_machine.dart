/// Small deterministic FSM with lifecycle hooks, time-in-state and terminal guards.
/// No Flutter, controller, renderer or entity dependency.
class StateMachine<S extends Enum> {
  StateMachine(this.state, {this.terminal, this.onExit, this.onEnter});
  S state;
  final S? terminal;
  final void Function(S)? onExit;
  final void Function(S)? onEnter;
  double elapsed = 0;
  int transitions = 0;

  bool transition(S next) {
    if (state == next || state == terminal) return false;
    onExit?.call(state);
    state = next;
    elapsed = 0;
    transitions++;
    onEnter?.call(next);
    return true;
  }

  void tick(double dt) {
    if (dt.isFinite && dt > 0) elapsed += dt;
  }
}
