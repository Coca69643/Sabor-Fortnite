import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../controllers/game_controller.dart';
import '../entities/entities.dart';
import '../../core/profile/player_profile.dart';
import 'world.dart';
import 'camera.dart';
import 'math3d.dart';
import 'mesh.dart';
import 'island_pois.dart';
import 'render_layers.dart';
import 'render_resources.dart';

class _ProjectedFace {
  const _ProjectedFace(
      this.points, this.uv, this.depth, this.color, this.material);
  final List<Offset> uv;
  final SurfaceMaterial material;
  final List<Offset> points;
  final double depth;
  final Color color;
}

/// CPU-projected, UV-textured meshes with Flutter runtime fragment effects, into Flutter's GPU-backed Canvas.
/// Static world geometry is cached; near-plane clipping prevents exploding
/// polygons. Painter's algorithm is deliberately used instead of a z-buffer.
class WorldRenderer extends CustomPainter {
  WorldRenderer(this.game, {this.resources})
      : super(
            repaint: resources == null
                ? game
                : Listenable.merge([game, resources])) {
    _terrain = _makeTerrain();
  }
  final GameController game;
  final RenderResources? resources;
  late final List<Face3> _terrain;
  final Map<Object, List<Face3>> _staticMeshes = {};
  final Paint _paint = Paint()..isAntiAlias = false;
  static const near = 0.18;

  List<Face3> _makeTerrain() {
    final faces = <Face3>[];
    final random = math.Random(4);
    const step = GameWorld.terrainCell;
    for (var x = -90.0; x < 90; x += step) {
      for (var z = -90.0; z < 90; z += step) {
        Vec3 vertex(double dx, double dz) =>
            Vec3(x + dx, GameWorld.terrainHeight(x + dx, z + dz), z + dz);
        final color = Meshes.shade(
            const Color(0xFF829B59), .94 + random.nextDouble() * .08);
        final trail = ((x + 27).abs() < 3 && z > -5 && z < 30) ||
            ((z - 12).abs() < 3 && x > -40 && x < 8);
        final material = trail ? SurfaceMaterial.dirt : SurfaceMaterial.grass;
        final tint = trail ? const Color(0xFFCEB38B) : color;
        faces.add(Face3([vertex(0, 0), vertex(step, 0), vertex(0, step)], tint,
            material: material));
        faces.add(Face3(
            [vertex(step, step), vertex(0, step), vertex(step, 0)], tint,
            material: material));
      }
    }
    for (var i = 0; i < 24; i++) {
      final angle = i * math.pi * 2 / 24;
      faces.addAll(
        Meshes.cone(
          Vec3(math.sin(angle) * 115, -1, math.cos(angle) * 115),
          22,
          12 + random.nextDouble() * 19,
          const Color(0xFF9DAF83),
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
    _paint.color = Colors.white;
    _paint.shader = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xFF83C4E5), Color(0xFFF3E4BB)],
    ).createShader(sky);
    resources?.prepare(
        size, game.world.elapsed, game.camera, game.world.stormRadius);
    _paint.shader = resources?.effects['sky'] ?? _paint.shader;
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
    final layers = RenderLayers()..ground.addAll(_terrain);
    final meshes = <Face3>[];
    void submit(Vec3 anchor) {
      if (meshes.isNotEmpty) {
        layers.entities.add(SceneEntity(anchor, List.of(meshes)));
        meshes.clear();
      }
    }

    final world = game.world;
    _staticMeshes.removeWhere((key, _) => !world.obstacles.contains(key));
    layers.ground.addAll(IslandPois.water(world.elapsed));
    meshes.addAll(IslandPois.scenery(world.elapsed, GameWorld.terrainHeight));
    submit(IslandPois.tower);
    for (final o in world.obstacles) {
      if (horizontalDistance(o.position, camera.position) > distanceLimit) {
        continue;
      }
      final cached = _staticMeshes.putIfAbsent(o, () => Meshes.obstacle(o));
      final shake = game.structureShake(o);
      if (shake > 0) {
        final offset = Vec3(math.sin(game.world.elapsed * 90) * shake * .12, 0,
            math.cos(game.world.elapsed * 70) * shake * .08);
        meshes.addAll(cached.map((f) => Face3(
            f.vertices.map((v) => v + offset).toList(growable: false), f.color,
            uv: f.textureUV, material: f.material)));
      } else {
        meshes.addAll(cached);
      }
      submit(o.center);
    }

    meshes.addAll(
      Meshes.actor(
        world.player,
        time: world.elapsed,
        moving: game.movement.distance > 0.1,
      ),
    );
    submit(world.player.position + const Vec3(0, 1, 0));
    for (final bot in world.bots) {
      if ((!bot.alive && bot.dissolve >= 1) ||
          horizontalDistance(bot.position, camera.position) > distanceLimit) {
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
      submit(bot.position + const Vec3(0, 1, 0));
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

      final weapon =
          loot.kind == LootKind.weapon || loot.kind == LootKind.chest;
      final color = weapon
          ? Meshes.rarityColor(loot.rarity)
          : Meshes.lootColor(loot.kind);
      final base =
          loot.position + Vec3(0, .35 + math.sin(world.elapsed * 2.5) * .08, 0);
      if (loot.kind == LootKind.chest) {
        meshes.addAll(
            Meshes.armor(loot.position, 1.1, .55, .8, const Color(0xFF96704A)));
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
      submit(loot.position);
    }
    for (final pellet in game.projectiles) {
      meshes.addAll(Meshes.box(pellet.position, const Vec3(.045, .045, .18),
          const Color(0xFFE6C982)));
      submit(pellet.position);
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
    if (game.building) submit(game.buildPreview.center);
    // Animated energy boundary; screen rays reconstruct cylindrical world coordinates.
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
      meshes.add(
        Face3([
          p,
          q,
          q + const Vec3(0, 20, 0),
          p + const Vec3(0, 20, 0),
        ], const Color(0xFFFFFFFF), material: SurfaceMaterial.storm),
      );
    }
    submit(Vec3.zero);
    // Strict compositing contract: sky -> ALL terrain/water -> whole entities.
    // Ground is never depth-sorted together with players, bots or buildings.
    for (final pass in layers.paintPasses(camera)) {
      _drawFaces(canvas, pass, camera, size, focal);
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
                color: n.color
                    .withValues(alpha: (n.life * 2).clamp(0.0, 1.0).toDouble()),
                fontSize: 18,
                fontWeight: FontWeight.w900,
              )),
          textDirection: TextDirection.ltr)
        ..layout();
      text.paint(canvas, _screen(v, size, focal) - Offset(text.width / 2, 0));
    }
    _paint.isAntiAlias = false;
    if (game.outsideStorm) {
      _paint.color = const Color(0x228F9C96);
      canvas.drawRect(sky, _paint);
    }
  }

  void _drawFaces(Canvas canvas, List<Face3> meshes, GameCamera camera,
      Size size, double focal) {
    final faces = <_ProjectedFace>[];
    for (final face in meshes) {
      _project(face, camera, size, focal, faces);
    }
    faces.sort((a, b) => b.depth.compareTo(a.depth));
    // Preserve painter order. Only consecutive compatible materials batch;
    // never reorder transparent geometry just to reduce draw calls.
    final positions = <Offset>[], uv = <Offset>[];
    final colors = <Color>[];
    SurfaceMaterial? active;
    void flush() {
      if (positions.isEmpty || active == null) return;
      _paint
        ..shader = resources?.shader(active!)
        ..color = Colors.white
        ..filterQuality = FilterQuality.low;
      final vertices = ui.Vertices(ui.VertexMode.triangles, positions,
          textureCoordinates: uv, colors: colors);
      canvas.drawVertices(vertices, BlendMode.modulate, _paint);
      vertices.dispose();
      positions.clear();
      uv.clear();
      colors.clear();
    }

    for (final face in faces) {
      if (active != face.material || positions.length > 6000) flush();
      active = face.material;
      final texture = resources?.images[active];
      final tile = texture?.width.toDouble() ?? 128.0;
      for (var i = 1; i < face.points.length - 1; i++) {
        for (final j in [0, i, i + 1]) {
          positions.add(face.points[j]);
          uv.add(face.uv[j] * tile);
          final effect = face.material == SurfaceMaterial.water ||
              face.material == SurfaceMaterial.storm;
          colors.add(effect
              ? resources?.shader(face.material) != null
                  ? Colors.white
                  : face.material == SurfaceMaterial.water
                      ? const Color(0xDD719DA1)
                      : const Color(0x388D9B9B)
              : face.color);
        }
      }
    }
    flush();
    _paint.shader = null;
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
    final clippedUV = <Offset>[];
    final sourceUV = face.textureUV;
    for (var i = 0; i < vertices.length; i++) {
      final a = vertices[i];
      final b = vertices[(i + 1) % vertices.length];
      if (a.z >= near) {
        clipped.add(a);
        clippedUV.add(sourceUV[i]);
      }
      if ((a.z >= near) != (b.z >= near)) {
        final t = (near - a.z) / (b.z - a.z);
        clipped.add(_intersection(a, b));
        clippedUV.add(
            Offset.lerp(sourceUV[i], sourceUV[(i + 1) % vertices.length], t)!);
      }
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
        const Color(0xFFDDD9BC),
        ((depth - 35) / 140).clamp(0.0, 0.65).toDouble(),
      )!;
    }
    result.add(_ProjectedFace(points, clippedUV, depth, color, face.material));
  }

  @override
  bool shouldRepaint(covariant WorldRenderer oldDelegate) =>
      oldDelegate.game != game || oldDelegate.resources != resources;
}
