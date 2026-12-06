import 'dart:math' as math;
import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../../core/profile/player_profile.dart';
import '../engine/camera.dart';
import '../engine/math3d.dart';
import '../engine/mesh.dart';
import '../engine/render_resources.dart';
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
  final _resources = RenderResources();
  @override
  void initState() {
    super.initState();
    unawaited(_resources.load());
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
          child: CustomPaint(
              painter: _CharacterPainter(_actor, _clock, _resources))));
  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    _resources.dispose();
    super.dispose();
  }
}

class _CharacterPainter extends CustomPainter {
  _CharacterPainter(this.actor, this.clock, this.resources)
      : super(repaint: Listenable.merge([clock, resources]));
  final RenderResources resources;
  final Actor actor;
  final ValueNotifier<double> clock;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint()..isAntiAlias = true;
    final center = Offset(size.width / 2, size.height * .83);
    // A flat ochre staging pad, no halo, emissive rim or neon backdrop.
    paint.color = const Color(0xFFCCBB95);
    canvas.drawOval(
        Rect.fromCenter(center: center, width: size.width * .72, height: 28),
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
      final color = Meshes.shade(
          face.color,
          .75 +
              math.max(0, normal.dot(const Vec3(-.4, .8, -.5).normalized)) *
                  .4);
      paint
        ..shader = resources.shader(face.material)
        ..color = Colors.white
        ..filterQuality = FilterQuality.low;
      final vertices = ui.Vertices(ui.VertexMode.triangleFan, points,
          textureCoordinates:
              face.textureUV.map((uv) => uv * 128).toList(growable: false),
          colors: List.filled(points.length, color));
      canvas.drawVertices(vertices, BlendMode.modulate, paint);
      vertices.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant _CharacterPainter oldDelegate) =>
      oldDelegate.actor != actor;
}
