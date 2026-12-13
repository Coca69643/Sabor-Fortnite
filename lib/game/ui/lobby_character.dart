import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../../core/profile/player_profile.dart';
import 'gpu_scene.dart';

/// Drag velocity decays exponentially; yaw is never clamped to a partial turn.
/// When [paused] is true (on Passe, Modos, Carreira), both ticker and native
/// 3D scene suspend cleanly to conserve battery and thermal headroom.
class LobbyCharacter extends StatefulWidget {
  const LobbyCharacter({
    super.key,
    required this.appearance,
    this.previewKind = -1,
    this.paused = false,
  });
  final Appearance appearance;
  final int previewKind;
  final bool paused;
  @override
  State<LobbyCharacter> createState() => _LobbyCharacterState();
}

class _LobbyCharacterState extends State<LobbyCharacter>
    with SingleTickerProviderStateMixin {
  double _yaw = .35, _velocity = 0;
  Duration? _last;
  late final Ticker _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) {
      final dt = _last == null ? 0.0 : (elapsed - _last!).inMicroseconds / 1e6;
      _last = elapsed;
      if (_velocity.abs() > .005) {
        setState(() {
          _yaw += _velocity * dt.clamp(0, .05);
          _velocity *= math.exp(-4 * dt);
        });
      }
    });
    if (!widget.paused) {
      _ticker.start();
    }
  }

  @override
  void didUpdateWidget(covariant LobbyCharacter old) {
    super.didUpdateWidget(old);
    if (old.previewKind != widget.previewKind) {
      _yaw = widget.previewKind == 1 ? math.pi : .35;
      _velocity = 0;
    }
    if (old.paused != widget.paused) {
      _last = null;
      if (widget.paused) {
        if (_ticker.isActive) _ticker.stop();
      } else {
        if (!_ticker.isActive) _ticker.start();
      }
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
      label: 'Girar personagem em 360 graus',
      child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) => _velocity = 0,
          onPanUpdate: (e) => setState(() => _yaw += e.delta.dx * .012),
          onPanEnd: (e) => _velocity = e.velocity.pixelsPerSecond.dx * .012,
          child: GpuScene(
              lobbyYaw: _yaw,
              appearance: widget.appearance,
              previewKind: widget.previewKind,
              paused: widget.paused)));

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}
