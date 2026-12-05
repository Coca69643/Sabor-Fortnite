import 'dart:math' as math;
import '../../core/theme.dart';
import 'package:flutter/material.dart';
import '../controllers/game_controller.dart';
import '../engine/math3d.dart';

class CombatFeedback extends CustomPainter {
  CombatFeedback(this.game) : super(repaint: game);
  final GameController game;
  @override
  void paint(Canvas canvas, Size size) {
    if (game.directionalHit <= 0) return;
    final angle =
        wrapAngle(game.damageDirection - game.world.player.yaw) - math.pi / 2;
    final paint = Paint()
      ..color = Color.fromRGBO(
          255, 91, 99, game.directionalHit.clamp(0.0, .65).toDouble())
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 5;
    canvas.drawArc(
        Rect.fromCircle(
            center: Offset(size.width / 2, size.height / 2),
            radius: size.height * .23),
        angle - .4,
        .8,
        false,
        paint);
  }

  @override
  bool shouldRepaint(covariant CombatFeedback oldDelegate) =>
      oldDelegate.game != game;
}

class Compass extends CustomPainter {
  Compass(this.game) : super(repaint: game);
  final GameController game;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final paint = Paint()
      ..color = GameColors.ink
      ..strokeWidth = 1;
    for (var degree = 0; degree < 360; degree += 15) {
      final diff = wrapAngle(degree * math.pi / 180 - game.world.player.yaw);
      final x = size.width / 2 + diff * size.width / 2.0;
      if (x < 0 || x > size.width) continue;
      final cardinal = degree % 90 == 0;
      canvas.drawLine(Offset(x, size.height - 4),
          Offset(x, size.height - (cardinal ? 10 : 7)), paint);
      if (degree % 45 == 0) {
        final label =
            cardinal ? const ['N', 'L', 'S', 'O'][degree ~/ 90] : '$degree';
        final text = TextPainter(
            text: TextSpan(
                text: label,
                style: TextStyle(
                    fontFamily: 'Rajdhani',
                    fontSize: cardinal ? 12 : 8,
                    fontWeight: FontWeight.w700,
                    color: GameColors.ink)),
            textDirection: TextDirection.ltr)
          ..layout();
        text.paint(canvas, Offset(x - text.width / 2, 0));
      }
    }
    paint.color = const Color(0xFFFFD875);
    canvas.drawPath(
        Path()
          ..addPolygon([
            Offset(size.width / 2 - 3, 0),
            Offset(size.width / 2 + 3, 0),
            Offset(size.width / 2, 5)
          ], true),
        paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant Compass oldDelegate) => oldDelegate.game != game;
}
