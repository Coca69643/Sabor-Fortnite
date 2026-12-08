import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:sabor_royale/game/controllers/game_controller.dart';
import 'package:sabor_royale/game/engine/math3d.dart';
import 'package:sabor_royale/game/engine/terrain.dart';
import 'package:sabor_royale/game/entities/entities.dart';
import 'package:sabor_royale/game/ui/gpu_scene.dart';

Map<String, dynamic> glbJson(String name) {
  final bytes = File('assets/models/$name.glb').readAsBytesSync();
  final b = ByteData.sublistView(bytes);
  expect(b.getUint32(0, Endian.little), 0x46546c67);
  expect(b.getUint32(4, Endian.little), 2);
  expect(b.getUint32(8, Endian.little), bytes.length);
  return jsonDecode(
          utf8.decode(bytes.sublist(20, 20 + b.getUint32(12, Endian.little))))
      as Map<String, dynamic>;
}

void tick(GameController game, int frames) {
  for (var i = 0; i < frames; i++) {
    game.update(1 / 60);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('scene bytes share storage and survive StandardMethodCodec roundtrip',
      () {
    final packet = GpuScenePacket()..write(null, 0, 0);
    const codec = StandardMethodCodec();
    final message = codec
        .encodeMethodCall(MethodCall('frame', {'id': 1, 'data': packet.bytes}));
    final decoded = codec.decodeMethodCall(message);
    final args = decoded.arguments as Map<dynamic, dynamic>;
    expect(args['data'], isA<Uint8List>());
    expect((args['data'] as Uint8List).length, 65536);
    packet.values[1] = 123.5;
    expect(
        ByteData.sublistView(packet.bytes).getFloat32(4, Endian.little), 123.5);
  });
  test('GLBs have named GPU assets, hierarchy and articulated animation tracks',
      () {
    for (final name in [
      'island_world',
      'character_rig',
      'environment_props',
      'weapons_and_builds'
    ]) {
      final g = glbJson(name);
      expect(g['meshes'], isNotEmpty);
      expect(g['buffers'][0]['byteLength'], greaterThan(1000));
    }
    final rig = glbJson('character_rig');
    final names = (rig['nodes'] as List).map((n) => n['name']).toSet();
    expect(
        names,
        containsAll([
          'helmet',
          'visor_mesh',
          'backpack',
          'left_elbow',
          'right_elbow',
          'weapon_socket',
          'glider'
        ]));
    expect((rig['animations'] as List).map((a) => a['name']),
        containsAll(['Run', 'Jump', 'Glide']));
    final weapons = glbJson('weapons_and_builds');
    expect(
        (weapons['nodes'] as List).map((a) => a['name']),
        containsAll([
          'Extractor',
          'Rifle',
          'Shotgun',
          'Sniper',
          'Grenade',
          'Wall',
          'Ramp',
          'Floor'
        ]));
  });
  test('GPU rig boot soles coincide with actor physical ground', () {
    final rig = glbJson('character_rig'),
        nodes = glbJson('character_rig')['nodes'] as List<dynamic>;
    for (final side in ['left', 'right']) {
      final bootIndex =
          nodes.indexWhere((dynamic n) => n['name'] == '${side}_boot');
      final boot = nodes[bootIndex] as Map<String, dynamic>;
      final position = rig['meshes'][boot['mesh']]['primitives'][0]
          ['attributes']['POSITION'];
      var y = (rig['accessors'][position]['min'][1] as num).toDouble();
      var index = bootIndex;
      for (var depth = 0; depth < 10; depth++) {
        final node = nodes[index] as Map<String, dynamic>;
        if (node.containsKey('translation')) {
          y += (node['translation'][1] as num).toDouble();
        }
        final parent = nodes.indexWhere((dynamic n) =>
            (n['children'] as List<dynamic>?)?.contains(index) ?? false);
        if (parent < 0) break;
        index = parent;
      }
      expect(y, closeTo(0, 1e-7));
    }
  });
  test('both forearms stay below rifle receiver in shared chest coordinates',
      () {
    final rig = glbJson('character_rig');
    final nodes = rig['nodes'] as List<dynamic>;
    for (final side in ['left', 'right']) {
      final shoulder =
          nodes.firstWhere((dynamic n) => n['name'] == '${side}_upper_arm')
              as Map<String, dynamic>;
      final elbow =
          nodes.firstWhere((dynamic n) => n['name'] == '${side}_elbow')
              as Map<String, dynamic>;
      final fore =
          nodes.firstWhere((dynamic n) => n['name'] == '${side}_fore_mesh')
              as Map<String, dynamic>;
      final attributes =
          rig['meshes'][fore['mesh']]['primitives'][0]['attributes'];
      final accessor =
          rig['accessors'][attributes['POSITION']] as Map<String, dynamic>;
      final ymax = (shoulder['translation'][1] as num).toDouble() +
          (elbow['translation'][1] as num).toDouble() +
          (accessor['max'][1] as num).toDouble();
      expect(ymax, lessThan(.06),
          reason: 'Receiver bottom is socket .08 + mesh -.02');
    }
  });
  test(
      'fine GPU terrain vertices equal canonical physics including initial drop',
      () {
    final bytes = File('assets/models/island_world.glb').readAsBytesSync();
    final b = ByteData.sublistView(bytes), g = glbJson('island_world');
    final base = 28 + b.getUint32(12, Endian.little);
    var checked = 0;
    for (final n in g['nodes'] as List<dynamic>) {
      if (!(n['name'] as String).startsWith('terrain_') ||
          !(n['name'] as String).endsWith('lod0')) {
        continue;
      }
      final a = g['accessors']
          [g['meshes'][n['mesh']]['primitives'][0]['attributes']['POSITION']];
      final int offset =
          base + (g['bufferViews'][a['bufferView']]['byteOffset'] as int);
      for (var i = 0; i < (a['count'] as int); i++) {
        final x = b.getFloat32(offset + i * 12, Endian.little);
        final y = b.getFloat32(offset + i * 12 + 4, Endian.little);
        final z = b.getFloat32(offset + i * 12 + 8, Endian.little);
        expect(y, closeTo(Terrain.height(x, z), 1e-5));
        checked++;
      }
    }
    expect(checked, 8192 * 3);
  });
  test(
      'scene packet storage stays bounded across 42m drop and repeated restarts',
      () {
    final packet = GpuScenePacket(), storage = GpuScenePacket().values;
    final identity = packet.values;
    expect(storage.length, GpuScenePacket.capacity);
    for (var run = 0; run < 3; run++) {
      final game = GameController();
      for (var i = 0; i < 660; i++) {
        game.update(1 / 60);
        packet.write(game, i / 60, 0);
        expect(packet.length, lessThanOrEqualTo(GpuScenePacket.capacity));
        expect(
            packet.values.take(packet.length).every((v) => v.isFinite), isTrue);
      }
      expect(game.world.player.gliding, isFalse);
      game.dispose();
    }
    expect(identical(identity, packet.values), isTrue);
  });
  test(
      'sniper has independent five rounds, slow fire and genuine 3x projection',
      () {
    final game = GameController(aerialDrop: false);
    addTearDown(game.dispose);
    game.selectSlot(WeaponSlot.rifle);
    game.magazine = 17;
    game.selectSlot(WeaponSlot.sniper);
    expect(game.magazine, 5);
    game.toggleAim();
    tick(game, 120);
    expect(game.camera.focalScale / .94, closeTo(3, .001));
    expect(WeaponStats.cooldown(WeaponSlot.sniper, WeaponRarity.common),
        greaterThan(1));
    expect(WeaponStats.damage(WeaponSlot.sniper, WeaponRarity.common), 90);
    game.magazine = 2;
    game.selectSlot(WeaponSlot.rifle);
    expect(game.magazine, 17);
    game.selectSlot(WeaponSlot.sniper);
    expect(game.magazine, 2);
    expect(WeaponSlot.values.length, 5);
  });
  test(
      'jump pad relaunches upward with canopy; tower rift resets camera in sky',
      () {
    final game = GameController(aerialDrop: false);
    addTearDown(game.dispose);
    final p = game.world.player;
    final pad = GameController.jumpPads.first;
    game.world.obstacles.clear();
    p.position = Vec3(pad.x, Terrain.height(pad.x, pad.z), pad.z);
    tick(game, 1);
    expect(p.gliding, isTrue);
    expect(p.verticalSpeed, greaterThan(20));
    final y = p.position.y;
    tick(game, 30);
    expect(p.position.y, greaterThan(y + 5));
    tick(game, 200);
    p.position = Vec3(0, Terrain.height(0, 22) + 8.9, 22);
    p.verticalSpeed = 0;
    p.gliding = false;
    tick(game, 1);
    expect(p.gliding, isTrue);
    expect(p.position.x, -8);
    expect(p.position.y, greaterThan(40));
  });
  test('tower approach and upper ramps meet collision decks at identical Y',
      () {
    final game = GameController(aerialDrop: false);
    addTearDown(game.dispose);
    final ramp = game.world.obstacles.firstWhere((o) =>
        o.kind == ObstacleKind.ramp && o.position.x == 4 && o.position.z == 10);
    final deck = game.world.obstacles.firstWhere((o) =>
        o.kind == ObstacleKind.floor &&
        o.position.x == 0 &&
        o.position.z == 22);
    final upper = game.world.obstacles.firstWhere((o) =>
        o.kind == ObstacleKind.ramp && o.position.x == 3 && o.position.z == 22);
    final roof = game.world.obstacles.lastWhere((o) =>
        o.kind == ObstacleKind.floor &&
        o.position.x == 0 &&
        o.position.z == 22);
    expect(ramp.position.y, closeTo(0, 1e-8));
    expect(ramp.position.y + ramp.size.y,
        closeTo(deck.position.y + deck.size.y, 1e-8));
    expect(upper.position.y, closeTo(deck.position.y + deck.size.y, 1e-8));
    expect(upper.position.y + upper.size.y,
        closeTo(roof.position.y + roof.size.y, 1e-8));
  });
  test(
      'destroyed base collapses unsupported upper structure without loot minting',
      () {
    final game = GameController(aerialDrop: false);
    addTearDown(game.dispose);
    game.world.obstacles.clear();
    final base = Obstacle(
        position: Vec3(0, Terrain.height(0, 0), 0),
        size: const Vec3(4, 3.2, .4),
        kind: ObstacleKind.wall,
        built: true);
    final upper = Obstacle(
        position: base.position + const Vec3(0, 3.2, 0),
        size: const Vec3(4, .18, 4),
        kind: ObstacleKind.floor,
        built: true);
    game.world.obstacles.addAll([base, upper]);
    final resources = game.wood;
    game.damageStructure(base, 10000);
    expect(game.world.obstacles, isEmpty);
    expect(game.fallingStructures.length, 1);
    final start = game.fallingStructures[0].y;
    tick(game, 10);
    expect(game.fallingStructures[0].y, lessThan(start));
    tick(game, 100);
    expect(game.fallingStructures, isEmpty);
    expect(game.wood, resources);
  });
  test('5000 REAL triangles benchmark: GLB decode/transform, NOT device FPS',
      () {
    final bytes = File('assets/models/benchmark_5000.glb').readAsBytesSync();
    final b = ByteData.sublistView(bytes), g = glbJson('benchmark_5000');
    final p = g['meshes'][0]['primitives'][0],
        a = g['accessors'][p['attributes']['POSITION']];
    expect(g['accessors'][p['indices']]['count'], 15000);
    final base = 28 +
        b.getUint32(12, Endian.little) +
        (g['bufferViews'][a['bufferView']]['byteOffset'] as int);
    final coords = Float32List((a['count'] as int) * 3),
        output = Float32List((a['count'] as int) * 3);
    for (var i = 0; i < coords.length; i++) {
      coords[i] = b.getFloat32(base + i * 4, Endian.little);
    }
    final watch = Stopwatch()..start();
    double checksum = 0;
    for (var frame = 0; frame < 120; frame++) {
      final c = math.cos(frame * .01), s = math.sin(frame * .01);
      for (var i = 0; i < coords.length; i += 3) {
        output[i] = coords[i] * c + coords[i + 2] * s;
        output[i + 1] = coords[i + 1];
        output[i + 2] = coords[i + 2] * c - coords[i] * s;
      }
      checksum += output[frame * 3];
    }
    watch.stop();
    expect(checksum.isFinite, isTrue);
    if (Platform.environment['CI'] == 'true') {
      Directory('artifacts').createSync(recursive: true);
      File('artifacts/HOST-5000-TRIANGLES.json').writeAsStringSync(jsonEncode({
        'triangles': 5000,
        'vertices': a['count'],
        'iterations': 120,
        'host_transform_mean_us': watch.elapsedMicroseconds / 120,
        'checksum': checksum,
        'scope':
            'Host immutable GLB geometry/transform workload only. NOT GPU timing, Android FPS, zero-GC proof or crash reproduction.',
        'native_benchmark':
            'flutter run --release --dart-define=GPU_BENCHMARK=true; adb logcat -s TIMBERFALL-GPU'
      }));
    }
  });
}
