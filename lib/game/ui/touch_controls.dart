import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';

class VirtualJoystick extends StatefulWidget {
  const VirtualJoystick({super.key, required this.onChanged});
  final ValueChanged<Offset> onChanged;

  @override
  State<VirtualJoystick> createState() => _VirtualJoystickState();
}

class _VirtualJoystickState extends State<VirtualJoystick> {
  int? _pointer;
  Offset _offset = Offset.zero;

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
                  color: Colors.white.withValues(alpha: 0.07),
                  border: Border.all(color: Colors.white30, width: 2),
                ),
              ),
              const Icon(Icons.add, color: Colors.white24, size: 40),
              Transform.translate(
                offset: _offset * 36,
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.32),
                    border: Border.all(color: Colors.white70, width: 2),
                  ),
                  child: const Icon(
                    Icons.keyboard_arrow_up_rounded,
                    color: Colors.white,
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
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipPath(
                clipper: const BevelClip(cut: 12),
                child: Container(
                    width: widget.size,
                    height: widget.size,
                    decoration: BoxDecoration(
                        gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: widget.primary
                                ? [GameColors.yellow, const Color(0xFFE6A844)]
                                : selected
                                    ? [
                                        const Color(0xDD47B9CF),
                                        const Color(0xEE34658C)
                                      ]
                                    : [
                                        const Color(0xAA334B71),
                                        const Color(0xDD192D4B)
                                      ]),
                        border: Border.all(
                            color: widget.primary
                                ? const Color(0xFFFFEFBF)
                                : Colors.white38,
                            width: 1.5)),
                    child: Icon(widget.icon,
                        size: widget.size * .45,
                        color:
                            widget.primary ? GameColors.ink : Colors.white))),
            const SizedBox(height: 4),
            Text(
              widget.label,
              style: const TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w800,
                letterSpacing: 1,
                shadows: [Shadow(blurRadius: 4)],
              ),
            ),
          ],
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
