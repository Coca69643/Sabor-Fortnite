import 'dart:io';

import 'package:flutter/material.dart' hide Action;
import 'package:flutter_test/flutter_test.dart';
import 'package:sabor_royale/core/app.dart';
import 'package:sabor_royale/core/navigation_fsm.dart';
import 'package:sabor_royale/core/profile/cosmetics.dart';
import 'package:sabor_royale/core/profile/player_profile.dart';
import 'package:sabor_royale/game/fsm/actor_hfsm.dart';
import 'package:sabor_royale/game/fsm/player_fsm.dart';
import 'package:sabor_royale/statechart/statechart.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ---------------------------------------------------------------------------
// Auxiliary statechart fixtures for pure-Dart Harel / SCXML engine tests
// ---------------------------------------------------------------------------

enum _TestState {
  root,
  standby,
  active,
  modeRegion,
  modeHistory,
  modeAlpha,
  modeBeta,
  modeBetaSub1,
  modeBetaSub2,
  modeDeepHistory,
  alertRegion,
  alertQuiet,
  alertCooldown,
  shutdown,
}

sealed class _TestEvent {
  const _TestEvent();
}

final class _PowerOn extends _TestEvent {
  const _PowerOn();
}

final class _SwitchBeta extends _TestEvent {
  const _SwitchBeta();
}

final class _AdvanceSub extends _TestEvent {
  const _AdvanceSub();
}

final class _TriggerAlert extends _TestEvent {
  const _TriggerAlert();
}

final class _Suspend extends _TestEvent {
  const _Suspend();
}

final class _ResumeShallow extends _TestEvent {
  const _ResumeShallow();
}

final class _ResumeDeep extends _TestEvent {
  const _ResumeDeep();
}

final class _ChainTrigger extends _TestEvent {
  const _ChainTrigger();
}

final class _ChainedFollowUp extends _TestEvent {
  const _ChainedFollowUp();
}

final class _InternalPing extends _TestEvent {
  const _InternalPing(this.delta);
  final int delta;
}

final class _PowerOff extends _TestEvent {
  const _PowerOff();
}

final class _TestContext {
  final List<String> trace = <String>[];
  bool allowBeta = true;
  int pings = 0;
  StatechartMachine<_TestState, _TestEvent, _TestContext>? machine;
}

// ---------------------------------------------------------------------------
// Declarative mirror of PlayerFsm + ActorHfsm (parallel motion/action + 160ms
// landing dwell timer + priority guards + terminal eliminated state)
// ---------------------------------------------------------------------------

enum _PlayerChartState {
  root,
  aliveParallel,
  summaryRegion,
  pIdle,
  pGliding,
  pRunning,
  pSprinting,
  pJumping,
  pFalling,
  pAiming,
  pShooting,
  pBuilding,
  pReloading,
  motionRegion,
  mSkydiving,
  mGliding,
  mJump,
  mFall,
  mLanding,
  mIdle,
  mWalk,
  mRun,
  mSprint,
  actionRegion,
  aDisabled,
  aHealing,
  aReloading,
  aBuilding,
  aHarvesting,
  aFiring,
  aAiming,
  aReady,
  eliminated,
}

final class _PlayerStepEvent {
  const _PlayerStepEvent({
    required this.alive,
    required this.grounded,
    required this.verticalSpeed,
    required this.speed,
    this.gliding = false,
    this.skydiving = false,
    this.harvesting = false,
    this.healing = false,
    this.aiming = false,
    this.shooting = false,
    this.building = false,
    this.reloading = false,
  });

  final bool alive;
  final bool grounded;
  final double verticalSpeed;
  final double speed;
  final bool gliding;
  final bool skydiving;
  final bool harvesting;
  final bool healing;
  final bool aiming;
  final bool shooting;
  final bool building;
  final bool reloading;
}

final class _PlayerChartContext {
  bool wasAirborne = false;
  double lastGroundSpeed = 0;

  PlayerState mapPlayerState(
      StatechartMachine<_PlayerChartState, _PlayerStepEvent, _PlayerChartContext>
          m) {
    if (m.isIn(_PlayerChartState.eliminated)) return PlayerState.eliminated;
    if (m.isIn(_PlayerChartState.pGliding)) return PlayerState.gliding;
    if (m.isIn(_PlayerChartState.pJumping)) return PlayerState.jumping;
    if (m.isIn(_PlayerChartState.pFalling)) return PlayerState.falling;
    if (m.isIn(_PlayerChartState.pReloading)) return PlayerState.reloading;
    if (m.isIn(_PlayerChartState.pBuilding)) return PlayerState.building;
    if (m.isIn(_PlayerChartState.pShooting)) return PlayerState.shooting;
    if (m.isIn(_PlayerChartState.pAiming)) return PlayerState.aiming;
    if (m.isIn(_PlayerChartState.pSprinting)) return PlayerState.sprinting;
    if (m.isIn(_PlayerChartState.pRunning)) return PlayerState.running;
    return PlayerState.idle;
  }

  Motion mapMotion(
      StatechartMachine<_PlayerChartState, _PlayerStepEvent, _PlayerChartContext>
          m) {
    if (m.isIn(_PlayerChartState.eliminated)) return Motion.eliminated;
    if (m.isIn(_PlayerChartState.mSkydiving)) return Motion.skydiving;
    if (m.isIn(_PlayerChartState.mGliding)) return Motion.gliding;
    if (m.isIn(_PlayerChartState.mJump)) return Motion.jump;
    if (m.isIn(_PlayerChartState.mFall)) return Motion.fall;
    if (m.isIn(_PlayerChartState.mLanding)) return Motion.landing;
    if (m.isIn(_PlayerChartState.mSprint)) return Motion.sprint;
    if (m.isIn(_PlayerChartState.mRun)) return Motion.run;
    if (m.isIn(_PlayerChartState.mWalk)) return Motion.walk;
    return Motion.idle;
  }

  Action mapAction(
      StatechartMachine<_PlayerChartState, _PlayerStepEvent, _PlayerChartContext>
          m) {
    if (m.isIn(_PlayerChartState.eliminated) ||
        m.isIn(_PlayerChartState.aDisabled)) {
      return Action.disabled;
    }
    if (m.isIn(_PlayerChartState.aHealing)) return Action.healing;
    if (m.isIn(_PlayerChartState.aReloading)) return Action.reloading;
    if (m.isIn(_PlayerChartState.aBuilding)) return Action.building;
    if (m.isIn(_PlayerChartState.aHarvesting)) return Action.harvesting;
    if (m.isIn(_PlayerChartState.aFiring)) return Action.firing;
    if (m.isIn(_PlayerChartState.aAiming)) return Action.aiming;
    return Action.ready;
  }
}

StatechartDefinition<_PlayerChartState, _PlayerStepEvent, _PlayerChartContext>
    _buildPlayerMirrorDefinition() {
  TransitionDef<_PlayerChartState, _PlayerStepEvent, _PlayerChartContext>
      summaryRule(
    String label,
    _PlayerChartState target,
    bool Function(_PlayerChartContext, _PlayerStepEvent) guard,
  ) =>
          TransitionDef.onType<_PlayerStepEvent, _PlayerChartState,
              _PlayerStepEvent, _PlayerChartContext>(
            eventLabel: 'Step->$label',
            target: target,
            internal: true,
            guardLabel: label,
            guard: (ctx, ev) => ev.alive && guard(ctx, ev),
          );

  TransitionDef<_PlayerChartState, _PlayerStepEvent, _PlayerChartContext>
      motionRule(
    String label,
    _PlayerChartState target,
    bool Function(_PlayerChartContext, _PlayerStepEvent) guard, {
    required bool airborneAfter,
  }) =>
          TransitionDef.onType<_PlayerStepEvent, _PlayerChartState,
              _PlayerStepEvent, _PlayerChartContext>(
            eventLabel: 'Motion->$label',
            target: target,
            internal: true,
            guardLabel: label,
            guard: (ctx, ev) => ev.alive && guard(ctx, ev),
            action: (ctx, ev) {
              ctx.wasAirborne = airborneAfter;
              ctx.lastGroundSpeed = ev.speed;
            },
          );

  TransitionDef<_PlayerChartState, _PlayerStepEvent, _PlayerChartContext>
      actionRule(
    String label,
    _PlayerChartState target,
    bool Function(_PlayerChartContext, _PlayerStepEvent) guard,
  ) =>
          TransitionDef.onType<_PlayerStepEvent, _PlayerChartState,
              _PlayerStepEvent, _PlayerChartContext>(
            eventLabel: 'Action->$label',
            target: target,
            internal: true,
            guardLabel: label,
            guard: (ctx, ev) => ev.alive && guard(ctx, ev),
          );

  return StatechartDefinition<
      _PlayerChartState,
      _PlayerStepEvent,
      _PlayerChartContext>(
    id: 'PlayerFsmMirror',
    values: _PlayerChartState.values,
    root: StateDef.compound(
      _PlayerChartState.root,
      initial: _PlayerChartState.aliveParallel,
      children: [
        StateDef.parallel(
          _PlayerChartState.aliveParallel,
          transitions: [
            TransitionDef.onType<_PlayerStepEvent, _PlayerChartState,
                _PlayerStepEvent, _PlayerChartContext>(
              eventLabel: 'Eliminate',
              target: _PlayerChartState.eliminated,
              guardLabel: '!alive',
              guard: (_, ev) => !ev.alive,
            ),
          ],
          regions: [
            StateDef.compound(
              _PlayerChartState.summaryRegion,
              initial: _PlayerChartState.pIdle,
              transitions: [
                summaryRule('gliding', _PlayerChartState.pGliding,
                    (_, ev) => ev.gliding),
                summaryRule('jumping', _PlayerChartState.pJumping,
                    (_, ev) => !ev.grounded && ev.verticalSpeed > 0),
                summaryRule('falling', _PlayerChartState.pFalling,
                    (_, ev) => !ev.grounded && ev.verticalSpeed <= 0),
                summaryRule('reloading', _PlayerChartState.pReloading,
                    (_, ev) => ev.reloading),
                summaryRule('building', _PlayerChartState.pBuilding,
                    (_, ev) => ev.building),
                summaryRule('shooting', _PlayerChartState.pShooting,
                    (_, ev) => ev.shooting),
                summaryRule(
                    'aiming', _PlayerChartState.pAiming, (_, ev) => ev.aiming),
                summaryRule('sprinting', _PlayerChartState.pSprinting,
                    (_, ev) => ev.speed > 7.6),
                summaryRule('running', _PlayerChartState.pRunning,
                    (_, ev) => ev.speed > 0.1),
                summaryRule(
                    'idle', _PlayerChartState.pIdle, (_, __) => true),
              ],
              children: const [
                StateDef.atomic(_PlayerChartState.pIdle),
                StateDef.atomic(_PlayerChartState.pGliding),
                StateDef.atomic(_PlayerChartState.pRunning),
                StateDef.atomic(_PlayerChartState.pSprinting),
                StateDef.atomic(_PlayerChartState.pJumping),
                StateDef.atomic(_PlayerChartState.pFalling),
                StateDef.atomic(_PlayerChartState.pAiming),
                StateDef.atomic(_PlayerChartState.pShooting),
                StateDef.atomic(_PlayerChartState.pBuilding),
                StateDef.atomic(_PlayerChartState.pReloading),
              ],
            ),
            StateDef.compound(
              _PlayerChartState.motionRegion,
              initial: _PlayerChartState.mIdle,
              transitions: [
                motionRule('skydiving', _PlayerChartState.mSkydiving,
                    (_, ev) => ev.skydiving,
                    airborneAfter: true),
                motionRule('gliding', _PlayerChartState.mGliding,
                    (_, ev) => ev.gliding,
                    airborneAfter: true),
                motionRule('jump', _PlayerChartState.mJump,
                    (_, ev) => !ev.grounded && ev.verticalSpeed > 0,
                    airborneAfter: true),
                motionRule('fall', _PlayerChartState.mFall,
                    (_, ev) => !ev.grounded && ev.verticalSpeed <= 0,
                    airborneAfter: true),
                motionRule('landing', _PlayerChartState.mLanding,
                    (ctx, ev) => ev.grounded && !ev.gliding && ctx.wasAirborne,
                    airborneAfter: false),
                motionRule('sprint', _PlayerChartState.mSprint,
                    (_, ev) => ev.speed > 9.0,
                    airborneAfter: false),
                motionRule(
                    'run', _PlayerChartState.mRun, (_, ev) => ev.speed > 4.8,
                    airborneAfter: false),
                motionRule(
                    'walk', _PlayerChartState.mWalk, (_, ev) => ev.speed > 0.12,
                    airborneAfter: false),
                motionRule('idle', _PlayerChartState.mIdle, (_, __) => true,
                    airborneAfter: false),
              ],
              children: [
                const StateDef.atomic(_PlayerChartState.mSkydiving),
                const StateDef.atomic(_PlayerChartState.mGliding),
                const StateDef.atomic(_PlayerChartState.mJump),
                const StateDef.atomic(_PlayerChartState.mFall),
                StateDef.atomic(
                  _PlayerChartState.mLanding,
                  transitions: [
                    // Keep dwelling in mLanding while < 160ms on ground.
                    TransitionDef.onType<_PlayerStepEvent, _PlayerChartState,
                        _PlayerStepEvent, _PlayerChartContext>(
                      eventLabel: 'StayLanding',
                      guardLabel: 'grounded && !gliding && !skydiving',
                      guard: (_, ev) =>
                          ev.alive &&
                          ev.grounded &&
                          !ev.gliding &&
                          !ev.skydiving,
                      action: (ctx, ev) {
                        ctx.wasAirborne = false;
                        ctx.lastGroundSpeed = ev.speed;
                      },
                    ),
                    // Dwell completes after 160ms on the injected clock.
                    TransitionDef.after(
                      delayMs: 160,
                      target: _PlayerChartState.mSprint,
                      guardLabel: 'speed>9',
                      guard: (ctx) => ctx.lastGroundSpeed > 9.0,
                    ),
                    TransitionDef.after(
                      delayMs: 160,
                      target: _PlayerChartState.mRun,
                      guardLabel: 'speed>4.8',
                      guard: (ctx) => ctx.lastGroundSpeed > 4.8,
                    ),
                    TransitionDef.after(
                      delayMs: 160,
                      target: _PlayerChartState.mWalk,
                      guardLabel: 'speed>0.12',
                      guard: (ctx) => ctx.lastGroundSpeed > 0.12,
                    ),
                    TransitionDef.after(
                      delayMs: 160,
                      target: _PlayerChartState.mIdle,
                    ),
                  ],
                ),
                const StateDef.atomic(_PlayerChartState.mIdle),
                const StateDef.atomic(_PlayerChartState.mWalk),
                const StateDef.atomic(_PlayerChartState.mRun),
                const StateDef.atomic(_PlayerChartState.mSprint),
              ],
            ),
            StateDef.compound(
              _PlayerChartState.actionRegion,
              initial: _PlayerChartState.aReady,
              transitions: [
                actionRule('disabled', _PlayerChartState.aDisabled,
                    (_, ev) => ev.gliding || ev.skydiving),
                actionRule('healing', _PlayerChartState.aHealing,
                    (_, ev) => ev.healing),
                actionRule('reloading', _PlayerChartState.aReloading,
                    (_, ev) => ev.reloading),
                actionRule('building', _PlayerChartState.aBuilding,
                    (_, ev) => ev.building),
                actionRule('harvesting', _PlayerChartState.aHarvesting,
                    (_, ev) => ev.harvesting),
                actionRule('firing', _PlayerChartState.aFiring,
                    (_, ev) => ev.shooting),
                actionRule(
                    'aiming', _PlayerChartState.aAiming, (_, ev) => ev.aiming),
                actionRule(
                    'ready', _PlayerChartState.aReady, (_, __) => true),
              ],
              children: const [
                StateDef.atomic(_PlayerChartState.aDisabled),
                StateDef.atomic(_PlayerChartState.aHealing),
                StateDef.atomic(_PlayerChartState.aReloading),
                StateDef.atomic(_PlayerChartState.aBuilding),
                StateDef.atomic(_PlayerChartState.aHarvesting),
                StateDef.atomic(_PlayerChartState.aFiring),
                StateDef.atomic(_PlayerChartState.aAiming),
                StateDef.atomic(_PlayerChartState.aReady),
              ],
            ),
          ],
        ),
        // Terminal state: owns zero outgoing transitions.
        const StateDef.atomic(_PlayerChartState.eliminated),
      ],
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
      'lib/statechart is pure Dart (no Flutter/dart:ui/DateTime.now) and app.dart holds no loose nav state',
      () {
    final engineDir = Directory('lib/statechart');
    expect(engineDir.existsSync(), isTrue);
    final dartFiles = engineDir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    expect(dartFiles, isNotEmpty);

    for (final file in dartFiles) {
      final src = file.readAsStringSync();
      expect(src.contains('package:flutter'), isFalse,
          reason: '${file.path} must not import Flutter');
      expect(src.contains('dart:ui'), isFalse,
          reason: '${file.path} must not import dart:ui');
      expect(src.contains('DateTime.now'), isFalse,
          reason: '${file.path} must use injected StatechartClock only');
    }

    final appSrc = File('lib/core/app.dart').readAsStringSync();
    for (final looseField in [
      'int _category',
      'CosmeticItem? _preview',
      'FieldReward? _rewardPreview',
      'String _notice',
    ]) {
      expect(appSrc.contains(looseField), isFalse,
          reason: 'app.dart must not retain loose field "$looseField"');
    }

    final gameScreenSrc = File('lib/game/ui/game_screen.dart').readAsStringSync();
    for (final looseMatchField in [
      'bool _gpuReady',
      'bool _rewarded',
      'MatchReward? _reward',
    ]) {
      expect(gameScreenSrc.contains(looseMatchField), isFalse,
          reason:
              'game_screen.dart must delegate "$looseMatchField" to the UI statechart');
    }
  });

  test(
      'Harel/SCXML engine: hierarchy, LCA hooks, parallel regions, shallow/deep history, timers, FIFO queue, Stream and 64-ring log',
      () async {
    final def = StatechartDefinition<_TestState, _TestEvent, _TestContext>(
      id: 'EngineVerification',
      values: _TestState.values,
      root: StateDef.compound(
        _TestState.root,
        initial: _TestState.standby,
        onEntry: (c) => c.trace.add('enter:root'),
        children: [
          StateDef.atomic(
            _TestState.standby,
            onEntry: (c) => c.trace.add('enter:standby'),
            onExit: (c) => c.trace.add('exit:standby'),
            transitions: [
              TransitionDef.onType<_PowerOn, _TestState, _TestEvent,
                  _TestContext>(
                eventLabel: 'PowerOn',
                target: _TestState.active,
                actionLabel: 'boot',
                action: (c, _) => c.trace.add('act:PowerOn'),
              ),
              TransitionDef.onType<_ResumeShallow, _TestState, _TestEvent,
                  _TestContext>(
                eventLabel: 'ResumeShallow',
                target: _TestState.modeHistory,
              ),
              TransitionDef.onType<_ResumeDeep, _TestState, _TestEvent,
                  _TestContext>(
                eventLabel: 'ResumeDeep',
                target: _TestState.modeDeepHistory,
              ),
            ],
          ),
          StateDef.parallel(
            _TestState.active,
            onEntry: (c) => c.trace.add('enter:active'),
            onExit: (c) => c.trace.add('exit:active'),
            transitions: [
              TransitionDef.onType<_Suspend, _TestState, _TestEvent,
                  _TestContext>(
                eventLabel: 'Suspend',
                target: _TestState.standby,
                action: (c, _) => c.trace.add('act:Suspend'),
              ),
              TransitionDef.onType<_PowerOff, _TestState, _TestEvent,
                  _TestContext>(
                eventLabel: 'PowerOff',
                target: _TestState.shutdown,
              ),
              TransitionDef.onType<_InternalPing, _TestState, _TestEvent,
                  _TestContext>(
                eventLabel: 'InternalPing',
                action: (c, ev) => c.pings += ev.delta,
              ),
            ],
            regions: [
              StateDef.compound(
                _TestState.modeRegion,
                initial: _TestState.modeAlpha,
                onEntry: (c) => c.trace.add('enter:modeRegion'),
                onExit: (c) => c.trace.add('exit:modeRegion'),
                children: [
                  const StateDef.history(
                    _TestState.modeHistory,
                    history: HistoryKind.shallow,
                    defaultTarget: _TestState.modeAlpha,
                  ),
                  const StateDef.history(
                    _TestState.modeDeepHistory,
                    history: HistoryKind.deep,
                    defaultTarget: _TestState.modeAlpha,
                  ),
                  StateDef.atomic(
                    _TestState.modeAlpha,
                    onEntry: (c) => c.trace.add('enter:modeAlpha'),
                    onExit: (c) => c.trace.add('exit:modeAlpha'),
                    transitions: [
                      TransitionDef.onType<_SwitchBeta, _TestState, _TestEvent,
                          _TestContext>(
                        eventLabel: 'SwitchBeta',
                        target: _TestState.modeBeta,
                        guardLabel: 'allowBeta',
                        guard: (c, _) => c.allowBeta,
                        action: (c, _) => c.trace.add('act:SwitchBeta'),
                      ),
                      TransitionDef.onType<_ChainTrigger, _TestState,
                          _TestEvent, _TestContext>(
                        eventLabel: 'ChainTrigger',
                        target: _TestState.modeBeta,
                        action: (c, _) {
                          c.trace.add('act:ChainTrigger->enqueueFollowUp');
                          // Re-entrant send during transition action: must wait in FIFO queue!
                          c.machine!.send(const _ChainedFollowUp());
                          c.trace.add('act:ChainTrigger->afterSendCall');
                        },
                      ),
                    ],
                  ),
                  StateDef.compound(
                    _TestState.modeBeta,
                    initial: _TestState.modeBetaSub1,
                    onEntry: (c) => c.trace.add('enter:modeBeta'),
                    onExit: (c) => c.trace.add('exit:modeBeta'),
                    children: [
                      StateDef.atomic(
                        _TestState.modeBetaSub1,
                        onEntry: (c) => c.trace.add('enter:modeBetaSub1'),
                        onExit: (c) => c.trace.add('exit:modeBetaSub1'),
                        transitions: [
                          TransitionDef.onType<_AdvanceSub, _TestState,
                              _TestEvent, _TestContext>(
                            eventLabel: 'AdvanceSub',
                            target: _TestState.modeBetaSub2,
                          ),
                          TransitionDef.onType<_ChainedFollowUp, _TestState,
                              _TestEvent, _TestContext>(
                            eventLabel: 'ChainedFollowUp',
                            target: _TestState.modeBetaSub2,
                            action: (c, _) => c.trace.add('act:ChainedFollowUp'),
                          ),
                        ],
                      ),
                      StateDef.atomic(
                        _TestState.modeBetaSub2,
                        onEntry: (c) => c.trace.add('enter:modeBetaSub2'),
                        onExit: (c) => c.trace.add('exit:modeBetaSub2'),
                      ),
                    ],
                  ),
                ],
              ),
              StateDef.compound(
                _TestState.alertRegion,
                initial: _TestState.alertQuiet,
                onEntry: (c) => c.trace.add('enter:alertRegion'),
                onExit: (c) => c.trace.add('exit:alertRegion'),
                children: [
                  StateDef.atomic(
                    _TestState.alertQuiet,
                    onEntry: (c) => c.trace.add('enter:alertQuiet'),
                    onExit: (c) => c.trace.add('exit:alertQuiet'),
                    transitions: [
                      TransitionDef.onType<_TriggerAlert, _TestState,
                          _TestEvent, _TestContext>(
                        eventLabel: 'TriggerAlert',
                        target: _TestState.alertCooldown,
                      ),
                    ],
                  ),
                  StateDef.atomic(
                    _TestState.alertCooldown,
                    onEntry: (c) => c.trace.add('enter:alertCooldown'),
                    onExit: (c) => c.trace.add('exit:alertCooldown'),
                    transitions: [
                      TransitionDef.after(
                        delayMs: 250,
                        target: _TestState.alertQuiet,
                        actionLabel: 'cooldownExpired',
                        action: (c) => c.trace.add('act:after250ms'),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          const StateDef.atomic(_TestState.shutdown),
        ],
      ),
    );

    // Printable declarative text check.
    final text = def.formatText();
    expect(text, contains('statechart EngineVerification'));
    expect(text, contains('[parallel]'));
    expect(text, contains('[history shallow default=modeAlpha]'));
    expect(text, contains('[history deep default=modeAlpha]'));
    expect(text, contains('on after(250ms) -> alertQuiet / cooldownExpired'));

    final clock = ManualClock(1000);
    final ctx = _TestContext();
    final machine = StatechartMachine<_TestState, _TestEvent, _TestContext>(
      definition: def,
      context: ctx,
      clock: clock,
    );
    ctx.machine = machine;
    addTearDown(machine.dispose);

    final streamEvents = <StatechartChange<_TestState, _TestEvent>>[];
    final sub = machine.changes.listen(streamEvents.add);
    addTearDown(sub.cancel);

    expect(machine.isIn(_TestState.standby), isTrue);
    expect(ctx.trace, ['enter:root', 'enter:standby']);

    // PowerOn activates parallel state and both orthogonal regions simultaneously.
    ctx.trace.clear();
    expect(machine.send(const _PowerOn()), isTrue);
    expect(machine.isIn(_TestState.modeAlpha), isTrue);
    expect(machine.isIn(_TestState.alertQuiet), isTrue);
    expect(ctx.trace, [
      'exit:standby',
      'act:PowerOn',
      'enter:active',
      'enter:modeRegion',
      'enter:modeAlpha',
      'enter:alertRegion',
      'enter:alertQuiet',
    ]);

    // Guard rejection: allowBeta = false blocks SwitchBeta.
    ctx.allowBeta = false;
    expect(machine.canHandle(const _SwitchBeta()), isFalse);
    expect(machine.send(const _SwitchBeta()), isFalse);
    expect(machine.isIn(_TestState.modeAlpha), isTrue);

    // Run-to-completion FIFO event queue: ChainTrigger enqueues ChainedFollowUp,
    // which must ONLY run AFTER modeBeta and modeBetaSub1 finish entering!
    ctx.trace.clear();
    expect(machine.send(const _ChainTrigger()), isTrue);
    expect(machine.isIn(_TestState.modeBetaSub2), isTrue);
    expect(machine.isIn(_TestState.alertQuiet), isTrue); // sibling region untouched
    expect(ctx.trace, [
      'exit:modeAlpha',
      'act:ChainTrigger->enqueueFollowUp',
      'act:ChainTrigger->afterSendCall',
      'enter:modeBeta',
      'enter:modeBetaSub1',
      'exit:modeBetaSub1',
      'act:ChainedFollowUp',
      'enter:modeBetaSub2',
    ]);

    // Targetless internal transition mutates context without exiting/entering states.
    ctx.trace.clear();
    expect(machine.send(const _InternalPing(5)), isTrue);
    expect(ctx.pings, 5);
    expect(ctx.trace, isEmpty);

    // Timed transition ("after 250 ms") driven solely by injected ManualClock.
    expect(machine.send(const _TriggerAlert()), isTrue);
    expect(machine.isIn(_TestState.alertCooldown), isTrue);
    expect(machine.advanceByMs(249), 0);
    expect(machine.isIn(_TestState.alertCooldown), isTrue);
    expect(machine.advanceByMs(1), 1);
    expect(machine.isIn(_TestState.alertQuiet), isTrue);
    expect(ctx.trace, contains('act:after250ms'));

    // Suspend while in modeBetaSub2, then test Shallow vs Deep history!
    expect(machine.send(const _Suspend()), isTrue);
    expect(machine.isIn(_TestState.standby), isTrue);

    // Shallow history restores modeBeta at its initial child (modeBetaSub1), NOT Sub2.
    expect(machine.send(const _ResumeShallow()), isTrue);
    expect(machine.isIn(_TestState.modeBetaSub1), isTrue);
    expect(machine.isIn(_TestState.alertQuiet), isTrue);

    // Move back to modeBetaSub2, suspend, and restore Deep history -> modeBetaSub2!
    expect(machine.send(const _AdvanceSub()), isTrue);
    expect(machine.isIn(_TestState.modeBetaSub2), isTrue);
    expect(machine.send(const _Suspend()), isTrue);
    expect(machine.send(const _ResumeDeep()), isTrue);
    expect(machine.isIn(_TestState.modeBetaSub2), isTrue);
    expect(machine.isIn(_TestState.alertQuiet), isTrue);

    // Pump > 64 transitions and verify bounded 64-entry ring buffer order.
    for (var i = 0; i < 75; i++) {
      clock.advanceMs(10);
      machine.send(const _InternalPing(1));
    }
    expect(machine.totalTransitions, greaterThan(75));
    expect(machine.recordedTransitionCount, 64);
    final recent = machine.recentTransitions();
    expect(recent, hasLength(64));
    expect(recent.last.sequence, machine.totalTransitions);
    expect(recent.first.sequence, machine.totalTransitions - 63);
    expect(machine.formatRecentTransitions(), contains('showing 64 of'));

    expect(machine.send(const _PowerOff()), isTrue);
    expect(machine.isIn(_TestState.shutdown), isTrue);

    await Future<void>.delayed(Duration.zero);
    expect(streamEvents, isNotEmpty);
  });

  test(
      '1-to-1 transition & refusal matrix between legacy AppNavigationFsm rules and statechart AppNavigationFsm',
      () {
    bool expectedCanTransition(AppPage from, AppPage to) {
      if (to == from) return false;
      if (from == AppPage.inMatch) return to == AppPage.lobby;
      if (to == AppPage.inMatch) return from == AppPage.lobby;
      return true;
    }

    // Exhaustive 6 x 6 = 36 (from, to) matrix for canTransitionTo & goTo.
    for (final from in AppPage.values) {
      for (final to in AppPage.values) {
        final nav = AppNavigationFsm(initial: from);
        expect(nav.current, from);
        expect(nav.previous, isNull);
        expect(nav.transitions, 0);

        final expected = expectedCanTransition(from, to);
        expect(
          nav.canTransitionTo(to),
          expected,
          reason: 'canTransitionTo($to) from $from must be $expected',
        );
        final moved = nav.goTo(to);
        expect(
          moved,
          expected,
          reason: 'goTo($to) from $from must return $expected',
        );
        if (expected) {
          expect(nav.current, to);
          expect(nav.previous, from);
          expect(nav.transitions, 1);
        } else {
          expect(nav.current, from);
          expect(nav.previous, isNull);
          expect(nav.transitions, 0);
        }
        nav.dispose();
      }
    }

    // Exhaustive 6-state checks for back(), startMatch(), and exitMatch().
    for (final from in AppPage.values) {
      final navBack = AppNavigationFsm(initial: from);
      final expectedBack = from.isMenuSubpage;
      expect(navBack.canGoBack, expectedBack);
      expect(navBack.isOpaqueSubpage, expectedBack);
      expect(navBack.rendersLobby3D,
          from == AppPage.lobby || from == AppPage.locker);
      expect(navBack.back(), expectedBack,
          reason: 'back() from $from must be $expectedBack');
      expect(navBack.current, expectedBack ? AppPage.lobby : from);
      navBack.dispose();

      final navStart = AppNavigationFsm(initial: from);
      final expectedStart = from == AppPage.lobby;
      expect(navStart.startMatch(), expectedStart,
          reason: 'startMatch() from $from must be $expectedStart');
      expect(navStart.current, expectedStart ? AppPage.inMatch : from);
      navStart.dispose();

      final navExit = AppNavigationFsm(initial: from);
      final expectedExit = from == AppPage.inMatch;
      expect(navExit.exitMatch(), expectedExit,
          reason: 'exitMatch() from $from must be $expectedExit');
      expect(navExit.current, expectedExit ? AppPage.lobby : from);
      navExit.dispose();
    }
  });

  test(
      'AppNavigationFsm owns Locker categories (with history), previews, notices, and match stages (loading, playing, paused, report)',
      () {
    final clock = ManualClock();
    final nav = AppNavigationFsm(clock: clock);
    addTearDown(nav.dispose);

    expect(nav.formatDefinition(), contains('statechart TimberfallAppUi'));
    expect(nav.lockerCategory, 0);
    expect(nav.preview, isNull);
    expect(nav.rewardPreview, isNull);
    expect(nav.notice, isEmpty);
    expect(nav.matchStage, isNull);

    // Enter Locker, switch to category 2 (Extratores), preview an item, set notice.
    expect(nav.goTo(AppPage.locker), isTrue);
    expect(nav.lockerCategory, 0);
    expect(nav.selectLockerCategory(2), isTrue);
    expect(nav.lockerCategory, 2);
    final axe = cosmeticCatalog
        .firstWhere((c) => c.kind == CosmeticKind.extractor && c.variant == 1);
    expect(nav.previewCosmetic(axe), isTrue);
    expect(nav.preview, same(axe));
    expect(nav.showNotice('Item selecionado'), isTrue);
    expect(nav.notice, 'Item selecionado');

    // Leaving Locker clears transient preview/notice, but shallow history keeps category 2!
    expect(nav.goTo(AppPage.pass), isTrue);
    expect(nav.preview, isNull);
    expect(nav.notice, isEmpty);
    final reward = FieldReward.at(1, true);
    expect(nav.previewPassReward(reward), isTrue);
    expect(nav.rewardPreview?.id, reward.id);

    // Tapping Pass tab again via selectPage clears rewardPreview even on rejected page move.
    expect(nav.selectPage(AppPage.pass), isFalse);
    expect(nav.rewardPreview, isNull);

    // Re-entering Locker restores category 2 via shallow history!
    expect(nav.goTo(AppPage.locker), isTrue);
    expect(nav.lockerCategory, 2);

    // Return to Lobby and exercise full match lifecycle: loading -> paused -> loading -> playing -> paused -> playing -> report -> restart -> exit.
    expect(nav.back(), isTrue);
    expect(nav.startMatch(), isTrue);
    expect(nav.current, AppPage.inMatch);
    expect(nav.matchStage, MatchStage.loading);
    expect(nav.isMatchGpuReady, isFalse);

    // Pause before GPU ready -> resume returns to loading.
    expect(nav.pauseMatch(), isTrue);
    expect(nav.matchStage, MatchStage.paused);
    expect(nav.resumeMatch(), isTrue);
    expect(nav.matchStage, MatchStage.loading);

    // GPU finishes loading -> playing -> pause -> resume -> playing.
    expect(nav.markMatchLoaded(), isTrue);
    expect(nav.isMatchGpuReady, isTrue);
    expect(nav.matchStage, MatchStage.playing);
    expect(nav.pauseMatch(), isTrue);
    expect(nav.matchStage, MatchStage.paused);
    expect(nav.resumeMatch(), isTrue);
    expect(nav.matchStage, MatchStage.playing);

    // Match ends -> report -> restart -> loading -> exit -> lobby.
    const matchReward = MatchReward(previousXp: 0, xp: 190, coins: 120);
    expect(nav.finishMatch(victory: true, reward: matchReward), isTrue);
    expect(nav.matchStage, MatchStage.report);
    expect(nav.matchVictory, isTrue);
    expect(nav.matchReward, same(matchReward));
    expect(nav.pauseMatch(), isFalse); // Cannot pause post-match report.

    expect(nav.restartMatch(), isTrue);
    expect(nav.matchStage, MatchStage.loading);
    expect(nav.isMatchGpuReady, isFalse);
    expect(nav.matchReward, isNull);

    expect(nav.exitMatch(), isTrue);
    expect(nav.current, AppPage.lobby);
    expect(nav.matchStage, isNull);
  });

  test(
      'PlayerFsm + ActorHfsm behavior reproduced 1-to-1 on the new statechart engine',
      () {
    final legacy = PlayerFsm();
    final clock = ManualClock();
    final mirrorCtx = _PlayerChartContext();
    final mirror = StatechartMachine<_PlayerChartState, _PlayerStepEvent,
        _PlayerChartContext>(
      definition: _buildPlayerMirrorDefinition(),
      context: mirrorCtx,
      clock: clock,
    );
    addTearDown(mirror.dispose);

    void stepBoth(
      _PlayerStepEvent s,
      int dtMs, {
      required String reason,
    }) {
      legacy.step(
        alive: s.alive,
        grounded: s.grounded,
        verticalSpeed: s.verticalSpeed,
        speed: s.speed,
        gliding: s.gliding,
        skydiving: s.skydiving,
        harvesting: s.harvesting,
        healing: s.healing,
        aiming: s.aiming,
        shooting: s.shooting,
        building: s.building,
        reloading: s.reloading,
        dt: dtMs / 1000.0,
      );

      // Pump expired landing timer before evaluating next frame, matching ActorHfsm.elapsed < 0.16s.
      mirror.pumpTimers();
      mirror.send(s);
      clock.advanceMs(dtMs);

      expect(mirrorCtx.mapPlayerState(mirror), legacy.state,
          reason: 'PlayerState parity failed at $reason');
      expect(mirrorCtx.mapMotion(mirror), legacy.hfsm.motion.state,
          reason: 'Motion region parity failed at $reason');
      expect(mirrorCtx.mapAction(mirror), legacy.hfsm.action.state,
          reason: 'Action region parity failed at $reason');
    }

    stepBoth(
      const _PlayerStepEvent(
          alive: true, grounded: true, verticalSpeed: 0, speed: 0),
      50,
      reason: 'idle on ground',
    );
    stepBoth(
      const _PlayerStepEvent(
          alive: true, grounded: true, verticalSpeed: 0, speed: 2.5),
      50,
      reason: 'walk / running',
    );
    stepBoth(
      const _PlayerStepEvent(
          alive: true, grounded: true, verticalSpeed: 0, speed: 9.5),
      50,
      reason: 'sprint',
    );
    stepBoth(
      const _PlayerStepEvent(
          alive: true,
          grounded: false,
          verticalSpeed: 4.0,
          speed: 9.5,
          reloading: true),
      50,
      reason: 'airborne jump preserves parallel reloading action',
    );
    expect(legacy.state, PlayerState.jumping);
    expect(legacy.hfsm.action.state, Action.reloading);

    stepBoth(
      const _PlayerStepEvent(
          alive: true,
          grounded: false,
          verticalSpeed: -3.5,
          speed: 2.0,
          aiming: true),
      50,
      reason: 'falling while aiming',
    );

    // Touchdown enters Motion.landing and holds for 160ms dwell window.
    stepBoth(
      const _PlayerStepEvent(
          alive: true, grounded: true, verticalSpeed: 0, speed: 0),
      100,
      reason: 'landing frame 1 (0ms -> 100ms < 160ms)',
    );
    expect(legacy.hfsm.motion.state, Motion.landing);

    stepBoth(
      const _PlayerStepEvent(
          alive: true, grounded: true, verticalSpeed: 0, speed: 0),
      70,
      reason: 'landing frame 2 (100ms < 160ms, advances to 170ms)',
    );
    expect(legacy.hfsm.motion.state, Motion.landing);

    stepBoth(
      const _PlayerStepEvent(
          alive: true, grounded: true, verticalSpeed: 0, speed: 0),
      50,
      reason: 'post-landing (>= 160ms) settles back to Motion.idle',
    );
    expect(legacy.hfsm.motion.state, Motion.idle);

    // Priority chain: reloading > building > shooting > aiming.
    stepBoth(
      const _PlayerStepEvent(
          alive: true,
          grounded: true,
          verticalSpeed: 0,
          speed: 0,
          reloading: true,
          building: true,
          shooting: true,
          aiming: true),
      50,
      reason: 'reloading beats building/shooting/aiming',
    );
    stepBoth(
      const _PlayerStepEvent(
          alive: true,
          grounded: true,
          verticalSpeed: 0,
          speed: 0,
          building: true,
          shooting: true),
      50,
      reason: 'building beats shooting',
    );
    stepBoth(
      const _PlayerStepEvent(
          alive: true,
          grounded: true,
          verticalSpeed: 0,
          speed: 0,
          shooting: true,
          aiming: true),
      50,
      reason: 'shooting beats aiming',
    );
    stepBoth(
      const _PlayerStepEvent(
          alive: true,
          grounded: true,
          verticalSpeed: 0,
          speed: 0,
          harvesting: true),
      50,
      reason: 'harvesting on ground',
    );
    stepBoth(
      const _PlayerStepEvent(
          alive: true,
          grounded: true,
          verticalSpeed: 0,
          speed: 0,
          healing: true,
          harvesting: true),
      50,
      reason: 'healing beats harvesting in action region',
    );
    stepBoth(
      const _PlayerStepEvent(
          alive: true,
          grounded: false,
          verticalSpeed: -12.0,
          speed: 8.0,
          skydiving: true),
      50,
      reason: 'skydiving disables action region',
    );
    stepBoth(
      const _PlayerStepEvent(
          alive: true,
          grounded: false,
          verticalSpeed: -1.5,
          speed: 6.0,
          gliding: true,
          reloading: true),
      50,
      reason: 'gliding disables action region',
    );

    // Terminal death locks all three regions permanently.
    stepBoth(
      const _PlayerStepEvent(
          alive: false, grounded: true, verticalSpeed: 0, speed: 0),
      50,
      reason: 'eliminated',
    );
    stepBoth(
      const _PlayerStepEvent(
          alive: true,
          grounded: true,
          verticalSpeed: 0,
          speed: 9.5,
          shooting: true),
      50,
      reason: 'terminal eliminated ignores revival signals',
    );
    expect(mirrorCtx.mapPlayerState(mirror), PlayerState.eliminated);
  });

  testWidgets(
      'MainMenu tabs, Locker category history, match pause/exit and Android system back work identically',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const TimberfallApp());
    await tester.pump();

    // Open Vestiário, switch to Extratores, leave to Passe, return -> Extratores remembered.
    await tester.tap(find.text('VESTIÁRIO').first);
    await tester.pump();
    await tester.tap(find.text('Extratores'));
    await tester.pump();
    expect(find.text('MARTELO TRILHA'), findsOneWidget);

    await tester.tap(find.text('PASSE DE CAMPO').first);
    await tester.pump();
    expect(find.byKey(const ValueKey('opaque-page-pass')), findsOneWidget);

    await tester.tap(find.text('VESTIÁRIO').first);
    await tester.pump();
    expect(find.text('MARTELO TRILHA'), findsOneWidget);

    // Open Modos and Carreira, then use Android system back to return to Lobby.
    await tester.tap(find.text('MODOS DE JOGO').first);
    await tester.pump();
    expect(find.byKey(const ValueKey('opaque-page-modes')), findsOneWidget);

    await tester.tap(find.text('CARREIRA').first);
    await tester.pump();
    expect(find.byKey(const ValueKey('opaque-page-career')), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('PRONTO!'), findsOneWidget);

    // Enter match, Android system back opens pause, CONTINUAR resumes, SAIR returns to Lobby.
    await tester.tap(find.text('PRONTO!'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('PARTIDA PAUSADA'), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('PARTIDA PAUSADA'), findsOneWidget);

    await tester.ensureVisible(find.text('CONTINUAR'));
    await tester.tap(find.text('CONTINUAR'));
    await tester.pump();
    expect(find.text('PARTIDA PAUSADA'), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.ensureVisible(find.text('SAIR DA PARTIDA'));
    await tester.tap(find.text('SAIR DA PARTIDA'));
    await tester.pump();
    expect(find.text('PRONTO!'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
