import 'dart:math' as math;
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../../core/profile/player_profile.dart';
import '../engine/camera.dart';
import '../engine/math3d.dart';
import '../animation/buffered_actor.dart';
import '../engine/culling.dart';
import '../engine/frame_buffers.dart';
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
      : model = BufferedActor(actor),
        super(repaint: Listenable.merge([clock, resources]));
  final Actor actor;
  final ValueNotifier<double> clock;
  final RenderResources resources;
  final BufferedActor model;
  final CullPipeline cull = CullPipeline();
  final FrameBuffers buffer = FrameBuffers(capacity: 2400);
  final UploadPage upload = UploadPage();
  final GameCamera camera =
      GameCamera(const Vec3(0, 1.05, -3.25), 0, -.015, focalScale: .98);
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    cull.prepare(camera, size.width, size.height);
    model.update(actor);
    buffer.reset();
    buffer.project(
        model.output, cull, size.width, size.height, size.height * .98);
    upload.draw(buffer, canvas, resources);
  }

  @override
  bool shouldRepaint(covariant _CharacterPainter oldDelegate) =>
      oldDelegate.actor != actor || oldDelegate.resources != resources;
}
