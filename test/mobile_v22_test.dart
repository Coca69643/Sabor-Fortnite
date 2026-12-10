import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sabor_royale/core/app.dart';
import 'package:sabor_royale/game/controllers/game_controller.dart';
import 'package:sabor_royale/game/engine/math3d.dart';
import 'package:sabor_royale/game/entities/entities.dart';
import 'package:sabor_royale/game/ui/hud.dart';
import 'package:sabor_royale/game/ui/combat_feedback.dart';
import 'package:sabor_royale/game/ui/touch_controls.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> model(String name) {
  final b = File('assets/models/$name.glb').readAsBytesSync();
  // GLB header has a JSON chunk immediately after its 20-byte header.
  final length = b[12] | b[13] << 8 | b[14] << 16 | b[15] << 24;
  return jsonDecode(utf8.decode(b.sublist(20, 20 + length)))
      as Map<String, dynamic>;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
      'every terrain LOD has separate skirts; ocean is not a tinted wood floor',
      () {
    final island = model('island_world');
    final nodes = island['nodes'] as List<dynamic>;
    expect(
        nodes
            .where((dynamic n) => (n['name'] as String).startsWith('seam_'))
            .length,
        192);
    for (final n in nodes
        .where((dynamic n) => (n['name'] as String).startsWith('seam_'))) {
      final position = island['meshes'][n['mesh']]['primitives'][0]
          ['attributes']['POSITION'];
      expect(island['accessors'][position]['count'], greaterThan(0));
    }
    final props = model('environment_props');
    final names =
        (props['nodes'] as List<dynamic>).map((dynamic n) => n['name']);
    expect(
        names,
        containsAll([
          'Water',
          'Pedestal',
          'HouseFrames',
          'RoofRed',
          'RoofBlue',
          'PlasterWall',
          'chest_bands',
          'tower_rails'
        ]));
    final water = (props['materials'] as List<dynamic>)
            .firstWhere((dynamic m) => m['name'] == 'ocean_water')
        as Map<String, dynamic>;
    final color =
        water['pbrMetallicRoughness']['baseColorFactor'] as List<dynamic>;
    expect(color[1] as num, greaterThan(.65));
    expect(color[2] as num, greaterThan(.8));
  });
  test('door and window openings are real collision voids in both houses', () {
    final game = GameController(aerialDrop: false);
    addTearDown(game.dispose);
    for (final center in [const Vec3(-33, 4, 12), const Vec3(-20, 4, 15)]) {
      // Shoot horizontally through the open side-window, above the sill.
      final window = Vec3(center.x - 4, center.y + 1.65, center.z);
      final walls = game.world.obstacles.where((o) => o.visual == 1).toList();
      for (final wall in walls) {
        final hit = game.world.obstacleHit(window, const Vec3(1, 0, 0), wall);
        expect(hit == null || hit > 2, isTrue);
      }
      expect(game.world.blocked(center + const Vec3(0, 0, -4)), false);
      final player = game.world.player;
      player.position = center + const Vec3(0, 0, -5.2);
      for (var i = 0; i < 60; i++) {
        game.world.move(player, const Vec3(0, 0, .1));
      }
      expect(player.position.z, greaterThan(center.z),
          reason: 'Walk into the room without jumping onto its roof');
      expect(player.position.y, center.y);
    }
    expect(game.world.obstacles.any((o) => o.visual == 2), true);
    expect(game.world.obstacles.any((o) => o.visual == 3), true);
  });
  testWidgets('touch arc has 44px targets, no overlap, one-tap build palette',
      (tester) async {
    tester.view.physicalSize = const Size(560, 280);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final game = GameController(aerialDrop: false);
    addTearDown(game.dispose);
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: GameHud(game: game, onPause: () {}))));
    final labels = ['ATIRAR', 'PULAR', 'MIRAR', 'CONSTRUIR', 'RECARREGAR'];
    final rects = <Rect>[];
    for (final label in labels) {
      final button =
          find.byWidgetPredicate((w) => w is TouchAction && w.label == label);
      final rect = tester.getRect(button);
      expect(rect.width, greaterThanOrEqualTo(43.9));
      expect(rect.left, greaterThan(0));
      expect(rect.bottom, lessThanOrEqualTo(280));
      for (final other in rects) {
        expect(rect.overlaps(other), false, reason: label);
      }
      rects.add(rect);
    }
    await tester.tap(find
        .byWidgetPredicate((w) => w is TouchAction && w.label == 'CONSTRUIR'));
    await tester.pump();
    expect(game.building, true);
    for (final label in ['PAREDE', 'RAMPA', 'PISO']) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.text('RAMPA'));
    await tester.pump();
    expect(game.buildKind, BuildKind.ramp);
    expect(game.buildPreview.position.y.isFinite, true);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
      'damage digits render on bot anchor, not at a fixed reticle offset',
      (tester) async {
    await tester.runAsync(() async {
      final game = GameController(aerialDrop: false);
      final painter = CombatFeedback(game);
      const size = Size(844, 390);
      final cam = game.camera;
      final anchor = cam.position + cam.forward * 10 + const Vec3(3, 0, 0);
      game.effects.damage(anchor, 90);
      final expected = cam.toView(anchor);
      final x = (size.width * .5 +
              expected.x * size.height * cam.focalScale / expected.z -
              10)
          .round();
      final y = (size.height * .5 -
              expected.y * size.height * cam.focalScale / expected.z)
          .round();
      final recorder = ui.PictureRecorder();
      painter.paint(Canvas(recorder), size);
      final picture = recorder.endRecording();
      final image = await picture.toImage(844, 390);
      final pixels =
          (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      var ink = 0;
      for (var yy = y; yy < y + 22; yy++) {
        for (var xx = x; xx < x + 24; xx++) {
          if (pixels.getUint8((yy * 844 + xx) * 4 + 3) > 0) ink++;
        }
      }
      expect(ink, greaterThan(10));
      expect(x, greaterThan(500));
      image.dispose();
      picture.dispose();
      painter.dispose();
      game.dispose();
    });
  });
  testWidgets('post-match summary grants once, persists and returns to lobby',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const TimberfallApp());
    await tester.pump();
    await tester.tap(find.text('PRONTO!'));
    await tester.pump();
    final game = tester.widget<GameHud>(find.byType(GameHud)).game;
    game.eliminations = 3;
    game.damageDealt = 123;
    game.phase = MatchPhase.victory;
    game.hud.value++;
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump();
    expect(find.text('VITÓRIA ROYALE!'), findsOneWidget);
    expect(
        find.textContaining('3 eliminações  •  123 de dano'), findsOneWidget);
    expect(find.textContaining('+265 XP'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    final once = prefs.getString('zerivolt.profile.v3');
    expect((jsonDecode(once!) as Map<String, dynamic>)['xp'], 265);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(prefs.getString('zerivolt.profile.v3'), once);
    await tester.ensureVisible(find.text('VOLTAR AO LOBBY'));
    await tester.tap(find.text('VOLTAR AO LOBBY'));
    await tester.pump();
    expect(find.text('PRONTO!'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('XP and world notices have explicit high contrast styling',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const TimberfallApp());
    await tester.pump();
    final xp = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator).first);
    expect(xp.minHeight, 7);
    expect(xp.backgroundColor, isNotNull);
    await tester.tap(find.text('PRONTO!'));
    await tester.pump();
    final notices = tester.widgetList<HudNotice>(find.byType(HudNotice));
    expect(notices.any((n) => n.text.contains('Escolha seu pouso')), true);
    expect(notices.any((n) => n.text.contains('PLANADOR')), true);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
