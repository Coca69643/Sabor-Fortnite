import 'package:flutter/material.dart';
import 'theme.dart';

class BevelClip extends CustomClipper<Path> {
  const BevelClip({this.cut = 10});
  final double cut;
  @override
  Path getClip(Size size) => Path()
    ..addPolygon([
      Offset(cut, 0),
      Offset(size.width, 0),
      Offset(size.width, size.height - cut),
      Offset(size.width - cut, size.height),
      Offset(0, size.height),
      Offset(0, cut),
    ], true);
  @override
  bool shouldReclip(covariant BevelClip oldClipper) => oldClipper.cut != cut;
}

class BevelPanel extends StatelessWidget {
  const BevelPanel(
      {super.key,
      required this.child,
      this.color = GameColors.panel,
      this.padding = const EdgeInsets.all(14)});
  final Widget child;
  final Color color;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => ClipPath(
      clipper: const BevelClip(),
      child: DecoratedBox(
          decoration: BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color.lerp(color, GameColors.blue, .10)!, color]),
              border: Border.all(color: Colors.white12)),
          child: Padding(padding: padding, child: child)));
}

class GameButton extends StatefulWidget {
  const GameButton(
      {super.key,
      required this.label,
      required this.onTap,
      this.icon,
      this.primary = false,
      this.selected = false,
      this.compact = false});
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool primary, selected, compact;
  @override
  State<GameButton> createState() => _GameButtonState();
}

class _GameButtonState extends State<GameButton> {
  bool _pressed = false;
  @override
  Widget build(BuildContext context) {
    final bright = widget.primary || widget.selected;
    final first = widget.primary
        ? GameColors.yellow
        : widget.selected
            ? const Color(0xFF3598B3)
            : const Color(0xF0273B5F);
    return Semantics(
        button: true,
        label: widget.label,
        enabled: widget.onTap != null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: widget.onTap == null
              ? null
              : (_) => setState(() => _pressed = true),
          onTapUp: widget.onTap == null
              ? null
              : (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _pressed ? .96 : 1,
            duration: const Duration(milliseconds: 90),
            child: Opacity(
                opacity: widget.onTap == null ? .45 : 1,
                child: ClipPath(
                    clipper: const BevelClip(cut: 8),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                          horizontal: widget.compact ? 10 : 16,
                          vertical: widget.compact ? 9 : 12),
                      decoration: BoxDecoration(
                          gradient: LinearGradient(colors: [
                            first,
                            Color.lerp(first, Colors.black, .24)!
                          ]),
                          border: Border(
                              bottom: BorderSide(
                                  color:
                                      bright ? Colors.white54 : Colors.white12,
                                  width: 2))),
                      child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (widget.icon != null) ...[
                              Icon(widget.icon,
                                  color: widget.primary
                                      ? GameColors.ink
                                      : Colors.white,
                                  size: 19),
                              const SizedBox(width: 7)
                            ],
                            Flexible(
                                child: Text(widget.label,
                                    maxLines: 2,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontStyle: widget.primary
                                            ? FontStyle.italic
                                            : FontStyle.normal,
                                        letterSpacing: 1,
                                        fontSize: widget.primary
                                            ? 21
                                            : widget.compact
                                                ? 12
                                                : 15,
                                        color: widget.primary
                                            ? GameColors.ink
                                            : Colors.white))),
                          ]),
                    ))),
          ),
        ));
  }
}
