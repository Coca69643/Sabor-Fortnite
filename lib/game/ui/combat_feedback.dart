import 'dart:math' as math;
import '../../core/theme.dart';
import 'package:flutter/material.dart';
import '../controllers/game_controller.dart';
import '../engine/math3d.dart';

class CombatFeedback extends CustomPainter {
  CombatFeedback(this.game) : super(repaint: game);
  final GameController game;

  final _digits = List<TextPainter>.generate(
      10,
      (i) => TextPainter(
          text: TextSpan(
              text: '$i',
              style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Color(0xffffdf80),
                  shadows: [Shadow(blurRadius: 2, color: Colors.black54)])),
          textDirection: TextDirection.ltr)
        ..layout());

  final _critDigits = List<TextPainter>.generate(
      10,
      (i) => TextPainter(
          text: TextSpan(
              text: '$i',
              style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                  color: Color(0xffff8f32),
                  shadows: [Shadow(blurRadius: 3, color: Colors.black87)])),
          textDirection: TextDirection.ltr)
        ..layout());

  @override
  void paint(Canvas canvas, Size size) {
    final camera = game.camera;
    final focal = size.height * camera.focalScale;
    final center = Offset(size.width * .5, size.height * .5);

    // 1. Mid-range enemy health & shield bars (<= 38m, recently damaged or aimed at).
    for (final bot in game.world.bots) {
      if (!bot.alive) continue;
      final dist = horizontalDistance(bot.position, game.world.player.position);
      if (dist > 38) continue;
      final headView = camera.toView(bot.position + const Vec3(0, 2.28, 0));
      if (headView.z < .4) continue;
      final sx = center.dx + headView.x * focal / headView.z;
      final sy = center.dy - headView.y * focal / headView.z;
      if (sx < 24 || sx > size.width - 24 || sy < 16 || sy > size.height - 24) {
        continue;
      }
      final nearReticle =
          (sx - center.dx).abs() < 82 && (sy - center.dy).abs() < 82;
      if (bot.hurtRemaining <= -1.2 && !nearReticle) continue;
      if (!game.world.hasClearLineOfSight(
          camera.position, bot.position + const Vec3(0, 1.3, 0))) {
        continue;
      }
      const w = 44.0, h = 5.0;
      final bg = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(sx, sy), width: w + 2, height: bot.shield > 0 ? 10 : 6),
          const Radius.circular(3));
      canvas.drawRRect(bg, Paint()..color = const Color(0xAA0A1219));
      final hpRatio = (bot.health / 100.0).clamp(0.0, 1.0);
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromLTWH(sx - w / 2, sy - (bot.shield > 0 ? 0.5 : 2.5), w * hpRatio, h - 1),
              const Radius.circular(2)),
          Paint()..color = const Color(0xFFFF5A52));
      if (bot.shield > 0) {
        final shRatio = (bot.shield / 100.0).clamp(0.0, 1.0);
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromLTWH(sx - w / 2, sy - 4.2, w * shRatio, 3.0),
                const Radius.circular(2)),
            Paint()..color = const Color(0xFF4AD4FF));
      }
    }

    // 2. Floating damage numbers.
    for (var i = 0; i < game.effects.numbers.length; i++) {
      final number = game.effects.numbers[i];
      var amount = number.amount.clamp(0, 999);
      final anchor = camera.toView(number.position);
      if (anchor.z < .2) continue;
      var x = center.dx + anchor.x * focal / anchor.z - 10;
      final y = center.dy - anchor.y * focal / anchor.z;
      if (x < 0 || x > size.width - 34 || y < 0 || y > size.height - 22) {
        continue;
      }
      final glyphs = number.critical ? _critDigits : _digits;
      var started = false;
      for (final divisor in const [100, 10, 1]) {
        final digit = amount ~/ divisor;
        if (digit > 0 || divisor == 1 || started) {
          started = true;
          glyphs[digit].paint(canvas, Offset(x, y));
          x += number.critical ? 11.5 : 10;
        }
        amount %= divisor;
      }
    }

    // 3. Visual sound ring indicator (shots, footsteps, chests).
    final ringRadius = size.height * .285;
    for (var i = 0; i < game.soundCues.length; i++) {
      final cue = game.soundCues[i];
      final az = math.atan2(
          cue.position.x - game.world.player.position.x,
          cue.position.z - game.world.player.position.z);
      final angle = wrapAngle(az - game.world.player.yaw) - math.pi / 2;
      final alpha = (cue.remaining * 1.6).clamp(0.15, 0.78).toDouble();
      final color = switch (cue.kind) {
        SoundCueKind.shot => Color.fromRGBO(255, 118, 66, alpha),
        SoundCueKind.step => Color.fromRGBO(225, 242, 255, alpha * 0.85),
        SoundCueKind.chest => Color.fromRGBO(255, 214, 92, alpha * 0.85),
      };
      final sweep = cue.kind == SoundCueKind.shot ? 0.36 : 0.24;
      final arcPaint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = cue.kind == SoundCueKind.shot ? 4.0 : 3.0;
      canvas.drawArc(
          Rect.fromCircle(center: center, radius: ringRadius),
          angle - sweep * .5,
          sweep,
          false,
          arcPaint);
    }

    // 4. Crosshair hitmarker / headshot / elimination confirmation.
    if (game.hitMarker > 0 || game.killMarker > 0) {
      final kill = game.killMarker > 0;
      final crit = game.headshotMarker;
      final alpha = math
          .max(game.hitMarker / .26, game.killMarker / .42)
          .clamp(0.0, 1.0)
          .toDouble();
      final hitPaint = Paint()
        ..color = (kill
                ? const Color(0xFFFF4655)
                : crit
                    ? const Color(0xFFFFB838)
                    : Colors.white)
            .withValues(alpha: alpha)
        ..strokeWidth = kill || crit ? 2.6 : 2.0
        ..strokeCap = StrokeCap.round;
      final inner = kill ? 5.0 : 4.5;
      final outer = kill ? 13.5 : (crit ? 11.5 : 9.5);
      for (final sx in const [-1.0, 1.0]) {
        for (final sy in const [-1.0, 1.0]) {
          canvas.drawLine(
            center + Offset(sx * inner, sy * inner),
            center + Offset(sx * outer, sy * outer),
            hitPaint,
          );
        }
      }
    }

    // 5. Peripheral damage screen flash + directional attacker arrow.
    if (game.damageFlash > 0) {
      final flashAlpha = (game.damageFlash * 0.34).clamp(0.0, 0.28).toDouble();
      final edgeColor = game.lastHitWasShield
          ? Color.fromRGBO(66, 212, 255, flashAlpha)
          : Color.fromRGBO(255, 58, 72, flashAlpha);
      final borderPaint = Paint()
        ..color = edgeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 18;
      canvas.drawRect(Offset.zero & size, borderPaint);
    }
    if (game.directionalHit <= 0) return;
    final angle =
        wrapAngle(game.damageDirection - game.world.player.yaw) - math.pi / 2;
    final hitAlpha = game.directionalHit.clamp(0.0, .78).toDouble();
    final hitColor = game.lastHitWasShield
        ? Color.fromRGBO(74, 218, 255, hitAlpha)
        : Color.fromRGBO(255, 78, 88, hitAlpha);
    final arcPaint = Paint()
      ..color = hitColor
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 5.5;
    final rad = size.height * .225;
    canvas.drawArc(Rect.fromCircle(center: center, radius: rad), angle - .36,
        .72, false, arcPaint);
    // Directional arrow tip pointing straight toward shooter azimuth.
    final tip = center + Offset(math.cos(angle), math.sin(angle)) * (rad + 11);
    final left = center +
        Offset(math.cos(angle - .09), math.sin(angle - .09)) * (rad + 2);
    final right = center +
        Offset(math.cos(angle + .09), math.sin(angle + .09)) * (rad + 2);
    canvas.drawPath(
        Path()..addPolygon([tip, left, right], true), Paint()..color = hitColor);
  }

  void dispose() {
    for (final digit in _digits) {
      digit.dispose();
    }
    for (final digit in _critDigits) {
      digit.dispose();
    }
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
      ..color = Colors.white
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
