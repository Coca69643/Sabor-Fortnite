import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../controllers/game_controller.dart';
import '../engine/math3d.dart';
import '../engine/world.dart';
import '../engine/island_pois.dart';

class Radar extends CustomPainter {
  Radar(this.game);
  final GameController game;
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final scale = size.width / 328;
    final paint = Paint()..color = const Color(0xE6DED9BE);
    final circle = Path()..addOval(Offset.zero & size);
    canvas.save();
    canvas.clipPath(circle);
    canvas.drawRect(Offset.zero & size, paint);
    for (var x = -160; x < 160; x += 20) {
      for (var z = -160; z < 160; z += 20) {
        final height = GameWorld.terrainHeight(x.toDouble(), z.toDouble());
        paint.color = Color.lerp(const Color(0xFF7C9558),
            const Color(0xFFB2BD8D), (height / 3).clamp(0.0, 1.0).toDouble())!;
        canvas.drawRect(
            Rect.fromLTWH(center.dx + x * scale, center.dy - z * scale,
                20 * scale, 20 * scale),
            paint);
      }
    }
    Offset point(Vec3 p) => center + Offset(p.x * scale, -p.z * scale);
    for (var i = 0; i < IslandPois.centers.length; i++) {
      paint.color = const Color(0xFFD8C69D);
      canvas.drawCircle(point(IslandPois.centers[i]), 3, paint);
    }
    for (final o in game.world.obstacles) {
      paint.color = o.built ? const Color(0xFFFFD77C) : const Color(0xFF706D57);
      canvas.drawCircle(
          point(o.position), math.max(1.0, o.size.x * scale * .5), paint);
    }
    final r = game.world.stormRadius * scale;
    final outside = Path.combine(PathOperation.difference, circle,
        Path()..addOval(Rect.fromCircle(center: center, radius: r)));
    paint.color = const Color(0x66939E94);
    canvas.drawPath(outside, paint);
    paint
      ..color = const Color(0xFF7E8B85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawCircle(center, r, paint);
    paint.style = PaintingStyle.fill;
    for (final bot in game.world.bots) {
      if (!bot.alive) continue;
      paint.color = const Color(0xFFB86E49);
      canvas.drawCircle(point(bot.position), 2, paint);
    }
    final player = game.world.player;
    final p = point(player.position);
    final forward = Offset(math.sin(player.yaw), -math.cos(player.yaw));
    final right = Offset(math.cos(player.yaw), math.sin(player.yaw));
    paint.color = Colors.white;
    canvas.drawPath(
        Path()
          ..addPolygon([
            p + forward * 6,
            p - forward * 4 + right * 4,
            p - forward * 4 - right * 4
          ], true),
        paint);
    canvas.restore();
    paint
      ..style = PaintingStyle.stroke
      ..color = Colors.white70
      ..strokeWidth = 1.5;
    canvas.drawCircle(center, size.width / 2 - 1, paint);
  }

  @override
  bool shouldRepaint(covariant Radar oldDelegate) => true;
}
