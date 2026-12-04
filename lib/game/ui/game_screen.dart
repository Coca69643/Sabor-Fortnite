import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../controllers/game_controller.dart';
import '../engine/renderer.dart';
import '../entities/entities.dart';
import 'hud.dart';

class GameScreen extends StatefulWidget {
  const GameScreen({
    super.key,
    required this.sensitivity,
    required this.onExit,
  });
  final double sensitivity;
  final VoidCallback onExit;
  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late GameController _game;
  late WorldRenderer _renderer;
  late final Ticker _ticker;
  Duration? _last;
  final Set<LogicalKeyboardKey> _keys = {};
  int? _lookPointer;
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _createGame();
    _ticker = createTicker((elapsed) {
      final dt =
          _last == null ? 0.0 : (elapsed - _last!).inMicroseconds / 1000000;
      _last = elapsed;
      _game.update(dt);
    })
      ..start();
  }

  void _createGame() {
    _game = GameController()..sensitivity = widget.sensitivity;
    _renderer = WorldRenderer(_game);
    _last = null;
    _keys.clear();
    _lookPointer = null;
  }

  void _restart() {
    setState(() {
      _game.dispose();
      _createGame();
    });
    _focus.requestFocus();
  }

  void _pause() {
    _keys.clear();
    _lookPointer = null;
    _game.setPaused(true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _pause();
    _last = null;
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
        if (_game.paused) {
          _game.setPaused(false);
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
      }
    }
    double down(LogicalKeyboardKey k) => _keys.contains(k) ? 1 : 0;
    _game.movement = _game.paused
        ? Offset.zero
        : Offset(
            down(LogicalKeyboardKey.keyD) - down(LogicalKeyboardKey.keyA),
            down(LogicalKeyboardKey.keyS) - down(LogicalKeyboardKey.keyW),
          );
    _game.firing = !_game.paused && _keys.contains(LogicalKeyboardKey.keyF);
    const handled = {
      LogicalKeyboardKey.keyW,
      LogicalKeyboardKey.keyA,
      LogicalKeyboardKey.keyS,
      LogicalKeyboardKey.keyD,
      LogicalKeyboardKey.keyF,
      LogicalKeyboardKey.keyR,
      LogicalKeyboardKey.keyB,
      LogicalKeyboardKey.keyM,
      LogicalKeyboardKey.space,
      LogicalKeyboardKey.escape,
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
    };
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
                  child:
                      RepaintBoundary(child: CustomPaint(painter: _renderer)),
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
                  child: SafeArea(
                    child: GameHud(
                        key: ObjectKey(_game), game: _game, onPause: _pause),
                  ),
                ),
                Positioned.fill(
                  child: ListenableBuilder(
                    listenable: _game.hud,
                    builder: (context, _) {
                      if (_game.phase != MatchPhase.playing) return _endPanel();
                      if (_game.paused) return _pausePanel();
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
    final victory = _game.phase == MatchPhase.victory;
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
          '${_game.eliminations} eliminações  •  ${_game.world.elapsed.floor()}s de sobrevivência',
          style: const TextStyle(color: Colors.white70),
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _restart,
          icon: const Icon(Icons.replay),
          label: const Text('JOGAR NOVAMENTE'),
        ),
        TextButton(
          onPressed: widget.onExit,
          child: const Text('Voltar ao menu'),
        ),
      ],
    );
  }

  Widget _pausePanel() => _OverlayPanel(
        children: [
          const Text(
            'PARTIDA PAUSADA',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 12),
          const Text(
            'Touch: mova à esquerda, arraste para mirar à direita.\n'
            'Teclado: WASD mover • F atirar • Espaço pular\n'
            'R recarregar • B construir • 1/2 peças • M material\n'
            'Pegue drops por proximidade. Fuja da tempestade!',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white70, height: 1.7, fontSize: 12),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: () {
              _game.setPaused(false);
              _focus.requestFocus();
            },
            child: const Text('CONTINUAR'),
          ),
          TextButton(
            onPressed: widget.onExit,
            child: const Text('Sair da partida'),
          ),
        ],
      );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _focus.dispose();
    _game.dispose();
    super.dispose();
  }
}

class _OverlayPanel extends StatelessWidget {
  const _OverlayPanel({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => ColoredBox(
        color: const Color(0xD910253A),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: children),
          ),
        ),
      );
}
