import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../../core/profile/player_profile.dart';
import 'gpu_scene.dart';

/// Drag velocity decays exponentially; yaw is never clamped to a partial turn.
class LobbyCharacter extends StatefulWidget {
  const LobbyCharacter(
      {super.key, required this.appearance, this.previewKind = -1});
  final Appearance appearance;
  final int previewKind;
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
    })
      ..start();
  }

  @override
  void didUpdateWidget(covariant LobbyCharacter old) {
    super.didUpdateWidget(old);
    if (old.previewKind != widget.previewKind) {
      _yaw = widget.previewKind == 1 ? math.pi : .35;
      _velocity = 0;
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
              previewKind: widget.previewKind)));
  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}
