import 'dart:math' as math;
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:sabor_royale/core/profile/player_profile.dart';
import 'package:sabor_royale/game/animation/buffered_actor.dart';
import 'package:sabor_royale/game/controllers/game_controller.dart';
import 'package:sabor_royale/game/engine/camera.dart';
import 'package:sabor_royale/game/engine/culling.dart';
import 'package:sabor_royale/game/engine/fixed_pool.dart';
import 'package:sabor_royale/game/engine/frame_buffers.dart';
import 'package:sabor_royale/game/engine/math3d.dart';
import 'package:sabor_royale/game/engine/mesh.dart';
import 'package:sabor_royale/game/engine/mesh_buffer.dart';
import 'package:sabor_royale/game/engine/quality_scaler.dart';
import 'package:sabor_royale/game/engine/terrain.dart';
import 'package:sabor_royale/game/engine/terrain_chunks.dart';
import 'package:sabor_royale/game/entities/entities.dart';
import 'package:sabor_royale/game/fsm/player_fsm.dart';
import 'package:sabor_royale/game/vfx/effects.dart';

void main() {
  test(
      'three-stage culling conservatively accepts sphere straddling near and side planes',
      () {
    final c = CullPipeline()..prepare(GameCamera(Vec3.zero, 0, 0), 844, 390);
    expect(c.sphere(0, 0, -5, 1, 80), isFalse);
    expect(c.sphere(0, 0, .1, .5, 80), isTrue);
    expect(c.sphere(200, 0, 10, 1, 80), isFalse);
    expect(c.sphere(0, 0, 100, 1, 50), isFalse);
    expect(c.facing(0, 0, 10, 0, 0, 1), isTrue);
    expect(c.facing(0, 0, 10, 0, 0, -1), isFalse);
    expect(c.frustumRejected, 2);
    expect(c.distanceRejected, 1);
    expect(c.backfaces, 1);
  });
  test(
      'visible triangle buffers and clip scratch retain identity after 600 frames',
      () {
    final mesh = MeshBuffer.compile(Meshes.box(
        const Vec3(0, 0, 5), const Vec3(2, 2, 2), const ui.Color(0xffffffff)));
    final c = CullPipeline()
      ..prepare(GameCamera(const Vec3(0, 1, 0), 0, 0), 844, 390);
    final b = FrameBuffers(capacity: 64);
    // Retain actual backing buffers, not a mere capacity counter.
    final positions = b.xy, colors = b.colors, order = b.order;
    final watch = Stopwatch()..start();
    for (var frame = 0; frame < 600; frame++) {
      b.reset();
      b.project(mesh, c, 844, 390, 366);
      b.sort();
    }
    watch.stop();
    expect(b.count, greaterThan(0));
    expect(b.overflow, 0);
    if (Platform.environment['CI'] == 'true') {
      Directory('artifacts').createSync(recursive: true);
      File('artifacts/HOST-PROJECTION-BENCHMARK.json')
          .writeAsStringSync(jsonEncode({
        'host': 'GitHub Ubuntu test VM, NOT Android',
        'iterations': 600,
        'mean_projection_sort_us': watch.elapsedMicroseconds / 600,
        'triangles': b.count,
        'buffer_capacity': b.capacity,
        'note':
            'Numeric kernel only. Not whole-frame latency, GC proof or physical-device FPS.'
      }));
    }
    expect(identical(b.xy, positions), isTrue);
    expect(identical(b.colors, colors), isTrue);
    expect(identical(b.order, order), isTrue);
    // Diagnostic host microbenchmark, never an Android FPS assertion.
    // ignore: avoid_print
    print(
        '::notice title=Host numeric projection microbenchmark:: ${watch.elapsedMicroseconds / 600} us/frame, ${b.count} visible triangles (CI host, not Android).');
  });
  test('near-plane clipping interpolates bounded UVs without growing buffers',
      () {
    final mesh = MeshBuffer.compile([
      Face3(const [Vec3(-.1, 0, .1), Vec3(.2, 0, 1), Vec3(0, .2, 1)],
          const ui.Color(0xffffffff),
          uv: const [ui.Offset(0, 0), ui.Offset(1, 0), ui.Offset(0, 1)])
    ], doubleSided: true);
    final c = CullPipeline()..prepare(GameCamera(Vec3.zero, 0, 0), 844, 390);
    final b = FrameBuffers(capacity: 2);
    b.project(mesh, c, 844, 390, 366);
    expect(b.count, 2);
    expect(b.xy.every((v) => v.isFinite), isTrue);
    for (var i = 0; i < b.count * 6; i++) {
      expect(b.uv[i], inInclusiveRange(0, 128));
    }
    b.project(mesh, c, 844, 390, 366);
    expect(b.overflow, greaterThan(0));
    expect(b.count, 2);
  });
  test('pool exhaustion drops and recycling preserves object identity', () {
    final pool = FixedPool<PooledVec3>(2, (_) => PooledVec3());
    final a = pool.acquire(), b = pool.acquire();
    expect(pool.acquire(), isNull);
    expect(pool.dropped, 1);
    pool.removeAt(0);
    expect(identical(pool.acquire(), a), isTrue);
    expect(pool.length, 2);
    expect(b, isNotNull);
    final effects = Effects();
    effects.burst(Vec3.zero, const ui.Color(0xffffffff), count: 1000);
    expect(effects.particles.length, 64);
    effects.update(2);
    expect(effects.particles, isEmpty);
  });
  test(
      'terrain chunks share exact fine boundaries and LOD reduces triangle count',
      () {
    final chunks = TerrainChunks();
    expect(chunks.chunks.length, 64);
    final a = chunks.chunks[28], b = chunks.chunks[29];
    expect(b.x, a.x + 24);
    expect(a.levels[0].count, greaterThan(a.levels[1].count));
    expect(a.levels[1].count, greaterThan(a.levels[2].count));
    for (var i = 0; i <= 8; i++) {
      final z = a.z + i * 3;
      expect(Terrain.height(a.x + 24 - 1e-7, z),
          closeTo(Terrain.height(b.x + 1e-7, z), 1e-5));
    }
    var minimum = double.infinity, maximum = -double.infinity;
    for (var x = -72.0; x < 72; x += 3) {
      for (var z = -72.0; z < 72; z += 3) {
        final h = Terrain.height(x, z);
        minimum = math.min(minimum, h);
        maximum = math.max(maximum, h);
      }
    }
    expect(maximum - minimum, greaterThan(8));
    expect(Terrain.height(95, 95), lessThan(-2));
  });
  test(
      'fixed timestep produces same deterministic world for 30/60/120Hz inputs',
      () {
    final a = GameController(aerialDrop: false),
        b = GameController(aerialDrop: false),
        c = GameController(aerialDrop: false);
    addTearDown(a.dispose);
    addTearDown(b.dispose);
    addTearDown(c.dispose);
    for (final g in [a, b, c]) {
      g.world.obstacles.clear();
      g.world.loot.clear();
      g.movement = const ui.Offset(1, 0);
    }
    for (var i = 0; i < 60; i++) {
      a.update(1 / 60);
    }
    for (var i = 0; i < 30; i++) {
      b.update(1 / 30);
    }
    for (var i = 0; i < 120; i++) {
      c.update(1 / 120);
    }
    expect(a.simulationSteps, 60);
    expect(b.simulationSteps, 60);
    expect(c.simulationSteps, 60);
    expect(a.world.player.position.x, closeTo(b.world.player.position.x, 1e-9));
    expect(a.world.player.position.x, closeTo(c.world.player.position.x, 1e-9));
    a.update(20);
    expect(a.droppedSteps, greaterThan(0));
    expect(a.simulationSteps, 65);
  });
  test('hierarchical locomotion and ADS coexist; elimination is terminal', () {
    final f = PlayerFsm();
    f.step(
        alive: true,
        grounded: true,
        verticalSpeed: 0,
        speed: 4,
        aiming: true,
        dt: 1 / 60);
    expect(f.locomotion, LocomotionState.locomotion);
    expect(f.action, PlayerAction.ads);
    f.step(
        alive: true,
        grounded: false,
        gliding: true,
        verticalSpeed: -4,
        speed: 6,
        dt: 1 / 60);
    expect(f.locomotion, LocomotionState.gliding);
    f.step(
        alive: false, grounded: false, verticalSpeed: 0, speed: 0, dt: 1 / 60);
    expect(f.state, PlayerState.eliminated);
    f.step(alive: true, grounded: true, verticalSpeed: 0, speed: 4, dt: 1 / 60);
    expect(f.state, PlayerState.eliminated);
  });
  test(
      'adaptive quality has hysteresis, responds to overload, preserves preset',
      () {
    final q = QualityScaler();
    for (var i = 0; i < 600; i++) {
      q.sample(28);
    }
    expect(q.penalty, 2);
    expect(q.level(GraphicsQuality.high), 2);
    for (var i = 0; i < 3000; i++) {
      q.sample(10);
    }
    expect(q.penalty, lessThan(2));
    expect(q.level(GraphicsQuality.low), 2);
  });
  test('anatomical buffer identity/soles survive 240 animated poses', () {
    final actor = Actor(const Vec3(0, 4, 0));
    final rig = BufferedActor(actor);
    final xyz = rig.output.xyz;
    for (var i = 0; i < 240; i++) {
      actor.pose.gait = i * .1;
      actor.pose.stride = .8;
      actor.pose.crouch = .1;
      rig.update(actor);
      expect(identical(rig.output.xyz, xyz), isTrue);
      expect(rig.output.count, lessThan(rig.output.capacity));
      var min = double.infinity;
      for (var j = 1; j < rig.output.count * 9; j += 3) {
        min = math.min(min, rig.output.xyz[j]);
      }
      expect(min, closeTo(4, 1e-5));
    }
  });
}
