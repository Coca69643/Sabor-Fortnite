import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../../core/theme.dart';

class VirtualJoystick extends StatefulWidget {
  const VirtualJoystick({
    super.key,
    required this.onChanged,
    this.onDoubleTap,
    this.autoRun = false,
  });
  final ValueChanged<Offset> onChanged;
  final VoidCallback? onDoubleTap;
  final bool autoRun;

  @override
  State<VirtualJoystick> createState() => _VirtualJoystickState();
}

class _VirtualJoystickState extends State<VirtualJoystick> {
  int? _pointer;
  Offset _offset = Offset.zero;
  int _lastDownEpochMs = 0;

  void _move(Offset point) {
    final delta = (point - const Offset(65, 65)) / 45;
    final value = delta.distance > 1 ? delta / delta.distance : delta;
    setState(() => _offset = value);
    widget.onChanged(value);
  }

  void _release() {
    _pointer = null;
    setState(() => _offset = Offset.zero);
    widget.onChanged(Offset.zero);
  }

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          if (_pointer != null) return;
          final now = DateTime.now().millisecondsSinceEpoch;
          if (now - _lastDownEpochMs < 320) {
            widget.onDoubleTap?.call();
            _lastDownEpochMs = 0;
          } else {
            _lastDownEpochMs = now;
          }
          _pointer = e.pointer;
          _move(e.localPosition);
        },
        onPointerMove: (e) {
          if (_pointer == e.pointer) _move(e.localPosition);
        },
        onPointerUp: (e) {
          if (_pointer == e.pointer) _release();
        },
        onPointerCancel: (e) {
          if (_pointer == e.pointer) _release();
        },
        child: SizedBox(
          width: 130,
          height: 130,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: 118,
                height: 118,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.autoRun
                      ? const Color(0x88E9C96D)
                      : const Color(0x66EDE8D6),
                  border: Border.all(
                      color: widget.autoRun
                          ? GameColors.yellow
                          : const Color(0x6651654D),
                      width: 2),
                ),
              ),
              Icon(
                widget.autoRun ? Icons.keyboard_double_arrow_up : Icons.add,
                color: const Color(0x8851654D),
                size: 36,
              ),
              Transform.translate(
                offset: (widget.autoRun && _offset == Offset.zero
                        ? const Offset(0, -0.75)
                        : _offset) *
                    36,
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.autoRun
                        ? GameColors.yellow
                        : const Color(0xCCDAD3B7),
                    border:
                        Border.all(color: const Color(0x9951654D), width: 2),
                  ),
                  child: const Icon(
                    Icons.keyboard_arrow_up_rounded,
                    color: GameColors.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}

class TouchAction extends StatefulWidget {
  const TouchAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onDown,
    this.onUp,
    this.size = 54,
    this.primary = false,
    this.active = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback onDown;
  final VoidCallback? onUp;
  final double size;
  final bool primary;
  final bool active;

  @override
  State<TouchAction> createState() => _TouchActionState();
}

class _TouchActionState extends State<TouchAction> {
  int? _pointer;
  @override
  Widget build(BuildContext context) {
    final selected = _pointer != null || widget.active;
    final screen = MediaQuery.sizeOf(context);
    final hudScale =
        math.min(screen.height / 420, screen.width / 780).clamp(.5, 1.6);
    // HUD uses a scaled design canvas; preserve at least 44 logical px on glass.
    final touchSize = math.max(widget.size, 44 / hudScale);
    return Semantics(
      label: widget.label,
      button: true,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          if (_pointer != null) return;
          setState(() => _pointer = e.pointer);
          widget.onDown();
        },
        onPointerUp: (e) => _release(e.pointer),
        onPointerCancel: (e) => _release(e.pointer),
        child: Container(
          width: touchSize,
          height: touchSize,
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.primary
                  ? GameColors.yellow
                  : selected
                      ? const Color(0xE6D7C99E)
                      : const Color(0xCCEDE8D6),
              border: Border.all(
                  color: selected ? GameColors.yellow : const Color(0x66394D46),
                  width: selected ? 1.6 : 1.0)),
          child:
              Icon(widget.icon, size: widget.size * .44, color: GameColors.ink),
        ),
      ),
    );
  }

  void _release(int pointer) {
    if (_pointer != pointer) return;
    setState(() => _pointer = null);
    widget.onUp?.call();
  }
}
