import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../controllers/game_controller.dart';
import '../entities/entities.dart';
import '../../core/profile/player_profile.dart';
import 'world.dart';
import 'camera.dart';
import 'math3d.dart';
import 'mesh.dart';
import 'island_pois.dart';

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
              Vec3(
                  x.toDouble(),
                  GameWorld.terrainHeight(x.toDouble(), z.toDouble()) - .03,
                  z.toDouble()),
              Vec3(
                  x + 9.0,
                  GameWorld.terrainHeight(x + 9.0, z.toDouble()) - .03,
                  z.toDouble()),
              Vec3(x + 9.0, GameWorld.terrainHeight(x + 9.0, z + 9.0) - .03,
                  z + 9.0),
              Vec3(
                  x.toDouble(),
                  GameWorld.terrainHeight(x.toDouble(), z + 9.0) - .03,
                  z + 9.0),
            ],
            Meshes.shade(
              const Color(0xFF7CB79B),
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
      colors: [Color(0xFF526DA9), Color(0xFFB8DCE3)],
    ).createShader(sky);
    canvas.drawRect(sky, _paint);
    _paint.shader = null;
    // Stylized atmospheric cloud banks; horizontal parallax follows yaw.
    _paint.color = const Color(0x45EDF8FF);
    for (var i = 0; i < 7; i++) {
      final x = ((i * size.width / 3 - game.camera.yaw * size.width * .35) %
              (size.width + 260)) -
          130;
      final y = size.height * (.12 + (i % 3) * .07);
      canvas.drawOval(
          Rect.fromCenter(center: Offset(x, y), width: 150, height: 25),
          _paint);
      canvas.drawOval(
          Rect.fromCenter(
              center: Offset(x + 28, y - 12), width: 70, height: 35),
          _paint);
    }
    final camera = game.camera;
    final focal = size.height * camera.focalScale;
    final distanceLimit = switch (game.settings.quality) {
      GraphicsQuality.low => 48.0,
      GraphicsQuality.medium => 70.0,
      GraphicsQuality.high => 87.0
    };
    final faces = <_ProjectedFace>[];
    final meshes = <Face3>[..._terrain];
    final world = game.world;
    _staticMeshes.removeWhere((key, _) => !world.obstacles.contains(key));
    meshes.addAll(IslandPois.scenery(world.elapsed, GameWorld.terrainHeight));
    // Sparse world-space cloud volumes drift independently of camera yaw.
    if (game.settings.quality != GraphicsQuality.low) {
      for (var i = 0; i < 5; i++) {
        final p = Vec3(((i * 37 + world.elapsed * .65) % 180) - 90,
            25.0 + i % 2 * 4, -25.0 + i * 21);
        meshes.addAll(Meshes.ellipsoid(
            p, const Vec3(8, 1.5, 4), const Color(0xAAE3F1FA),
            sides: 6, rings: 2));
      }
    }
    for (final o in world.obstacles) {
      if (horizontalDistance(o.position, camera.position) > distanceLimit) {
        continue;
      }
      meshes.addAll(_staticMeshes.putIfAbsent(o, () => Meshes.obstacle(o)));
      if (game.settings.quality != GraphicsQuality.low) {
        meshes.addAll(_softShadow(o.position, o.size.x * .65, o.size.y));
      }
    }
    meshes.addAll(_softShadow(world.player.position, .6, 2));
    meshes.addAll(
      Meshes.actor(
        world.player,
        time: world.elapsed,
        moving: game.movement.distance > 0.1,
      ),
    );
    for (final bot in world.bots) {
      if ((!bot.alive && bot.dissolve >= 1) ||
          horizontalDistance(bot.position, camera.position) > distanceLimit) {
        continue;
      }
      meshes.addAll(_softShadow(bot.position, .55, 2));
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
      if (horizontalDistance(loot.position, camera.position) >
          distanceLimit * .8) {
        continue;
      }
      if (loot.collected &&
          (loot.openedAt < 0 || world.elapsed - loot.openedAt > 1.2)) {
        continue;
      }
      meshes.addAll(_softShadow(loot.position, .4, .8));
      final weapon =
          loot.kind == LootKind.weapon || loot.kind == LootKind.chest;
      final color = weapon
          ? Meshes.rarityColor(loot.rarity)
          : Meshes.lootColor(loot.kind);
      final base =
          loot.position + Vec3(0, .35 + math.sin(world.elapsed * 2.5) * .08, 0);
      if (loot.kind == LootKind.chest) {
        meshes.addAll(
            Meshes.armor(loot.position, 1.1, .55, .8, const Color(0xFF7755A8)));
        final open = loot.collected
            ? ((world.elapsed - loot.openedAt) * 2).clamp(0.0, 1.0).toDouble()
            : 0.0;
        meshes.addAll(Meshes.ellipsoid(
            loot.position + Vec3(0, .6 + open * .5, -open * .25),
            const Vec3(.58, .25, .44),
            color,
            sides: 6,
            rings: 2));
        meshes.addAll(Meshes.box(loot.position + const Vec3(0, .28, .42),
            const Vec3(.15, .2, .05), color));
      } else if (loot.kind == LootKind.weapon) {
        meshes.addAll(Meshes.box(base, const Vec3(.18, .2, 1), color,
            yaw: world.elapsed * .5));
        meshes.addAll(Meshes.box(base + const Vec3(0, -.15, 0),
            const Vec3(.12, .2, .18), const Color(0xFF293954)));
      } else {
        meshes.addAll(Meshes.ellipsoid(base, const Vec3(.3, .4, .3), color,
            sides: 5, rings: 2));
      }
      meshes.addAll(Meshes.ellipsoid(loot.position, const Vec3(.65, .05, .65),
          color.withValues(alpha: .35),
          sides: 8, rings: 2));
      if (weapon && !loot.collected) {
        final p = loot.position;
        final right = const Vec3(.11, 0, 0).rotateY(camera.yaw);
        meshes.add(Face3([
          p - right,
          p + right,
          p + right + const Vec3(0, 5, 0),
          p - right + const Vec3(0, 5, 0)
        ], color.withValues(alpha: .23)));
      }
    }
    if (game.building) {
      meshes.addAll(
        Meshes.obstacle(
          game.buildPreview,
          overrideColor: game.canBuild && game.validBuild
              ? const Color(0x8875BFFF)
              : const Color(0x99FF635F),
        ),
      );
    }
    // Faceted translucent storm wall, sorted together with the scene.
    final r = world.stormRadius;
    for (var i = 0; i < 48; i++) {
      final a = i * math.pi * 2 / 48;
      final b = (i + 1) * math.pi * 2 / 48;
      final p = Vec3(
          math.sin(a) * r,
          GameWorld.terrainHeight(math.sin(a) * r, math.cos(a) * r),
          math.cos(a) * r);
      final q = Vec3(
          math.sin(b) * r,
          GameWorld.terrainHeight(math.sin(b) * r, math.cos(b) * r),
          math.cos(b) * r);
      if ((i + (world.elapsed * 2).floor()) % 17 == 0) {
        final flicker = .3 + math.sin(world.elapsed * 12 + i).abs() * .5;
        meshes.add(Face3([
          p + const Vec3(0, 3, 0),
          p + const Vec3(.3, 9, 0),
          p + const Vec3(1, 13, 0),
          p + const Vec3(.15, 8, 0)
        ], Color.fromRGBO(180, 210, 255, flicker)));
      }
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
    for (final p in game.effects.particles) {
      final v = camera.toView(p.position);
      if (v.z < near || v.z > distanceLimit) continue;
      _paint.color =
          p.color.withValues(alpha: p.life.clamp(0.0, .8).toDouble());
      canvas.drawCircle(_screen(v, size, focal),
          (p.size * focal / v.z).clamp(.5, 8.0).toDouble(), _paint);
    }
    for (final n in game.effects.numbers) {
      final v = camera.toView(n.position);
      if (v.z < near) continue;
      final text = TextPainter(
          text: TextSpan(
              text: '${n.amount}',
              style: TextStyle(
                  color: n.color.withValues(
                      alpha: (n.life * 2).clamp(0.0, 1.0).toDouble()),
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  shadows: const [
                    Shadow(blurRadius: 3, color: Colors.black87)
                  ])),
          textDirection: TextDirection.ltr)
        ..layout();
      text.paint(canvas, _screen(v, size, focal) - Offset(text.width / 2, 0));
    }
    _paint.isAntiAlias = false;
    if (game.outsideStorm) {
      _paint.color = const Color(0x386F37E5);
      canvas.drawRect(sky, _paint);
    }
  }

  List<Face3> _softShadow(Vec3 p, double radius, double height) => [
        _shadow(p, radius * 1.5, height, const Color(0x10202C4C)),
        _shadow(p, radius * 1.2, height, const Color(0x14202C4C)),
        _shadow(p, radius, height, const Color(0x20202C4C)),
      ];
  Face3 _shadow(Vec3 p, double radius, double height, Color color) {
    return Face3(
        List.generate(10, (i) {
          final a = i * math.pi * 2 / 10;
          final x = p.x + math.cos(a) * radius + height * .25;
          final z = p.z + math.sin(a) * radius * .65 + height * .16;
          return Vec3(x, GameWorld.terrainHeight(x, z) + .025, z);
        }),
        color);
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
      if (face.vertices.length >= 3) {
        final normal = (face.vertices[1] - face.vertices[0])
                .cross(face.vertices[2] - face.vertices[0])
                .normalized *
            -1;
        final light = const Vec3(-.4, .85, -.3).normalized;
        color = Meshes.shade(color, .72 + math.max(0, normal.dot(light)) * .36);
      }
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
