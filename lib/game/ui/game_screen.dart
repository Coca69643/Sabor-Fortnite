import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../core/navigation_fsm.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../core/profile/player_profile.dart';
import '../audio/audio_manager.dart';
import '../telemetry/perf_diagnostics.dart';
import 'settings_panel.dart';
import 'mobile_touch_guide.dart';
import '../controllers/game_controller.dart';
import 'gpu_scene.dart';
import '../entities/entities.dart';
import 'hud.dart';
import 'combat_feedback.dart';

class GameScreen extends StatefulWidget {
  const GameScreen({
    super.key,
    required this.profile,
    required this.audio,
    required this.onExit,
    this.navigation,
  });
  final PlayerProfile profile;
  final AudioManager audio;
  final VoidCallback onExit;
  final AppNavigationFsm? navigation;
  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AppNavigationFsm _nav;
  late final bool _ownsNav;
  late GameController _game;
  late CombatFeedback _feedback;
  late Listenable _perfOverlayListenable;
  late Listenable _overlayListenable;
  late final Ticker _ticker;
  int _lastUs = -1;
  final Set<LogicalKeyboardKey> _keys = {};
  int? _lookPointer;
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsNav = widget.navigation == null;
    _nav = widget.navigation ?? AppNavigationFsm(initial: AppPage.inMatch);
    _createGame();
    SchedulerBinding.instance.addTimingsCallback(_timings);
    _ticker = createTicker((elapsed) {
      final nowUs = elapsed.inMicroseconds;
      final dtUs = _lastUs < 0 ? 0 : (nowUs - _lastUs);
      _lastUs = nowUs;
      final dt = dtUs / 1000000.0;
      if (_nav.isMatchGpuReady) {
        final t0 = _game.profiler.clockUs;
        _game.update(dt);
        final t1 = _game.profiler.clockUs;
        final tier = _game.quality.level(_game.settings.quality);
        _game.profiler.recordFrameAndLogic(
          frameUs: dtUs,
          logicUs: t1 - t0,
          matchElapsedMs: (_game.world.elapsed * 1000).round(),
          paused: _game.paused || _game.phase != MatchPhase.playing,
          phaseIndex: _game.phase.index,
          playerStateIndex: _game.world.player.fsm.state.index,
          motionStateIndex: _game.world.player.fsm.hfsm.motion.state.index,
          actionStateIndex: _game.world.player.fsm.hfsm.action.state.index,
          qualityPresetIndex: _game.settings.quality.index,
          effectiveTier: tier,
          renderScale: _game.settings.effectiveRenderScale(tier),
          thermalStatus: _game.quality.lastThermalStatus,
          thermalHeadroom: _game.quality.lastThermalHeadroom,
          overlayEnabled: widget.profile.settings.showPerfOverlay,
        );
      }
      if (_game.phase != MatchPhase.playing &&
          _nav.matchStage != MatchStage.report) {
        MatchReward? reward;
        if (!_game.training) {
          widget.profile.recordMatch(
              eliminations: _game.eliminations,
              victory: _game.phase == MatchPhase.victory,
              shots: _game.shotsFired,
              hits: _game.shotsHit,
              seconds: _game.world.elapsed);
          reward = widget.profile.reward(
              eliminations: _game.eliminations,
              victory: _game.phase == MatchPhase.victory);
          widget.profile.save();
        }
        _nav.finishMatch(
          victory: _game.phase == MatchPhase.victory,
          reward: reward,
        );
      }
    })
      ..start();
  }

  void _timings(List<FrameTiming> timings) {
    if (!mounted || _game.paused) return;
    for (var i = 0; i < timings.length; i++) {
      final frame = timings[i];
      final micros = frame.buildDuration.inMicroseconds >
              frame.rasterDuration.inMicroseconds
          ? frame.buildDuration.inMicroseconds
          : frame.rasterDuration.inMicroseconds;
      _game.quality.sample(micros / 1000);
    }
  }

  void _createGame() {
    _game = GameController(
        settings: widget.profile.settings,
        appearance: widget.profile.appearance,
        audio: widget.audio,
        mode: widget.profile.mode);
    PerfDiagnosticsService.instance.attachMatchProfiler(_game.profiler);
    _perfOverlayListenable =
        Listenable.merge([widget.profile, _game.profiler.overlayRevision]);
    _overlayListenable = Listenable.merge([_game.hud, _nav]);
    _feedback = CombatFeedback(_game);
    _lastUs = -1;
    _keys.clear();
    _lookPointer = null;
  }

  void _restart() {
    _nav.restartMatch();
    setState(() {
      PerfDiagnosticsService.instance.detachMatchProfiler(_game.profiler);
      _feedback.dispose();
      _game.dispose();
      _createGame();
    });
    _focus.requestFocus();
  }

  void _pause() {
    _keys.clear();
    _lookPointer = null;
    if (_nav.pauseMatch()) {
      _game.setPaused(true);
    }
  }

  void _resume() {
    if (_nav.resumeMatch()) {
      _game.setPaused(false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _pause();
    _lastUs = -1;
    if (state == AppLifecycleState.resumed) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (event is KeyUpEvent) {
      _keys.remove(key);
    } else {
      _keys.add(key);
    }
    if (event is KeyDownEvent) {
      if (key == LogicalKeyboardKey.escape) {
        if (_nav.matchStage == MatchStage.paused) {
          _resume();
        } else {
          _pause();
        }
      }
      if (!_game.paused) {
        if (key == LogicalKeyboardKey.space) _game.jump();
        if (key == LogicalKeyboardKey.keyR) _game.reload();
        if (key == LogicalKeyboardKey.keyB) _game.toggleMode();
        if (key == LogicalKeyboardKey.digit1) _game.selectBuild(BuildKind.wall);
        if (key == LogicalKeyboardKey.digit2) _game.selectBuild(BuildKind.ramp);
        if (key == LogicalKeyboardKey.keyM) _game.toggleMaterial();
        if (key == LogicalKeyboardKey.keyQ) _game.toggleAim();
        if (key == LogicalKeyboardKey.keyE) _game.useMedkit();
        if (key == LogicalKeyboardKey.keyC) _game.toggleCrouch();
        if (key == LogicalKeyboardKey.keyG) _game.rotateBuild();
        if (key == LogicalKeyboardKey.keyT) _game.editFacingWall();
      }
    }
    double down(LogicalKeyboardKey k) => _keys.contains(k) ? 1 : 0;
    _game.movement = _game.paused
        ? Offset.zero
        : Offset(
            down(LogicalKeyboardKey.keyD) - down(LogicalKeyboardKey.keyA),
            down(LogicalKeyboardKey.keyS) - down(LogicalKeyboardKey.keyW),
          );
    _game.sprint = _keys.contains(LogicalKeyboardKey.shiftLeft);
    _game.firing = !_game.paused && _keys.contains(LogicalKeyboardKey.keyF);
    const handled = [
      LogicalKeyboardKey.keyW,
      LogicalKeyboardKey.keyA,
      LogicalKeyboardKey.keyS,
      LogicalKeyboardKey.keyD,
      LogicalKeyboardKey.keyF,
      LogicalKeyboardKey.keyR,
      LogicalKeyboardKey.keyB,
      LogicalKeyboardKey.keyM,
      LogicalKeyboardKey.keyQ,
      LogicalKeyboardKey.keyE,
      LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.escape,
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
    ];
    return handled.contains(key)
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) _pause();
        },
        child: Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: _onKey,
          onFocusChange: (focused) {
            if (!focused && mounted) _pause();
          },
          child: Scaffold(
            body: Stack(
              children: [
                Positioned.fill(
                  child: GpuScene(
                      key: ObjectKey(_game),
                      game: _game,
                      onReady: _nav.markMatchLoaded),
                ),
                Positioned.fill(
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (e) {
                      if (_lookPointer == null && !_game.paused) {
                        _lookPointer = e.pointer;
                      }
                    },
                    onPointerMove: (e) {
                      if (_lookPointer == e.pointer) _game.look(e.delta);
                    },
                    onPointerUp: (e) {
                      if (_lookPointer == e.pointer) _lookPointer = null;
                    },
                    onPointerCancel: (e) {
                      if (_lookPointer == e.pointer) _lookPointer = null;
                    },
                  ),
                ),
                Positioned.fill(
                    child:
                        IgnorePointer(child: CustomPaint(painter: _feedback))),
                Center(
                    child: IgnorePointer(
                        child: ListenableBuilder(
                            listenable: _game.hud,
                            builder: (context, _) => Icon(
                                  _game.hitMarker > 0
                                      ? Icons.close
                                      : _game.building
                                          ? Icons.crop_free
                                          : Icons.add,
                                  color: _game.hitMarker > 0 &&
                                          _game.headshotMarker
                                      ? GameColors.yellow
                                      : Colors.white,
                                  shadows: const [
                                    Shadow(color: Colors.black87, blurRadius: 3)
                                  ],
                                  size: _game.aiming ? 18 : 24,
                                )))),
                Positioned.fill(
                  child: SafeArea(
                    child: GameHud(
                        key: ObjectKey(_game), game: _game, onPause: _pause),
                  ),
                ),
                Positioned(
                  left: 0,
                  top: 0,
                  right: 0,
                  child: SafeArea(
                    bottom: false,
                    child: IgnorePointer(
                      child: ListenableBuilder(
                        listenable: _perfOverlayListenable,
                        builder: (context, _) {
                          if (!widget.profile.settings.showPerfOverlay) {
                            return const SizedBox.shrink();
                          }
                          final p = _game.profiler;
                          final stage = FrameProfiler
                              .stageNames[p.overlaySlowestStageIndex];
                          final fps = p.overlayFps > 0
                              ? p.overlayFps.round().toString()
                              : '--';
                          final p95 = p.overlayP95Ms > 0
                              ? p.overlayP95Ms.toStringAsFixed(1)
                              : '--';
                          final stMs = p.overlaySlowestStageMs > 0
                              ? ' (${p.overlaySlowestStageMs.toStringAsFixed(1)} ms)'
                              : '';
                          return Align(
                            alignment: Alignment.topLeft,
                            child: Padding(
                              padding: const EdgeInsets.only(left: 16, top: 58),
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 320),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: const Color(0xCC09131C),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                        color: const Color(0x55FFFFFF)),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 3),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        'FPS $fps  •  p95 $p95 ms  •  Mais lenta: $stage$stMs',
                                        maxLines: 1,
                                        softWrap: false,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.4,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: ListenableBuilder(
                    listenable: _overlayListenable,
                    builder: (context, _) {
                      final stage = _nav.matchStage;
                      if (stage == MatchStage.report ||
                          _game.phase != MatchPhase.playing) {
                        return _endPanel();
                      }
                      if (stage == MatchStage.paused || _game.paused) {
                        return _pausePanel();
                      }
                      return const IgnorePointer(child: SizedBox.shrink());
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _endPanel() {
    final victory = _nav.matchStage == MatchStage.report
        ? _nav.matchVictory
        : _game.phase == MatchPhase.victory;
    final reward = _nav.matchReward;
    return _OverlayPanel(
      children: [
        Icon(
          victory ? Icons.emoji_events_rounded : Icons.heart_broken_rounded,
          size: 42,
          color: GameColors.yellow,
        ),
        Text(
          victory ? 'VITÓRIA ROYALE!' : 'ELIMINADO',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 32,
            fontWeight: FontWeight.w900,
            fontStyle: FontStyle.italic,
          ),
        ),
        const SizedBox(height: 7),
        Text(
          '#${_game.placement}/8  •  ${_game.eliminations} eliminações  •  ${_game.damageDealt.round()} de dano',
          style: const TextStyle(color: Color(0xCC304749)),
        ),
        const SizedBox(height: 12),
        if (reward != null)
          SizedBox(
              width: 340,
              child: Column(children: [
                Text('+${reward.xp} XP    •    +${reward.coins} CR',
                    style: const TextStyle(
                        color: GameColors.yellow, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                TweenAnimationBuilder<double>(
                    tween: Tween(
                        begin: reward.previousXp.toDouble(),
                        end: (reward.previousXp + reward.xp).toDouble()),
                    duration: const Duration(milliseconds: 1600),
                    builder: (context, xp, _) => Column(children: [
                          LinearProgressIndicator(
                              value: (xp % 250) / 250,
                              color: GameColors.blue,
                              backgroundColor: Color(0x24304749),
                              minHeight: 8),
                          Text(
                              'NÍVEL ${1 + xp ~/ 250}   •   ${xp.round() % 250}/250 XP',
                              style: const TextStyle(
                                  fontSize: 12, color: Color(0xB3304749))),
                        ])),
              ])),
        const SizedBox(height: 20),
        GameButton(
            label: 'JOGAR NOVAMENTE',
            primary: true,
            icon: Icons.replay,
            onTap: _restart),
        const SizedBox(height: 10),
        GameButton(label: 'VOLTAR AO LOBBY', onTap: widget.onExit),
      ],
    );
  }

  Widget _pausePanel() => _OverlayPanel(children: [
        const Text('PARTIDA PAUSADA',
            style: TextStyle(
                fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: 2)),
        const SizedBox(height: 12),
        ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700),
            child:
                Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Expanded(
                  flex: 3,
                  child: Column(children: [
                    const MobileTouchGuide(),
                    const SizedBox(height: 8),
                    Text(
                        'VOLUME  ${(widget.profile.settings.volume * 100).round()}%',
                        style: const TextStyle(fontSize: 12)),
                    Slider(
                        value: widget.profile.settings.volume,
                        onChanged: (v) {
                          widget.profile.settings.volume = v;
                          widget.audio.masterVolume = v;
                          _game.hud.value++;
                        },
                        onChangeEnd: (_) => widget.profile.save()),
                    Text(
                        'SENSIBILIDADE  ${_game.sensitivity.toStringAsFixed(2)}×',
                        style: const TextStyle(fontSize: 12)),
                    Slider(
                        value: _game.sensitivity,
                        min: .3,
                        max: 2.5,
                        onChanged: (v) {
                          _game.sensitivity = v;
                          _game.hud.value++;
                        },
                        onChangeEnd: (_) => widget.profile.save()),
                  ])),
              const SizedBox(width: 24),
              Expanded(
                  flex: 2,
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        GameButton(
                            label: 'CONTINUAR',
                            primary: true,
                            onTap: () {
                              _resume();
                              _focus.requestFocus();
                            }),
                        const SizedBox(height: 8),
                        GameButton(
                            label: 'AJUSTES',
                            onTap: () =>
                                showGameSettings(context, widget.profile)),
                        const SizedBox(height: 8),
                        GameButton(
                            label: 'SAIR DA PARTIDA', onTap: widget.onExit),
                      ])),
            ])),
      ]);

  @override
  void dispose() {
    PerfDiagnosticsService.instance.detachMatchProfiler(_game.profiler);
    WidgetsBinding.instance.removeObserver(this);
    SchedulerBinding.instance.removeTimingsCallback(_timings);
    _ticker.dispose();
    _feedback.dispose();
    _focus.dispose();
    _game.dispose();
    if (_ownsNav) {
      _nav.dispose();
    }
    super.dispose();
  }
}

class _OverlayPanel extends StatelessWidget {
  const _OverlayPanel({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => ColoredBox(
        color: const Color(0xF2F2E9D5),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: children),
          ),
        ),
      );
}
