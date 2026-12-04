import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../controllers/game_controller.dart';
import '../engine/math3d.dart';

class Radar extends CustomPainter {
  Radar(this.game);
  final GameController game;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final scale = size.width / 164;
    final paint = Paint()..color = const Color(0xDB243F52);
    canvas.drawCircle(center, size.width / 2, paint);
    canvas.save();
    canvas.clipPath(Path()..addOval(Offset.zero & size));
    paint
      ..color = const Color(0xFF6EBC92)
      ..strokeWidth = 0.5;
    for (var i = 1; i < 4; i++) {
      canvas.drawLine(
        Offset(size.width * i / 4, 0),
        Offset(size.width * i / 4, size.height),
        paint,
      );
      canvas.drawLine(
        Offset(0, size.height * i / 4),
        Offset(size.width, size.height * i / 4),
        paint,
      );
    }
    Offset point(Vec3 p) => center + Offset(p.x * scale, -p.z * scale);
    paint
      ..color = const Color(0xA09B83FF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawCircle(center, game.world.stormRadius * scale, paint);
    paint.style = PaintingStyle.fill;
    for (final bot in game.world.bots) {
      if (!bot.alive) continue;
      paint.color = const Color(0xFFFF8B7B);
      canvas.drawCircle(point(bot.position), 2.4, paint);
    }
    final player = game.world.player;
    final p = point(player.position);
    final angle = player.yaw;
    final forward = Offset(math.sin(angle), -math.cos(angle));
    final right = Offset(math.cos(angle), math.sin(angle));
    paint.color = Colors.white;
    canvas.drawPath(
      Path()
        ..addPolygon([
          p + forward * 6,
          p - forward * 4 + right * 4,
          p - forward * 4 - right * 4,
        ], true),
      paint,
    );
    canvas.restore();
    paint
      ..style = PaintingStyle.stroke
      ..color = Colors.white54
      ..strokeWidth = 1.5;
    canvas.drawCircle(center, size.width / 2 - 1, paint);
    final text = TextPainter(
      text: const TextSpan(
        text: 'N',
        style: TextStyle(
          color: Colors.white,
          fontSize: 9,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(canvas, Offset(center.dx - text.width / 2, 3));
  }

  @override
  bool shouldRepaint(covariant Radar oldDelegate) => true;
}
