import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../controllers/game_controller.dart';
import 'camera.dart';
import 'math3d.dart';
import 'mesh.dart';

class _ProjectedFace {
  const _ProjectedFace(this.points, this.depth, this.color);
  final List<Offset> points;
  final double depth;
  final Color color;
}

/// CPU flat-shaded 3D, perspective projected into Flutter's GPU-backed Canvas.
/// Static world geometry is cached; near-plane clipping prevents exploding
/// polygons. Painter's algorithm is deliberately used instead of a z-buffer.
class WorldRenderer extends CustomPainter {
  WorldRenderer(this.game) : super(repaint: game) {
    _terrain = _makeTerrain();
  }
  final GameController game;
  late final List<Face3> _terrain;
  final Map<Object, List<Face3>> _staticMeshes = {};
  final Paint _paint = Paint()..isAntiAlias = false;
  static const near = 0.18;

  List<Face3> _makeTerrain() {
    final faces = <Face3>[];
    final random = math.Random(4);
    for (var x = -90; x < 90; x += 9) {
      for (var z = -90; z < 90; z += 9) {
        faces.add(
          Face3(
            [
              Vec3(x.toDouble(), -0.03, z.toDouble()),
              Vec3(x + 9.0, -0.03, z.toDouble()),
              Vec3(x + 9.0, -0.03, z + 9.0),
              Vec3(x.toDouble(), -0.03, z + 9.0),
            ],
            Meshes.shade(
              const Color(0xFF70B981),
              0.94 + random.nextDouble() * 0.12,
            ),
          ),
        );
      }
    }
    for (var i = 0; i < 24; i++) {
      final angle = i * math.pi * 2 / 24;
      faces.addAll(
        Meshes.cone(
          Vec3(math.sin(angle) * 115, -1, math.cos(angle) * 115),
          22,
          12 + random.nextDouble() * 19,
          const Color(0xFF86B8AB),
          sides: 5,
        ),
      );
    }
    return faces;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final sky = Rect.fromLTWH(0, 0, size.width, size.height);
    _paint.shader = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xFF74C8E8), Color(0xFFC6EFE1)],
    ).createShader(sky);
    canvas.drawRect(sky, _paint);
    _paint.shader = null;
    final camera = game.camera;
    final focal = size.height * 0.94;
    final faces = <_ProjectedFace>[];
    final meshes = <Face3>[..._terrain];
    final world = game.world;
    for (final o in world.obstacles) {
      if (horizontalDistance(o.position, camera.position) > 87) continue;
      meshes.addAll(_staticMeshes.putIfAbsent(o, () => Meshes.obstacle(o)));
    }
    meshes.addAll(
      Meshes.actor(
        world.player,
        time: world.elapsed,
        moving: game.movement.distance > 0.1,
      ),
    );
    for (final bot in world.bots) {
      if (!bot.alive ||
          horizontalDistance(bot.position, camera.position) > 75) {
        continue;
      }
      meshes.addAll(
        Meshes.actor(
          bot,
          enemy: true,
          time: world.elapsed + bot.id,
          moving: true,
        ),
      );
    }
    for (final loot in world.loot) {
      if (loot.collected ||
          horizontalDistance(loot.position, camera.position) > 55) {
        continue;
      }
      final color = Meshes.lootColor(loot.kind);
      final base = loot.position +
          Vec3(0, 0.35 + math.sin(world.elapsed * 2.5) * 0.12, 0);
      meshes.addAll(
        Meshes.box(
          base,
          const Vec3(0.65, 0.65, 0.65),
          color,
          yaw: world.elapsed * 0.6,
        ),
      );
      meshes.addAll(
        Meshes.box(loot.position, const Vec3(0.85, 0.08, 0.85), color),
      );
    }
    if (game.building) {
      meshes.addAll(
        Meshes.obstacle(
          game.buildPreview,
          overrideColor: game.canBuild && game.validBuild
              ? const Color(0x884DE7FF)
              : const Color(0x99FF635F),
        ),
      );
    }
    // Faceted translucent storm wall, sorted together with the scene.
    final r = world.stormRadius;
    for (var i = 0; i < 64; i++) {
      final a = i * math.pi * 2 / 64;
      final b = (i + 1) * math.pi * 2 / 64;
      final p = Vec3(math.sin(a) * r, 0, math.cos(a) * r);
      final q = Vec3(math.sin(b) * r, 0, math.cos(b) * r);
      meshes.add(
        Face3([
          p,
          q,
          q + const Vec3(0, 20, 0),
          p + const Vec3(0, 20, 0),
        ], i.isEven ? const Color(0x586659EF) : const Color(0x444DA4FF)),
      );
    }
    for (final face in meshes) {
      _project(face, camera, size, focal, faces);
    }
    faces.sort((a, b) => b.depth.compareTo(a.depth));
    for (final face in faces) {
      final path = Path()..addPolygon(face.points, true);
      _paint.color = face.color;
      _paint.style = PaintingStyle.fill;
      canvas.drawPath(path, _paint);
    }
    _paint.isAntiAlias = true;
    for (final tracer in world.tracers) {
      var start = camera.toView(tracer.start);
      var end = camera.toView(tracer.end);
      if (start.z < near && end.z < near) continue;
      if (start.z < near) start = _intersection(start, end);
      if (end.z < near) end = _intersection(end, start);
      _paint
        ..color =
            tracer.enemy ? const Color(0xFFFF8E7E) : const Color(0xFFFFEEA4)
        ..strokeWidth = tracer.enemy ? 1.6 : 2.5;
      canvas.drawLine(
        _screen(start, size, focal),
        _screen(end, size, focal),
        _paint,
      );
    }
    _paint.isAntiAlias = false;
    if (game.outsideStorm) {
      _paint.color = const Color(0x386F37E5);
      canvas.drawRect(sky, _paint);
    }
  }

  Offset _screen(Vec3 p, Size size, double focal) => Offset(
        size.width / 2 + p.x * focal / p.z,
        size.height / 2 - p.y * focal / p.z,
      );

  Vec3 _intersection(Vec3 a, Vec3 b) =>
      a + (b - a) * ((near - a.z) / (b.z - a.z));

  void _project(
    Face3 face,
    GameCamera camera,
    Size size,
    double focal,
    List<_ProjectedFace> result,
  ) {
    final vertices = face.vertices.map(camera.toView).toList(growable: false);
    final clipped = <Vec3>[];
    for (var i = 0; i < vertices.length; i++) {
      final a = vertices[i];
      final b = vertices[(i + 1) % vertices.length];
      if (a.z >= near) clipped.add(a);
      if ((a.z >= near) != (b.z >= near)) clipped.add(_intersection(a, b));
    }
    if (clipped.length < 3) return;
    final points =
        clipped.map((v) => _screen(v, size, focal)).toList(growable: false);
    if (points.every((p) => p.dx < 0) ||
        points.every((p) => p.dx > size.width) ||
        points.every((p) => p.dy < 0) ||
        points.every((p) => p.dy > size.height)) {
      return;
    }
    final depth =
        clipped.fold<double>(0, (sum, v) => sum + v.z) / clipped.length;
    // Fog is applied only to opaque geometry; storm/preview retain translucency.
    var color = face.color;
    if (color.a == 1) {
      color = Color.lerp(
        color,
        const Color(0xFFB2D5C7),
        ((depth - 35) / 140).clamp(0.0, 0.65).toDouble(),
      )!;
    }
    result.add(_ProjectedFace(points, depth, color));
  }

  @override
  bool shouldRepaint(covariant WorldRenderer oldDelegate) =>
      oldDelegate.game != game;
}
