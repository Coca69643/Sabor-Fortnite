import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

/// Deterministic clock source injected into [StatechartMachine].
/// Never reads the system wall clock, keeping timed transitions reproducible.
abstract interface class StatechartClock {
  int get nowMs;
}

/// Controllable deterministic clock for unit tests and simulations.
final class ManualClock implements StatechartClock {
  ManualClock([this._nowMs = 0]);

  int _nowMs;

  @override
  int get nowMs => _nowMs;

  void setMs(int nextMs) {
    if (nextMs >= _nowMs) {
      _nowMs = nextMs;
    }
  }

  void advanceMs(int deltaMs) {
    if (deltaMs > 0) {
      _nowMs += deltaMs;
    }
  }
}

/// Monotonic elapsed-time clock backed by Dart's `Stopwatch` (never wall clock).
final class StopwatchClock implements StatechartClock {
  StopwatchClock() : _stopwatch = Stopwatch()..start();

  final Stopwatch _stopwatch;

  @override
  int get nowMs => _stopwatch.elapsedMilliseconds;
}

enum StateKind {
  atomic,
  compound,
  parallel,
  history,
}

enum HistoryKind {
  shallow,
  deep,
}

/// Immutable diagnostic snapshot of one executed transition from the 64-slot ring.
final class TransitionRecord<S extends Enum> {
  const TransitionRecord({
    required this.sequence,
    required this.timestampMs,
    required this.trigger,
    required this.source,
    required this.target,
    required this.lca,
  });

  final int sequence;
  final int timestampMs;
  final String trigger;
  final S source;
  final S target;
  final S? lca;

  @override
  String toString() {
    final lcaPart = lca == null ? 'internal' : 'lca=${lca!.name}';
    return '#$sequence @${timestampMs}ms [$trigger] ${source.name} -> ${target.name} ($lcaPart)';
  }
}

/// Emitted on [StatechartMachine.changes] whenever an event or timer step mutates state.
final class StatechartChange<S extends Enum, E extends Object> {
  const StatechartChange({
    required this.sequence,
    required this.timestampMs,
    required this.trigger,
    required this.event,
    required this.activeStates,
  });

  final int sequence;
  final int timestampMs;
  final String trigger;
  final E? event;
  final List<S> activeStates;
}

/// Declarative transition specification (event-driven or delayed `after` transition).
final class TransitionDef<S extends Enum, E extends Object, C extends Object> {
  const TransitionDef._({
    required this.eventLabel,
    required this.isTimed,
    required this.delayMs,
    required this.target,
    required this.internal,
    required this.guardLabel,
    required this.actionLabel,
    required bool Function(E event)? matcher,
    required bool Function(C context, E? event)? guard,
    required void Function(C context, E? event)? action,
  })  : _matcher = matcher,
        _guard = guard,
        _action = action;

  /// Matches a specific event value via `==`.
  factory TransitionDef.event(
    E expected, {
    S? target,
    bool internal = false,
    String? eventLabel,
    String? guardLabel,
    bool Function(C context, E event)? guard,
    String? actionLabel,
    void Function(C context, E event)? action,
  }) =>
      TransitionDef<S, E, C>._(
        eventLabel: eventLabel ?? expected.toString(),
        isTimed: false,
        delayMs: 0,
        target: target,
        internal: internal || target == null,
        guardLabel: guardLabel,
        actionLabel: actionLabel,
        matcher: (E ev) => ev == expected,
        guard: guard == null ? null : (C ctx, E? ev) => guard(ctx, ev as E),
        action: action == null ? null : (C ctx, E? ev) => action(ctx, ev as E),
      );

  /// Matches any event of subtype [T], passing typed [T] to [guard] and [action].
  static TransitionDef<S, E, C>
      onType<T extends E, S extends Enum, E extends Object, C extends Object>({
    required String eventLabel,
    S? target,
    bool internal = false,
    String? guardLabel,
    bool Function(C context, T event)? guard,
    String? actionLabel,
    void Function(C context, T event)? action,
  }) =>
          TransitionDef<S, E, C>._(
            eventLabel: eventLabel,
            isTimed: false,
            delayMs: 0,
            target: target,
            internal: internal || target == null,
            guardLabel: guardLabel,
            actionLabel: actionLabel,
            matcher: (E ev) => ev is T,
            guard: guard == null ? null : (C ctx, E? ev) => guard(ctx, ev as T),
            action:
                action == null ? null : (C ctx, E? ev) => action(ctx, ev as T),
          );

  /// Delayed transition ("depois de X ms") driven by the injected [StatechartClock].
  factory TransitionDef.after({
    required int delayMs,
    required S target,
    bool internal = false,
    String? guardLabel,
    bool Function(C context)? guard,
    String? actionLabel,
    void Function(C context)? action,
  }) {
    if (delayMs < 0) {
      throw ArgumentError.value(delayMs, 'delayMs', 'Must be >= 0');
    }
    return TransitionDef<S, E, C>._(
      eventLabel: 'after(${delayMs}ms)',
      isTimed: true,
      delayMs: delayMs,
      target: target,
      internal: internal,
      guardLabel: guardLabel,
      actionLabel: actionLabel,
      matcher: null,
      guard: guard == null ? null : (C ctx, E? _) => guard(ctx),
      action: action == null ? null : (C ctx, E? _) => action(ctx),
    );
  }

  final String eventLabel;
  final bool isTimed;
  final int delayMs;
  final S? target;
  final bool internal;
  final String? guardLabel;
  final String? actionLabel;
  final bool Function(E event)? _matcher;
  final bool Function(C context, E? event)? _guard;
  final void Function(C context, E? event)? _action;

  bool matchesEvent(E event) => !isTimed && (_matcher?.call(event) ?? false);

  bool evaluateGuard(C context, E? event) => _guard?.call(context, event) ?? true;

  void executeAction(C context, E? event) => _action?.call(context, event);
}

/// Declarative state node inside a [StatechartDefinition].
final class StateDef<S extends Enum, E extends Object, C extends Object> {
  const StateDef._({
    required this.id,
    required this.kind,
    this.initial,
    this.historyKind = HistoryKind.shallow,
    this.defaultHistoryTarget,
    this.entryLabel,
    this.exitLabel,
    this.onEntry,
    this.onExit,
    this.transitions = const [],
    this.children = const [],
  });

  const StateDef.atomic(
    S id, {
    String? entryLabel,
    String? exitLabel,
    void Function(C context)? onEntry,
    void Function(C context)? onExit,
    List<TransitionDef<S, E, C>> transitions = const [],
  }) : this._(
          id: id,
          kind: StateKind.atomic,
          entryLabel: entryLabel,
          exitLabel: exitLabel,
          onEntry: onEntry,
          onExit: onExit,
          transitions: transitions,
        );

  const StateDef.compound(
    S id, {
    required S initial,
    String? entryLabel,
    String? exitLabel,
    void Function(C context)? onEntry,
    void Function(C context)? onExit,
    List<TransitionDef<S, E, C>> transitions = const [],
    required List<StateDef<S, E, C>> children,
  }) : this._(
          id: id,
          kind: StateKind.compound,
          initial: initial,
          entryLabel: entryLabel,
          exitLabel: exitLabel,
          onEntry: onEntry,
          onExit: onExit,
          transitions: transitions,
          children: children,
        );

  const StateDef.parallel(
    S id, {
    String? entryLabel,
    String? exitLabel,
    void Function(C context)? onEntry,
    void Function(C context)? onExit,
    List<TransitionDef<S, E, C>> transitions = const [],
    required List<StateDef<S, E, C>> regions,
  }) : this._(
          id: id,
          kind: StateKind.parallel,
          entryLabel: entryLabel,
          exitLabel: exitLabel,
          onEntry: onEntry,
          onExit: onExit,
          transitions: transitions,
          children: regions,
        );

  const StateDef.history(
    S id, {
    HistoryKind history = HistoryKind.shallow,
    required S defaultTarget,
  }) : this._(
          id: id,
          kind: StateKind.history,
          historyKind: history,
          defaultHistoryTarget: defaultTarget,
        );

  final S id;
  final StateKind kind;
  final S? initial;
  final HistoryKind historyKind;
  final S? defaultHistoryTarget;
  final String? entryLabel;
  final String? exitLabel;
  final void Function(C context)? onEntry;
  final void Function(C context)? onExit;
  final List<TransitionDef<S, E, C>> transitions;
  final List<StateDef<S, E, C>> children;
}

/// Compiled, immutable statechart specification. Printable via [formatText].
final class StatechartDefinition<S extends Enum, E extends Object,
    C extends Object> {
  StatechartDefinition({
    required this.id,
    required this.values,
    required this.root,
  })  : _nodeCount = values.length,
        _defined = Uint8List(values.length),
        _parents = Int32List(values.length)..fillRange(0, values.length, -1),
        _initialChild = Int32List(values.length)
          ..fillRange(0, values.length, -1),
        _defaultHistoryTarget = Int32List(values.length)
          ..fillRange(0, values.length, -1),
        _kinds = List<StateKind>.filled(values.length, StateKind.atomic),
        _historyKinds =
            List<HistoryKind>.filled(values.length, HistoryKind.shallow),
        _nodes = List<StateDef<S, E, C>?>.filled(values.length, null),
        _children =
            List<Int32List>.generate(values.length, (_) => Int32List(0)),
        _isStrictDescendant = Uint8List(values.length * values.length),
        _timedOffsets = Int32List(values.length + 1),
        _timedStates = <int>[],
        _timedTransitions = <TransitionDef<S, E, C>>[] {
    final pre = <int>[];
    void visit(StateDef<S, E, C> node, int parentIdx) {
      final idx = node.id.index;
      if (idx < 0 || idx >= _nodeCount || values[idx] != node.id) {
        throw StateError('State ${node.id} does not belong to values table.');
      }
      if (_defined[idx] != 0) {
        throw StateError('Duplicate state definition for ${node.id.name}.');
      }
      _defined[idx] = 1;
      _parents[idx] = parentIdx;
      _kinds[idx] = node.kind;
      _historyKinds[idx] = node.historyKind;
      _nodes[idx] = node;
      pre.add(idx);

      if (node.kind == StateKind.history) {
        if (parentIdx < 0 || _kinds[parentIdx] != StateKind.compound) {
          throw StateError(
              'History state ${node.id.name} must reside inside a compound state.');
        }
        if (node.children.isNotEmpty || node.transitions.isNotEmpty) {
          throw StateError(
              'History state ${node.id.name} cannot own children or transitions.');
        }
      } else if (node.kind == StateKind.atomic && node.children.isNotEmpty) {
        throw StateError(
            'Atomic state ${node.id.name} cannot declare child states.');
      } else if (node.kind == StateKind.compound && node.children.isEmpty) {
        throw StateError(
            'Compound state ${node.id.name} must declare at least one child.');
      } else if (node.kind == StateKind.parallel && node.children.length < 2) {
        throw StateError(
            'Parallel state ${node.id.name} must declare at least 2 regions.');
      }

      if (node.children.isNotEmpty) {
        final childIndices = Int32List(node.children.length);
        for (var i = 0; i < node.children.length; i++) {
          final child = node.children[i];
          if (node.kind == StateKind.parallel &&
              child.kind == StateKind.history) {
            throw StateError(
                'Parallel state ${node.id.name} cannot contain direct history pseudo-state.');
          }
          childIndices[i] = child.id.index;
          visit(child, idx);
        }
        _children[idx] = childIndices;
      }
    }

    visit(root, -1);
    _preOrder = Int32List.fromList(pre);
    _postOrder = Int32List.fromList(pre.reversed.toList());

    // Precompute O(1) strict-descendant lookup table.
    for (var i = 0; i < _preOrder.length; i++) {
      final u = _preOrder[i];
      var anc = _parents[u];
      while (anc >= 0) {
        _isStrictDescendant[u * _nodeCount + anc] = 1;
        anc = _parents[anc];
      }
    }

    // Validate initial states, history defaults, transition targets, and collect timers.
    var timedCursor = 0;
    for (var s = 0; s < _nodeCount; s++) {
      _timedOffsets[s] = timedCursor;
      if (_defined[s] == 0) continue;
      final node = _nodes[s]!;
      if (node.kind == StateKind.compound) {
        final init = node.initial!;
        final initIdx = init.index;
        if (_defined[initIdx] == 0 || _parents[initIdx] != s) {
          throw StateError(
              'Initial state ${init.name} must be a direct child of ${node.id.name}.');
        }
        _initialChild[s] = initIdx;
      } else if (node.kind == StateKind.history) {
        final defTarget = node.defaultHistoryTarget!;
        final defIdx = defTarget.index;
        final parentIdx = _parents[s];
        if (_defined[defIdx] == 0 || _kinds[defIdx] == StateKind.history) {
          throw StateError(
              'History defaultTarget ${defTarget.name} must be a concrete state.');
        }
        if (node.historyKind == HistoryKind.shallow &&
            _parents[defIdx] != parentIdx) {
          throw StateError(
              'Shallow history ${node.id.name} defaultTarget ${defTarget.name} must be a direct sibling.');
        }
        if (node.historyKind == HistoryKind.deep &&
            !isStrictDescendant(defIdx, parentIdx)) {
          throw StateError(
              'Deep history ${node.id.name} defaultTarget ${defTarget.name} must be inside ${values[parentIdx].name}.');
        }
        _defaultHistoryTarget[s] = defIdx;
      }

      for (var tIdx = 0; tIdx < node.transitions.length; tIdx++) {
        final tr = node.transitions[tIdx];
        if (tr.target != null && _defined[tr.target!.index] == 0) {
          throw StateError(
              'Transition on ${node.id.name} targets undefined state ${tr.target!.name}.');
        }
        if (tr.isTimed) {
          _timedStates.add(s);
          _timedTransitions.add(tr);
          timedCursor++;
        }
      }
    }
    _timedOffsets[_nodeCount] = timedCursor;
  }

  final String id;
  final List<S> values;
  final StateDef<S, E, C> root;

  final int _nodeCount;
  final Uint8List _defined;
  final Int32List _parents;
  final Int32List _initialChild;
  final Int32List _defaultHistoryTarget;
  final List<StateKind> _kinds;
  final List<HistoryKind> _historyKinds;
  final List<StateDef<S, E, C>?> _nodes;
  final List<Int32List> _children;
  final Uint8List _isStrictDescendant;
  final Int32List _timedOffsets;
  final List<int> _timedStates;
  final List<TransitionDef<S, E, C>> _timedTransitions;
  late final Int32List _preOrder;
  late final Int32List _postOrder;

  int get totalTimedTransitions => _timedTransitions.length;

  bool isStrictDescendant(int nodeIdx, int ancestorIdx) =>
      ancestorIdx >= 0 &&
      _isStrictDescendant[nodeIdx * _nodeCount + ancestorIdx] != 0;

  /// Renders the complete declarative statechart hierarchy and transitions as text.
  String formatText() {
    final out = StringBuffer()..writeln('statechart $id {');
    void writeNode(StateDef<S, E, C> node, int depth) {
      final pad = '  ' * depth;
      final meta = switch (node.kind) {
        StateKind.atomic => 'atomic',
        StateKind.compound => 'compound initial=${node.initial!.name}',
        StateKind.parallel => 'parallel',
        StateKind.history =>
          'history ${node.historyKind.name} default=${node.defaultHistoryTarget!.name}',
      };
      final hooks = <String>[
        if (node.onEntry != null)
          'entry=${node.entryLabel ?? "onEntry"}',
        if (node.onExit != null) 'exit=${node.exitLabel ?? "onExit"}',
      ];
      final hookSuffix = hooks.isEmpty ? '' : ' (${hooks.join(", ")})';
      if (node.children.isEmpty && node.transitions.isEmpty) {
        out.writeln('$pad[$meta]$hookSuffix ${node.id.name}');
        return;
      }
      out.writeln('$pad[$meta]$hookSuffix ${node.id.name} {');
      for (final tr in node.transitions) {
        final guardStr = tr.guardLabel != null
            ? ' [${tr.guardLabel}]'
            : (tr._guard != null ? ' [guard]' : '');
        final targetStr = tr.target == null
            ? '(internal)'
            : (tr.internal
                ? '-> (internal) ${tr.target!.name}'
                : '-> ${tr.target!.name}');
        final actStr = tr.actionLabel != null
            ? ' / ${tr.actionLabel}'
            : (tr._action != null ? ' / action' : '');
        out.writeln('$pad  on ${tr.eventLabel}$guardStr $targetStr$actStr');
      }
      for (final child in node.children) {
        writeNode(child, depth + 1);
      }
      out.writeln('$pad}');
    }

    writeNode(root, 1);
    out.write('}');
    return out.toString();
  }
}

/// Pure-Dart Harel / SCXML statechart runtime.
///
/// - Preallocates LCA path buffers, orthogonal active tables, history tables,
///   FIFO event ring queue, and a 64-transition diagnostic ring buffer.
/// - Zero Flutter dependencies; exposes synchronous listeners and a broadcast [Stream].
final class StatechartMachine<S extends Enum, E extends Object,
    C extends Object> {
  StatechartMachine({
    required this.definition,
    required this.context,
    StatechartClock? clock,
    int eventQueueCapacity = 64,
    bool autoStart = true,
  })  : clock = clock ?? StopwatchClock(),
        _queueCapacity = math.max(8, eventQueueCapacity),
        _active = Uint8List(definition._nodeCount),
        _enteredAtMs = Int64List(definition._nodeCount)
          ..fillRange(0, definition._nodeCount, -1),
        _shallowHistory = Int32List(definition._nodeCount)
          ..fillRange(0, definition._nodeCount, -1),
        _hasDeepHistory = Uint8List(definition._nodeCount),
        _deepHistory =
            Uint8List(definition._nodeCount * definition._nodeCount),
        _deepScratch = Uint8List(definition._nodeCount),
        _entryChain = Int32List(definition._nodeCount),
        _stepLeaves = Int32List(definition._nodeCount),
        _handledAncestors = Uint8List(definition._nodeCount),
        _timedFired = Uint8List(definition.totalTimedTransitions),
        _eventQueue = List<E?>.filled(math.max(8, eventQueueCapacity), null) {
    if (autoStart) {
      start();
    }
  }

  static const int transitionLogCapacity = 64;
  static const int _maxMacrosteps = 256;

  final StatechartDefinition<S, E, C> definition;
  final C context;
  final StatechartClock clock;

  final int _queueCapacity;
  final Uint8List _active;
  final Int64List _enteredAtMs;
  final Int32List _shallowHistory;
  final Uint8List _hasDeepHistory;
  final Uint8List _deepHistory;
  final Uint8List _deepScratch;
  final Int32List _entryChain;
  final Int32List _stepLeaves;
  final Uint8List _handledAncestors;
  final Uint8List _timedFired;

  // Preallocated FIFO ring buffer for run-to-completion event processing.
  final List<E?> _eventQueue;
  int _queueHead = 0;
  int _queueTail = 0;
  int _queueSize = 0;
  bool _processing = false;
  bool _started = false;
  bool _disposed = false;
  int _activeClockOverrideMs = -1;

  // Preallocated 64-entry ring buffer of recent transitions for diagnostics.
  final Int32List _logSeq = Int32List(transitionLogCapacity);
  final Int64List _logTimeMs = Int64List(transitionLogCapacity);
  final Int32List _logSource = Int32List(transitionLogCapacity);
  final Int32List _logTarget = Int32List(transitionLogCapacity);
  final Int32List _logLca = Int32List(transitionLogCapacity);
  final List<String> _logTrigger =
      List<String>.filled(transitionLogCapacity, '');
  int _totalTransitions = 0;

  final List<void Function()> _listeners = <void Function()>[];
  StreamController<StatechartChange<S, E>>? _streamController;

  bool get isStarted => _started;
  int get totalTransitions => _totalTransitions;
  int get recordedTransitionCount =>
      math.min(_totalTransitions, transitionLogCapacity);

  int get _nowMs =>
      _activeClockOverrideMs >= 0 ? _activeClockOverrideMs : clock.nowMs;

  /// Broadcast stream of state/context updates (allocated lazily when watched).
  Stream<StatechartChange<S, E>> get changes =>
      (_streamController ??=
              StreamController<StatechartChange<S, E>>.broadcast())
          .stream;

  void addListener(void Function() listener) {
    if (!_disposed) {
      _listeners.add(listener);
    }
  }

  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  void dispose() {
    _disposed = true;
    _listeners.clear();
    final controller = _streamController;
    _streamController = null;
    if (controller != null) {
      unawaited(controller.close());
    }
  }

  /// Starts the statechart at its root configuration if not already started.
  void start() {
    if (_started) return;
    _started = true;
    final now = _nowMs;
    _processing = true;
    try {
      final rootIdx = definition.root.id.index;
      _enterSingleNode(rootIdx, now);
      _expandDownward(rootIdx, now);
      _drainEventQueue();
    } finally {
      _processing = false;
    }
  }

  /// O(1) zero-allocation membership test (covers ancestors and parallel regions).
  bool isIn(S state) => _active[state.index] != 0;

  /// Elapsed milliseconds spent continuously in [state], or 0 if inactive.
  int elapsedInMs(S state) {
    final idx = state.index;
    if (_active[idx] == 0) return 0;
    final entered = _enteredAtMs[idx];
    return entered < 0 ? 0 : math.max(0, clock.nowMs - entered);
  }

  /// Returns all currently active states in document pre-order.
  List<S> activeConfiguration({bool leavesOnly = false}) {
    final result = <S>[];
    final pre = definition._preOrder;
    for (var i = 0; i < pre.length; i++) {
      final idx = pre[i];
      if (_active[idx] == 0) continue;
      if (leavesOnly && definition._kinds[idx] != StateKind.atomic) continue;
      result.add(definition.values[idx]);
    }
    return result;
  }

  /// Checks whether [event] would match at least one enabled transition right now
  /// without mutating machine state or executing actions.
  bool canHandle(E event) {
    if (!_started) return false;
    final pre = definition._preOrder;
    for (var i = 0; i < pre.length; i++) {
      final leaf = pre[i];
      if (_active[leaf] == 0 || definition._kinds[leaf] != StateKind.atomic) {
        continue;
      }
      var cursor = leaf;
      while (cursor >= 0) {
        final transitions = definition._nodes[cursor]!.transitions;
        for (var tIdx = 0; tIdx < transitions.length; tIdx++) {
          final tr = transitions[tIdx];
          if (tr.matchesEvent(event) && tr.evaluateGuard(context, event)) {
            return true;
          }
        }
        cursor = definition._parents[cursor];
      }
    }
    return false;
  }

  /// Enqueues [event] and processes queued events one by one (run-to-completion).
  /// Returns `true` when called at top level and at least one transition fired.
  bool send(E event) {
    if (_disposed) return false;
    if (!_started) {
      start();
    }
    _enqueue(event);
    if (_processing) {
      // Re-entrant send inside entry/exit/transition action: queued for next step.
      return true;
    }
    _processing = true;
    var anyHandled = false;
    try {
      anyHandled = _drainEventQueue();
    } finally {
      _processing = false;
    }
    return anyHandled;
  }

  /// Evaluates delayed `after(Xms)` transitions up to current `clock.nowMs`,
  /// firing expired timers in exact chronological deadline order.
  int pumpTimers() {
    if (_disposed) return 0;
    if (!_started) {
      start();
    }
    if (_processing) return 0;

    final targetNowMs = clock.nowMs;
    var firedCount = 0;
    _processing = true;
    try {
      for (var guardStep = 0; guardStep < _maxMacrosteps; guardStep++) {
        var bestTimedIdx = -1;
        var bestDeadlineMs = 0x7fffffffffffffff;

        final totalTimed = definition._timedTransitions.length;
        for (var i = 0; i < totalTimed; i++) {
          if (_timedFired[i] != 0) continue;
          final stateIdx = definition._timedStates[i];
          if (_active[stateIdx] == 0) continue;
          final enteredMs = _enteredAtMs[stateIdx];
          if (enteredMs < 0) continue;
          final tr = definition._timedTransitions[i];
          final deadlineMs = enteredMs + tr.delayMs;
          if (deadlineMs <= targetNowMs && deadlineMs < bestDeadlineMs) {
            if (tr.evaluateGuard(context, null)) {
              bestDeadlineMs = deadlineMs;
              bestTimedIdx = i;
            }
          }
        }

        if (bestTimedIdx < 0) {
          break;
        }

        _timedFired[bestTimedIdx] = 1;
        final sourceIdx = definition._timedStates[bestTimedIdx];
        final tr = definition._timedTransitions[bestTimedIdx];
        _activeClockOverrideMs = bestDeadlineMs;
        _executeTransition(sourceIdx, tr, null, bestDeadlineMs);
        firedCount++;
        _notifyChange(tr.eventLabel, null, bestDeadlineMs);
        _drainEventQueue();
        _activeClockOverrideMs = -1;
      }
    } finally {
      _activeClockOverrideMs = -1;
      _processing = false;
    }
    return firedCount;
  }

  /// Convenience helper for deterministic tests using [ManualClock].
  int advanceByMs(int deltaMs) {
    final c = clock;
    if (c is! ManualClock) {
      throw StateError(
          'advanceByMs requires a ManualClock; call pumpTimers() with external clocks.');
    }
    c.advanceMs(deltaMs);
    return pumpTimers();
  }

  /// Returns up to the last 64 transitions in chronological order.
  List<TransitionRecord<S>> recentTransitions() {
    final count = recordedTransitionCount;
    final startSeq = _totalTransitions - count;
    return List<TransitionRecord<S>>.generate(count, (offset) {
      final slot = (startSeq + offset) & (transitionLogCapacity - 1);
      final lcaIdx = _logLca[slot];
      return TransitionRecord<S>(
        sequence: _logSeq[slot],
        timestampMs: _logTimeMs[slot],
        trigger: _logTrigger[slot],
        source: definition.values[_logSource[slot]],
        target: definition.values[_logTarget[slot]],
        lca: lcaIdx >= 0 ? definition.values[lcaIdx] : null,
      );
    });
  }

  String formatDefinition() => definition.formatText();

  String formatRecentTransitions() {
    final items = recentTransitions();
    if (items.isEmpty) {
      return '${definition.id}: 0 transitions';
    }
    final buf = StringBuffer()
      ..writeln(
          '${definition.id}: showing ${items.length} of $_totalTransitions transitions');
    for (final rec in items) {
      buf.writeln('  $rec');
    }
    return buf.toString().trimRight();
  }

  void _enqueue(E event) {
    if (_queueSize >= _queueCapacity) {
      throw StateError(
          'Statechart ${definition.id} event queue overflow (capacity $_queueCapacity).');
    }
    _eventQueue[_queueTail] = event;
    _queueTail = (_queueTail + 1) % _queueCapacity;
    _queueSize++;
  }

  E _dequeue() {
    final ev = _eventQueue[_queueHead] as E;
    _eventQueue[_queueHead] = null;
    _queueHead = (_queueHead + 1) % _queueCapacity;
    _queueSize--;
    return ev;
  }

  bool _drainEventQueue() {
    var anyHandled = false;
    var steps = 0;
    while (_queueSize > 0) {
      if (++steps > _maxMacrosteps) {
        throw StateError(
            'Statechart ${definition.id} exceeded $_maxMacrosteps internal steps.');
      }
      final ev = _dequeue();
      if (_processSingleEvent(ev)) {
        anyHandled = true;
      }
    }
    return anyHandled;
  }

  bool _processSingleEvent(E event) {
    final pre = definition._preOrder;
    var leafCount = 0;
    for (var i = 0; i < pre.length; i++) {
      final idx = pre[i];
      if (_active[idx] != 0 && definition._kinds[idx] == StateKind.atomic) {
        _stepLeaves[leafCount++] = idx;
      }
    }
    _handledAncestors.fillRange(0, _handledAncestors.length, 0);

    var matchedAny = false;
    var lastTrigger = '';
    final now = _nowMs;

    for (var i = 0; i < leafCount; i++) {
      final leaf = _stepLeaves[i];
      if (_active[leaf] == 0) {
        // Already exited by an orthogonal sibling transition in this step.
        continue;
      }
      var cursor = leaf;
      while (cursor >= 0) {
        final transitions = definition._nodes[cursor]!.transitions;
        TransitionDef<S, E, C>? chosen;
        for (var tIdx = 0; tIdx < transitions.length; tIdx++) {
          final tr = transitions[tIdx];
          if (tr.matchesEvent(event) && tr.evaluateGuard(context, event)) {
            chosen = tr;
            break;
          }
        }
        if (chosen != null) {
          if (_handledAncestors[cursor] == 0) {
            _handledAncestors[cursor] = 1;
            _executeTransition(cursor, chosen, event, now);
            matchedAny = true;
            lastTrigger = chosen.eventLabel;
          }
          break;
        }
        cursor = definition._parents[cursor];
      }
    }

    if (matchedAny) {
      _notifyChange(lastTrigger, event, now);
    }
    return matchedAny;
  }

  void _executeTransition(
    int sourceIdx,
    TransitionDef<S, E, C> tr,
    E? event,
    int nowMs,
  ) {
    // Targetless internal transition: runs action in place without exit/entry.
    if (tr.target == null) {
      tr.executeAction(context, event);
      _recordTransition(
        nowMs: nowMs,
        trigger: tr.eventLabel,
        sourceIdx: sourceIdx,
        targetIdx: sourceIdx,
        lcaIdx: -1,
      );
      return;
    }

    final targetIdx = tr.target!.index;
    final lcaIdx = _computeLcca(sourceIdx, targetIdx, tr.internal);

    // 1. Snapshot shallow & deep history for every active compound being exited.
    final n = definition._nodeCount;
    final pre = definition._preOrder;
    for (var i = 0; i < pre.length; i++) {
      final c = pre[i];
      if (_active[c] == 0 || definition._kinds[c] != StateKind.compound) {
        continue;
      }
      if (lcaIdx >= 0 && !definition.isStrictDescendant(c, lcaIdx)) {
        continue;
      }
      final kids = definition._children[c];
      for (var k = 0; k < kids.length; k++) {
        final ch = kids[k];
        if (_active[ch] != 0 && definition._kinds[ch] != StateKind.history) {
          _shallowHistory[c] = ch;
          break;
        }
      }
      final rowOffset = c * n;
      _deepHistory.fillRange(rowOffset, rowOffset + n, 0);
      for (var j = 0; j < pre.length; j++) {
        final d = pre[j];
        if (_active[d] != 0 &&
            definition._kinds[d] == StateKind.atomic &&
            definition.isStrictDescendant(d, c)) {
          _deepHistory[rowOffset + d] = 1;
        }
      }
      _hasDeepHistory[c] = 1;
    }

    // 2. Exit active states below LCA in bottom-up (post-order: leaves before parents).
    final post = definition._postOrder;
    for (var i = 0; i < post.length; i++) {
      final u = post[i];
      if (_active[u] == 0) continue;
      if (lcaIdx >= 0 && !definition.isStrictDescendant(u, lcaIdx)) continue;
      _exitSingleNode(u);
    }

    // 3. Run transition action between exits and entries.
    tr.executeAction(context, event);

    // 4. Enter target path (and resolve history / parallel sibling regions).
    if (definition._kinds[targetIdx] == StateKind.history) {
      _enterHistoryTarget(lcaIdx, targetIdx, nowMs);
    } else {
      _enterConcreteTarget(lcaIdx, targetIdx, nowMs);
    }

    _recordTransition(
      nowMs: nowMs,
      trigger: tr.eventLabel,
      sourceIdx: sourceIdx,
      targetIdx: targetIdx,
      lcaIdx: lcaIdx,
    );
  }

  int _computeLcca(int sourceIdx, int targetIdx, bool isInternal) {
    if (isInternal &&
        sourceIdx != targetIdx &&
        definition.isStrictDescendant(targetIdx, sourceIdx)) {
      return sourceIdx;
    }
    var anc = definition._parents[sourceIdx];
    while (anc >= 0) {
      if (definition.isStrictDescendant(targetIdx, anc)) {
        return anc;
      }
      anc = definition._parents[anc];
    }
    return -1;
  }

  void _enterConcreteTarget(int lcaIdx, int targetIdx, int nowMs) {
    var cursor = targetIdx;
    var count = 0;
    while (cursor != lcaIdx && cursor >= 0) {
      _entryChain[count++] = cursor;
      cursor = definition._parents[cursor];
    }
    if (count > 0) {
      _enterChainAt(count - 1, nowMs);
    }
  }

  void _enterChainAt(int chainPos, int nowMs) {
    final u = _entryChain[chainPos];
    _enterSingleNode(u, nowMs);
    if (chainPos == 0) {
      _expandDownward(u, nowMs);
      return;
    }
    final nextOnPath = _entryChain[chainPos - 1];
    if (definition._kinds[u] == StateKind.parallel) {
      final regions = definition._children[u];
      for (var i = 0; i < regions.length; i++) {
        final r = regions[i];
        if (r == nextOnPath) {
          _enterChainAt(chainPos - 1, nowMs);
        } else {
          _enterSingleNode(r, nowMs);
          _expandDownward(r, nowMs);
        }
      }
    } else {
      _enterChainAt(chainPos - 1, nowMs);
    }
  }

  void _enterHistoryTarget(int lcaIdx, int historyIdx, int nowMs) {
    final parentCompound = definition._parents[historyIdx];
    if (parentCompound != lcaIdx) {
      var cursor = parentCompound;
      var count = 0;
      while (cursor != lcaIdx && cursor >= 0) {
        _entryChain[count++] = cursor;
        cursor = definition._parents[cursor];
      }
      for (var pos = count - 1; pos >= 0; pos--) {
        final u = _entryChain[pos];
        _enterSingleNode(u, nowMs);
        if (pos > 0 && definition._kinds[u] == StateKind.parallel) {
          final nextOnPath = _entryChain[pos - 1];
          final regions = definition._children[u];
          for (var i = 0; i < regions.length; i++) {
            final r = regions[i];
            if (r != nextOnPath) {
              _enterSingleNode(r, nowMs);
              _expandDownward(r, nowMs);
            }
          }
        }
      }
    }

    final hKind = definition._historyKinds[historyIdx];
    final fallbackIdx = definition._defaultHistoryTarget[historyIdx];
    if (hKind == HistoryKind.shallow) {
      final restored = _shallowHistory[parentCompound] >= 0
          ? _shallowHistory[parentCompound]
          : fallbackIdx;
      _enterSingleNode(restored, nowMs);
      _expandDownward(restored, nowMs);
      return;
    }

    // Deep history restoration.
    if (_hasDeepHistory[parentCompound] == 0) {
      _enterConcreteTarget(parentCompound, fallbackIdx, nowMs);
      return;
    }
    final n = definition._nodeCount;
    final rowOffset = parentCompound * n;
    _deepScratch.fillRange(0, n, 0);
    final pre = definition._preOrder;
    for (var i = 0; i < pre.length; i++) {
      final leaf = pre[i];
      if (_deepHistory[rowOffset + leaf] == 0) continue;
      var cursor = leaf;
      while (cursor != parentCompound && cursor >= 0) {
        _deepScratch[cursor] = 1;
        cursor = definition._parents[cursor];
      }
    }
    for (var i = 0; i < pre.length; i++) {
      final u = pre[i];
      if (_deepScratch[u] != 0) {
        _enterSingleNode(u, nowMs);
      }
    }
  }

  void _expandDownward(int stateIdx, int nowMs) {
    final kind = definition._kinds[stateIdx];
    if (kind == StateKind.compound) {
      final initIdx = definition._initialChild[stateIdx];
      if (definition._kinds[initIdx] == StateKind.history) {
        _enterHistoryTarget(stateIdx, initIdx, nowMs);
      } else {
        _enterSingleNode(initIdx, nowMs);
        _expandDownward(initIdx, nowMs);
      }
    } else if (kind == StateKind.parallel) {
      final regions = definition._children[stateIdx];
      for (var i = 0; i < regions.length; i++) {
        final r = regions[i];
        _enterSingleNode(r, nowMs);
        _expandDownward(r, nowMs);
      }
    }
  }

  void _enterSingleNode(int idx, int nowMs) {
    _active[idx] = 1;
    _enteredAtMs[idx] = nowMs;
    final startTimed = definition._timedOffsets[idx];
    final endTimed = definition._timedOffsets[idx + 1];
    for (var t = startTimed; t < endTimed; t++) {
      _timedFired[t] = 0;
    }
    definition._nodes[idx]!.onEntry?.call(context);
  }

  void _exitSingleNode(int idx) {
    _active[idx] = 0;
    _enteredAtMs[idx] = -1;
    final startTimed = definition._timedOffsets[idx];
    final endTimed = definition._timedOffsets[idx + 1];
    for (var t = startTimed; t < endTimed; t++) {
      _timedFired[t] = 0;
    }
    definition._nodes[idx]!.onExit?.call(context);
  }

  void _recordTransition({
    required int nowMs,
    required String trigger,
    required int sourceIdx,
    required int targetIdx,
    required int lcaIdx,
  }) {
    final slot = _totalTransitions & (transitionLogCapacity - 1);
    _totalTransitions++;
    _logSeq[slot] = _totalTransitions;
    _logTimeMs[slot] = nowMs;
    _logSource[slot] = sourceIdx;
    _logTarget[slot] = targetIdx;
    _logLca[slot] = lcaIdx;
    _logTrigger[slot] = trigger;
  }

  void _notifyChange(String trigger, E? event, int nowMs) {
    if (_disposed) return;
    for (var i = 0; i < _listeners.length; i++) {
      _listeners[i]();
    }
    final controller = _streamController;
    if (controller != null && controller.hasListener) {
      controller.add(
        StatechartChange<S, E>(
          sequence: _totalTransitions,
          timestampMs: nowMs,
          trigger: trigger,
          event: event,
          activeStates: activeConfiguration(),
        ),
      );
    }
  }
}
