import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../../core/profile/player_profile.dart';
import '../engine/camera.dart';
import '../engine/math3d.dart';
import '../engine/mesh.dart';
import '../entities/entities.dart';
import '../fsm/player_fsm.dart';

class LobbyCharacter extends StatefulWidget {
  const LobbyCharacter({super.key, required this.appearance});
  final Appearance appearance;
  @override
  State<LobbyCharacter> createState() => _LobbyCharacterState();
}

class _LobbyCharacterState extends State<LobbyCharacter>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  late final Actor _actor;
  final _clock = ValueNotifier<double>(0);
  double _last = 0;
  @override
  void initState() {
    super.initState();
    _actor = Actor(Vec3.zero, yaw: math.pi + .35)
      ..appearance = widget.appearance;
    _ticker = createTicker((elapsed) {
      final time = elapsed.inMicroseconds / 1000000;
      final dt = (time - _last).clamp(0.0, .05).toDouble();
      _last = time;
      _actor.pose.update(
          dt: dt,
          time: time,
          speed: 0,
          grounded: true,
          turn: 0,
          state: PlayerState.idle);
      _clock.value = time;
    })
      ..start();
  }

  @override
  Widget build(BuildContext context) => Semantics(
      label: 'Girar personagem',
      child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanUpdate: (e) => _actor.yaw += e.delta.dx * .012,
          child: CustomPaint(painter: _CharacterPainter(_actor, _clock))));
  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }
}

class _CharacterPainter extends CustomPainter {
  _CharacterPainter(this.actor, this.clock) : super(repaint: clock);
  final Actor actor;
  final ValueNotifier<double> clock;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint()..isAntiAlias = true;
    final center = Offset(size.width / 2, size.height * .83);
    paint.shader =
        RadialGradient(colors: const [Color(0x9954DEFF), Color(0x00225192)])
            .createShader(Rect.fromCircle(
                center: Offset(size.width / 2, size.height * .4),
                radius: size.height * .65));
    canvas.drawRect(Offset.zero & size, paint);
    paint.shader = null;
    paint.color = const Color(0x8838659D);
    canvas.drawOval(
        Rect.fromCenter(center: center, width: size.width * .84, height: 42),
        paint);
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = const Color(0xFF80EAF8);
    canvas.drawOval(
        Rect.fromCenter(center: center, width: size.width * .78, height: 35),
        paint);
    paint
      ..style = PaintingStyle.fill
      ..color = const Color(0x770A1835);
    canvas.drawOval(
        Rect.fromCenter(center: center, width: size.width * .45, height: 15),
        paint);
    final cam = GameCamera(const Vec3(0, 1.05, -3.25), 0, -.015);
    final faces = Meshes.actor(actor, time: clock.value);
    faces.sort((a, b) => cam
        .toView(b.vertices.first)
        .z
        .compareTo(cam.toView(a.vertices.first).z));
    final focal = size.height * .98;
    for (final face in faces) {
      final points = face.vertices.map((p) {
        final v = cam.toView(p);
        return Offset(size.width / 2 + v.x * focal / v.z,
            size.height * .49 - v.y * focal / v.z);
      }).toList();
      final normal = (face.vertices[1] - face.vertices[0])
              .cross(face.vertices[2] - face.vertices[0])
              .normalized *
          -1;
      paint.color = Meshes.shade(
          face.color,
          .75 +
              math.max(0, normal.dot(const Vec3(-.4, .8, -.5).normalized)) *
                  .4);
      canvas.drawPath(Path()..addPolygon(points, true), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _CharacterPainter oldDelegate) =>
      oldDelegate.actor != actor;
}
