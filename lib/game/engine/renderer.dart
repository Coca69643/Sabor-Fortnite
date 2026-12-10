import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../controllers/game_controller.dart';
import '../entities/entities.dart';
import '../animation/buffered_actor.dart';
import 'camera.dart';
import 'culling.dart';
import 'frame_buffers.dart';
import 'island_pois.dart';
import 'math3d.dart';
import 'mesh.dart';
import 'mesh_buffer.dart';
import 'render_resources.dart';
import 'terrain_chunks.dart';
import 'world.dart';

class _StaticItem {
  _StaticItem(this.mesh, this.low);
  final MeshBuffer mesh, low;
}

/// Allocation-bounded numeric renderer. Geometry/UVs/normals/lighting, actor
/// bones, clipping, sorting and upload staging are persistent TypedData.
/// Flutter's immutable Vertices submission and framework paint are NOT zero-GC.
class WorldRenderer extends CustomPainter {
  WorldRenderer(this.game, {this.resources})
      : super(
            repaint: resources == null
                ? game
                : Listenable.merge([game, resources])) {
    _synchronize();
    for (var i = 0; i < 8; i++) {
      final actor = i == 0 ? game.world.player : game.world.bots[i - 1];
      _actors.add(BufferedActor(actor));
      _lowActors.add(BufferedActor(actor, low: true));
    }
    _scenery =
        MeshBuffer.compile(IslandPois.scenery(0, GameWorld.terrainHeight));
    _water = MeshBuffer.compile(_waterFaces(), doubleSided: true);
    _storm = MeshBuffer.compile(_stormFaces(), doubleSided: true);
    for (var t = 0; t < _water.count * 3; t++) {
      _water.colors[t] = 0xffffffff;
    }
    for (var t = 0; t < _storm.count * 3; t++) {
      _storm.colors[t] = 0xffffffff;
    }
    for (var color = 0; color < 3; color++) {
      for (var digit = 0; digit < 10; digit++) {
        _digits.add(TextPainter(
            text: TextSpan(
                text: '$digit',
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: color == 0
                        ? Colors.white
                        : color == 1
                            ? const Color(0xff6cbbef)
                            : const Color(0xffffdf6b))),
            textDirection: TextDirection.ltr)
          ..layout());
      }
    }
    // Events may compile a newly built piece, never during CustomPainter.paint.
    game.addListener(_synchronize);
  }
  final GameController game;
  final RenderResources? resources;
  static const near = CullPipeline.near;
  final CullPipeline culling = CullPipeline();
  final FrameBuffers buffers = FrameBuffers();
  final UploadPage upload = UploadPage();
  final TerrainChunks terrain = TerrainChunks();
  final Map<Obstacle, _StaticItem> _static = {};
  final Map<Loot, MeshBuffer> _loot = {};
  final List<BufferedActor> _actors = [], _lowActors = [];
  final List<TextPainter> _digits = [];
  late final MeshBuffer _scenery, _water, _storm;
  final List<MeshBuffer?> _jobs = List<MeshBuffer?>.filled(768, null);
  final Float64List _jobDepth = Float64List(768),
      _jobX = Float64List(768),
      _jobY = Float64List(768),
      _jobZ = Float64List(768);
  final Uint16List _order = Uint16List(768);
  int _jobCount = 0, _obstacleCount = -1, _lootCount = -1;
  final ui.Paint _paint = ui.Paint()..isAntiAlias = false;
  final ui.Paint _skyPaint = ui.Paint();
  final ui.Path _line = ui.Path();
  Size _size = Size.zero;
  final Stopwatch _watch = Stopwatch();
  final Float64List cpuMicros = Float64List(240);
  int frames = 0, visibleChunks = 0, lodTriangles = 0;
  void dispose() {
    game.removeListener(_synchronize);
    for (var i = 0; i < _digits.length; i++) {
      _digits[i].dispose();
    }
  }

  void _synchronize() {
    final world = game.world;
    var changed = _obstacleCount != world.obstacles.length;
    for (var i = 0; i < world.obstacles.length; i++) {
      final o = world.obstacles[i];
      if (!_static.containsKey(o)) {
        _static[o] = _StaticItem(MeshBuffer.compile(Meshes.obstacle(o)),
            MeshBuffer.compile(Meshes.obstacle(o, low: true)));
        changed = true;
      }
    }
    if (changed) {
      _static.removeWhere((o, _) => !world.obstacles.contains(o));
      _obstacleCount = world.obstacles.length;
    }
    if (_lootCount != world.loot.length) {
      for (var i = 0; i < world.loot.length; i++) {
        final loot = world.loot[i];
        if (_loot.containsKey(loot)) continue;
        final color = Meshes.rarityColor(loot.rarity);
        _loot[loot] = MeshBuffer.compile(loot.kind == LootKind.chest
            ? [
                ...Meshes.armor(
                    Vec3.zero, 1.1, .55, .8, const Color(0xff96704a)),
                ...Meshes.ellipsoid(
                    const Vec3(0, .6, 0), const Vec3(.58, .25, .44), color,
                    sides: 6, rings: 2),
                ...Meshes.box(
                    const Vec3(0, .28, .42), const Vec3(.15, .2, .05), color)
              ]
            : Meshes.ellipsoid(const Vec3(0, .4, 0), const Vec3(.3, .4, .3),
                Meshes.lootColor(loot.kind),
                sides: 5, rings: 2));
      }
      _lootCount = world.loot.length;
    }
  }

  List<Face3> _waterFaces() {
    final faces = IslandPois.water(0);
    for (var i = 0; i < 64; i++) {
      final a = i * math.pi / 32, b = (i + 1) * math.pi / 32;
      faces.add(Face3([
        Vec3(math.sin(a) * 77, -2, math.cos(a) * 77),
        Vec3(math.sin(b) * 77, -2, math.cos(b) * 77),
        Vec3(math.sin(b) * 220, -2, math.cos(b) * 220),
        Vec3(math.sin(a) * 220, -2, math.cos(a) * 220)
      ], Colors.white, material: SurfaceMaterial.water));
    }
    return faces;
  }

  List<Face3> _stormFaces() {
    final faces = <Face3>[];
    for (var i = 0; i < 48; i++) {
      final a = i * math.pi / 24, b = (i + 1) * math.pi / 24;
      faces.add(Face3([
        Vec3(math.sin(a), 0, math.cos(a)),
        Vec3(math.sin(b), 0, math.cos(b)),
        Vec3(math.sin(b), 24, math.cos(b)),
        Vec3(math.sin(a), 24, math.cos(a))
      ], Colors.white, material: SurfaceMaterial.storm));
    }
    return faces;
  }

  void _job(MeshBuffer mesh, double depth,
      {double dx = 0, double dy = 0, double dz = 0}) {
    if (_jobCount == _jobs.length) return;
    final i = _jobCount++;
    _jobs[i] = mesh;
    _jobDepth[i] = depth;
    _jobX[i] = dx;
    _jobY[i] = dy;
    _jobZ[i] = dz;
    _order[i] = i;
  }

  void _sortJobs() {
    // At most a few hundred entities; in-place insertion sort is stable and
    // nearly sorted for chunks, with no comparator closure/list allocation.
    for (var i = 1; i < _jobCount; i++) {
      final value = _order[i], depth = _jobDepth[value];
      var j = i - 1;
      while (j >= 0 && _jobDepth[_order[j]] < depth) {
        _order[j + 1] = _order[j];
        j--;
      }
      _order[j + 1] = value;
    }
  }

  void _drawJobs(Canvas canvas, Size size, double focal) {
    _sortJobs();
    for (var i = 0; i < _jobCount; i++) {
      final j = _order[i];
      buffers.reset();
      buffers.project(_jobs[j]!, culling, size.width, size.height, focal,
          dx: _jobX[j], dy: _jobY[j], dz: _jobZ[j]);
      upload.draw(buffers, canvas, resources);
      _jobs[j] = null;
    }
    _jobCount = 0;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    _watch
      ..reset()
      ..start();
    final world = game.world, camera = game.camera;
    final focal = size.height * camera.focalScale;
    culling.prepare(camera, size.width, size.height);
    upload.drawCalls = 0;
    final level = game.quality.level(game.settings.quality),
        far = game.quality.distance(game.settings.quality);
    if (_size != size) {
      _size = size;
      _skyPaint.shader = const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xff83c4e5), Color(0xfff3e4bb)])
          .createShader(Offset.zero & size);
    }
    resources?.prepare(size, world.elapsed, camera, world.stormRadius);
    _paint
      ..shader = resources?.effects['sky']
      ..color = Colors.white;
    canvas.drawPaint(_paint.shader == null ? _skyPaint : _paint);
    // Absolute ground pass; never mixed into the actor/entity sort.
    visibleChunks = 0;
    lodTriangles = 0;
    for (var i = 0; i < terrain.chunks.length; i++) {
      final chunk = terrain.chunks[i];
      final y = GameWorld.terrainHeight(chunk.centerX, chunk.centerZ);
      if (!culling.sphere(chunk.centerX, y, chunk.centerZ, 22, far + 16)) {
        continue;
      }
      final dx = chunk.centerX - camera.position.x,
          dz = chunk.centerZ - camera.position.z;
      final distance = math.sqrt(dx * dx + dz * dz);
      // Full canonical collision mesh in interaction range on every preset.
      final lod = distance < 30
          ? 0
          : distance < 52
              ? math.min(1, level)
              : math.min(2, level + 1);
      final mesh = chunk.levels[lod];
      visibleChunks++;
      lodTriangles += mesh.count;
      _job(mesh, culling.depth(mesh.cx, mesh.cy, mesh.cz));
    }
    _drawJobs(canvas, size, focal);
    buffers.reset();
    buffers.project(_water, culling, size.width, size.height, focal);
    upload.draw(buffers, canvas, resources);
    // Stage 1 sphere/frustum -> stage 3 distance/LOD -> stage 2 backface per mesh,
    // before projection and depth sorting. Avoid generating hidden actor poses.
    for (var i = 0; i < world.obstacles.length; i++) {
      final o = world.obstacles[i], entry = _static[o];
      if (entry == null) continue;
      final mesh = entry.mesh;
      if (!culling.sphere(mesh.cx, mesh.cy, mesh.cz, mesh.radius, far)) {
        continue;
      }
      final d = culling.depth(mesh.cx, mesh.cy, mesh.cz);
      final shake = game.structureShake(o);
      _job(d > 32 && level > 0 ? entry.low : mesh, d,
          dx: math.sin(world.elapsed * 90) * shake * .12,
          dz: math.cos(world.elapsed * 70) * shake * .08);
    }
    if (culling.sphere(
        _scenery.cx, _scenery.cy, _scenery.cz, _scenery.radius, far)) {
      _job(_scenery, culling.depth(_scenery.cx, _scenery.cy, _scenery.cz));
    }
    for (var i = 0; i < 8; i++) {
      final actor = i == 0 ? world.player : world.bots[i - 1];
      if (!actor.alive && actor.dissolve >= 1) continue;
      final radius = actor.gliding ? 4.5 : 1.7;
      if (!culling.sphere(actor.position.x, actor.position.y + 1,
          actor.position.z, radius, far)) {
        continue;
      }
      final depth = culling.depth(
          actor.position.x, actor.position.y + 1, actor.position.z);
      final model = depth > 24 && level > 0 ? _lowActors[i] : _actors[i];
      model.update(actor);
      _job(model.output, depth);
    }
    for (var i = 0; i < world.loot.length; i++) {
      final loot = world.loot[i];
      if (loot.collected &&
          (loot.openedAt < 0 || world.elapsed - loot.openedAt > 1.2)) {
        continue;
      }
      final p = loot.position;
      if (!culling.sphere(p.x, p.y + .5, p.z, 1.2, far * .8)) continue;
      final mesh = _loot[loot];
      if (mesh == null) continue;
      _job(mesh, culling.depth(p.x, p.y, p.z),
          dx: p.x,
          dy: p.y + (loot.collected ? (world.elapsed - loot.openedAt) * .3 : 0),
          dz: p.z);
    }
    if (game.building) {
      // Cached preview is rewritten only when input/grid selection changes by
      // the simulation; no procedural mesh construction inside paint.
      final preview = game.previewMesh;
      if (preview != null) {
        _job(preview, culling.depth(preview.cx, preview.cy, preview.cz));
      }
    }
    _drawJobs(canvas, size, focal);
    // Energy is translucent and intentionally drawn before feedback/HUD.
    final radius = world.stormRadius;
    buffers.reset();
    buffers.project(_storm, culling, size.width, size.height, focal,
        scale: radius);
    upload.draw(buffers, canvas, resources);
    _paint.shader = null;
    _feedback(canvas, size, camera, focal, far);
    _watch.stop();
    cpuMicros[frames % cpuMicros.length] =
        _watch.elapsedMicroseconds.toDouble();
    frames++;
  }

  void _feedback(
      Canvas canvas, Size size, GameCamera camera, double focal, double far) {
    for (var i = 0; i < game.effects.particles.length; i++) {
      final p = game.effects.particles[i], v = p.position;
      if (!culling.sphere(v.x, v.y, v.z, .1, far * .6)) continue;
      final dx = v.x - culling.x, dy = v.y - culling.y, dz = v.z - culling.z;
      final z =
          dy * culling.sp + (dx * culling.sy + dz * culling.cy) * culling.cp;
      if (z < near) continue;
      final x =
          size.width * .5 + (dx * culling.cy - dz * culling.sy) * focal / z;
      final y = size.height * .5 -
          (dy * culling.cp - (dx * culling.sy + dz * culling.cy) * culling.sp) *
              focal /
              z;
      _paint.color = p.color;
      canvas.save();
      canvas.translate(x, y);
      canvas.drawCircle(
          Offset.zero, (p.size * focal / z).clamp(.5, 7.0), _paint);
      canvas.restore();
    }
    for (var i = 0; i < game.effects.numbers.length; i++) {
      final n = game.effects.numbers[i], p = n.position;
      final dx = p.x - culling.x, dy = p.y - culling.y, dz = p.z - culling.z;
      final vz = dx * culling.sy + dz * culling.cy,
          z = dy * culling.sp + vz * culling.cp;
      if (z < near) continue;
      final color = n.color == const Color(0xffffffff)
          ? 0
          : n.color == const Color(0xff6cbbef)
              ? 1
              : 2;
      var value = n.amount.clamp(0, 999);
      var divisor = value >= 100
          ? 100
          : value >= 10
              ? 10
              : 1;
      canvas.save();
      canvas.translate(
          size.width * .5 + (dx * culling.cy - dz * culling.sy) * focal / z - 8,
          size.height * .5 - (dy * culling.cp - vz * culling.sp) * focal / z);
      while (divisor > 0) {
        final digit = value ~/ divisor;
        _digits[color * 10 + digit].paint(canvas, Offset.zero);
        canvas.translate(10, 0);
        value %= divisor;
        divisor ~/= 10;
      }
      canvas.restore();
    }
    _paint
      ..color = const Color(0xffe4c783)
      ..strokeWidth = 1.6;
    _line.reset();
    for (var i = 0; i < game.world.tracers.length; i++) {
      final t = game.world.tracers[i];
      final ax = t.start.x - culling.x,
          ay = t.start.y - culling.y,
          az = t.start.z - culling.z;
      final bx = t.end.x - culling.x,
          by = t.end.y - culling.y,
          bz = t.end.z - culling.z;
      final av = ax * culling.sy + az * culling.cy,
          bv = bx * culling.sy + bz * culling.cy;
      final za = ay * culling.sp + av * culling.cp,
          zb = by * culling.sp + bv * culling.cp;
      if (za < near || zb < near) continue;
      _line.moveTo(
          size.width * .5 + (ax * culling.cy - az * culling.sy) * focal / za,
          size.height * .5 - (ay * culling.cp - av * culling.sp) * focal / za);
      _line.lineTo(
          size.width * .5 + (bx * culling.cy - bz * culling.sy) * focal / zb,
          size.height * .5 - (by * culling.cp - bv * culling.sp) * focal / zb);
    }
    _paint.style = PaintingStyle.stroke;
    canvas.drawPath(_line, _paint);
    _paint.style = PaintingStyle.fill;
  }

  @override
  bool shouldRepaint(covariant WorldRenderer oldDelegate) =>
      oldDelegate.game != game || oldDelegate.resources != resources;
}
