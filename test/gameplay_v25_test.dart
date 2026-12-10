import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sabor_royale/core/app.dart';
import 'package:sabor_royale/core/profile/player_profile.dart';
import 'package:sabor_royale/core/profile/cosmetics.dart';
import 'package:sabor_royale/game/controllers/game_controller.dart';
import 'package:sabor_royale/game/engine/world.dart';
import 'package:sabor_royale/game/engine/terrain.dart';
import 'package:sabor_royale/game/engine/math3d.dart';
import 'package:sabor_royale/game/entities/entities.dart';
import 'package:sabor_royale/game/ui/gpu_scene.dart';
import 'package:sabor_royale/game/ui/lobby_character.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
      'lagoon water polygons meet the actual collision bed, not a floating box',
      () {
    final bytes = File('assets/models/island_world.glb').readAsBytesSync();
    final data = ByteData.sublistView(bytes);
    final jsonLength = data.getUint32(12, Endian.little);
    final glb = jsonDecode(utf8.decode(bytes.sublist(20, 20 + jsonLength)))
        as Map<String, dynamic>;
    final bin = 20 + jsonLength + 8;
    var checked = 0;
    for (final name in ['LagoonWater', 'RiverWater', 'WindingWater']) {
      final dynamic node = (glb['nodes'] as List<dynamic>)
          .firstWhere((dynamic n) => n['name'] == name);
      final dynamic primitive = glb['meshes'][node['mesh']]['primitives'][0];
      final dynamic accessor =
          glb['accessors'][primitive['attributes']['POSITION']];
      final dynamic view = glb['bufferViews'][accessor['bufferView']];
      final offset = bin +
          (view['byteOffset'] as int? ?? 0) +
          (accessor['byteOffset'] as int? ?? 0);
      for (var i = 0; i < (accessor['count'] as int); i += 3) {
        final vertices = <Vec3>[];
        for (var j = 0; j < 3; j++) {
          final o = offset + (i + j) * 12;
          vertices.add(Vec3(
              data.getFloat32(o, Endian.little),
              data.getFloat32(o + 4, Endian.little),
              data.getFloat32(o + 8, Endian.little)));
        }
        final center = (vertices[0] + vertices[1] + vertices[2]) * (1 / 3);
        expect(Terrain.height(center.x, center.z),
            lessThanOrEqualTo(center.y + .001),
            reason: '$name bed above water');
        for (final v in vertices) {
          expect(Terrain.height(v.x, v.z), lessThanOrEqualTo(v.y + .001));
        }
        checked++;
      }
    }
    expect(checked, greaterThan(100));
    expect(Terrain.height(32, -24), lessThan(-1.8));
    expect(Terrain.height(8, -24), greaterThan(-.55));
    expect(Terrain.height(32, 12), greaterThan(-.55));
  });
  test('city frame posts terminate below the pitched roof', () {
    final b = File('assets/models/environment_props.glb').readAsBytesSync();
    final length = ByteData.sublistView(b).getUint32(12, Endian.little);
    final dynamic glb = jsonDecode(utf8.decode(b.sublist(20, 20 + length)));
    final dynamic node = (glb['nodes'] as List<dynamic>)
        .firstWhere((dynamic n) => n['name'] == 'CityFrames');
    final dynamic accessor = glb['accessors'][glb['meshes'][node['mesh']]
        ['primitives'][0]['attributes']['POSITION']];
    expect((accessor['max'][1] as num).toDouble(), lessThan(6.6));
  });
  test(
      'static foundations meet rotated footprint terrain without changing wall tops',
      () {
    final world = GameWorld();
    var checked = 0;
    for (final o in world.obstacles
        .where((o) => !o.built && o.kind == ObstacleKind.wall)) {
      final center = Terrain.height(o.position.x, o.position.z);
      if (o.position.y > center + .05) {
        continue;
      }
      for (final dx in [-o.size.x / 2, 0.0, o.size.x / 2]) {
        for (final dz in [-o.size.z / 2, 0.0, o.size.z / 2]) {
          final corner = Vec3(dx, 0, dz).rotateY(o.yaw) + o.position;
          expect(o.position.y,
              lessThanOrEqualTo(Terrain.height(corner.x, corner.z) + .001));
        }
      }
      checked++;
    }
    expect(checked, greaterThan(100));
  });
  test(
      '20 tier free and elite lanes are gated, unique, persistent and non-consumable',
      () async {
    final profile = PlayerProfile();
    addTearDown(profile.dispose);
    expect(profile.buyElite(), isFalse);
    profile.coins = 600;
    expect(profile.buyElite(), isTrue);
    expect(profile.coins, 100);
    expect(profile.buyElite(), isFalse);
    expect(profile.claim(FieldReward.at(2, false)), isFalse);
    profile.xp = 4750;
    final ids = <String>{};
    for (var tier = 1; tier <= 20; tier++) {
      for (final elite in [false, true]) {
        final r = FieldReward.at(tier, elite);
        ids.add(r.id);
        expect(profile.claim(r), isTrue);
        expect(profile.claim(r), isFalse);
      }
    }
    expect(ids.length, 40);
    for (final item in cosmeticCatalog) {
      expect(profile.owns(item), isTrue);
      expect(profile.equip(item), isTrue);
    }
    profile.mode = ArenaMode.quick;
    profile.recordMatch(
        eliminations: 5, victory: true, shots: 20, hits: 7, seconds: 110);
    await profile.save();
    final restored = PlayerProfile();
    addTearDown(restored.dispose);
    await restored.load();
    expect(restored.claimed.length, 40);
    expect(restored.elite, isTrue);
    expect(restored.appearance.extractor, 3);
    expect(restored.appearance.emote, 3);
    expect(restored.matches, 1);
    expect(restored.wins, 1);
    expect(restored.totalKills, 5);
    expect(restored.accuracy, 35);
    expect(restored.history.length, 1);
    expect(restored.mode, ArenaMode.quick);
    expect(restored.claim(FieldReward.at(1, true)), isFalse);
  });
  test(
      'v3 migration preserves XP CR outfits and old cosmetics, without resetting storage',
      () async {
    SharedPreferences.setMockInitialValues({
      PlayerProfile.storageKey: jsonEncode({
        'schema': 3,
        'xp': 1100,
        'coins': 420,
        'skin': 3,
        'backpack': 2,
        'weapon': 1,
        'unlocked': [0, 1, 2, 3]
      })
    });
    final p = PlayerProfile();
    addTearDown(p.dispose);
    await p.load();
    expect(p.xp, 1100);
    expect(p.coins, 420);
    expect(p.appearance.skin, 3);
    expect(p.appearance.backpack, 2);
    expect(p.appearance.weapon, 1);
    await p.save();
    final q = PlayerProfile();
    addTearDown(q.dispose);
    await q.load();
    expect(q.coins, 420);
    expect(q.unlocked, containsAll([0, 1, 2, 3]));
  });
  test(
      'training has no storm or hostile AI, retains materials and cannot farm career',
      () {
    final game = GameController(mode: ArenaMode.training);
    addTearDown(game.dispose);
    for (var i = 0; i < 600; i++) {
      game.update(1 / 60);
    }
    expect(game.phase, MatchPhase.playing);
    expect(game.world.player.health, 100);
    expect(game.world.bots.every((b) => !b.gliding), isTrue);
    expect(game.wood, 999);
    expect(game.world.stormRadius, 1000);
    final p = PlayerProfile()..mode = ArenaMode.training;
    addTearDown(p.dispose);
    p.recordMatch(
        eliminations: 50, victory: true, shots: 100, hits: 100, seconds: 100);
    expect(p.matches, 0);
    expect(p.history, isEmpty);
  });
  test('extractor appearance reaches the same packet in lobby and game', () {
    final a = Appearance()
      ..extractor = 3
      ..skin = 2
      ..weapon = 1;
    final game = GameController(appearance: a, aerialDrop: false);
    addTearDown(game.dispose);
    final packet = GpuScenePacket();
    packet.write(null, 0, 0, appearance: a, previewKind: 2);
    expect(packet.values[24 + 15].toInt() ~/ 1024, 3);
    expect(packet.values[24 + 11], 0);
    packet.write(game, 0, 0);
    expect(packet.values[24 + 15].toInt() ~/ 1024, 3);
  });
  testWidgets(
      'pass scrolls through all twenty tiers and previews without auto-equipping',
      (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const TimberfallApp());
    await tester.pump();
    await tester.tap(find.text('PASSE DE CAMPO').first);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('reward-elite-1')));
    await tester.pump();
    expect(
        tester.widget<LobbyCharacter>(find.byType(LobbyCharacter)).previewKind,
        2);
    expect(find.text('REQUER ELITE'), findsOneWidget);
    final scroll = find.byKey(const ValueKey('pass-track'));
    await tester.drag(scroll, const Offset(-3500, 0));
    await tester.pump();
    // Bounded lazy list exposes the end of the complete 20-level progression.
    await tester.drag(scroll, const Offset(-3500, 0));
    await tester.pump();
    expect(find.text('NÍVEL 20'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
      'mode sub-screen selects persisted training and career handles empty history',
      (tester) async {
    tester.view.physicalSize = const Size(640, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const TimberfallApp());
    await tester.pump();
    await tester.tap(find.text('MUDAR MODO'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('mode-2')));
    await tester.pump();
    expect(find.text('TREINO DE CONSTRUÇÃO & MIRA'), findsOneWidget);
    await tester.tap(find.text('CARREIRA'));
    await tester.pump();
    expect(find.textContaining('Sua próxima expedição'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
      'lobby rotates beyond a full revolution and keeps gliding after drag release',
      (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
        MaterialApp(home: LobbyCharacter(appearance: Appearance())));
    await tester.fling(find.byType(LobbyCharacter), const Offset(750, 0), 1500);
    await tester.pump();
    final before = tester.widget<GpuScene>(find.byType(GpuScene)).lobbyYaw;
    await tester.pump(const Duration(milliseconds: 100));
    final after = tester.widget<GpuScene>(find.byType(GpuScene)).lobbyYaw;
    expect(before, greaterThan(math.pi * 2));
    expect(after, greaterThan(before));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
