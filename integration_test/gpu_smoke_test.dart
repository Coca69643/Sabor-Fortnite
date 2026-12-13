import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sabor_royale/core/profile/player_profile.dart';
import 'package:sabor_royale/game/engine/math3d.dart';
import 'package:sabor_royale/game/entities/entities.dart';
import 'package:sabor_royale/game/ui/gpu_scene.dart';
import 'package:sabor_royale/main.dart' as app;

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  const native = MethodChannel('timberfall/gpu');

  Future<void> wait(WidgetTester tester, int seconds) async {
    for (var i = 0; i < seconds * 10; i++) {
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  int previousId = -1, previousFrames = -1;
  Future<Map<dynamic, dynamic>> stats(
    WidgetTester tester, {
    bool expectPaused = false,
  }) async {
    List<dynamic>? list;
    for (var attempt = 0; attempt < 300; attempt++) {
      list = await native.invokeListMethod<dynamic>('stats');
      if (list != null && list.length == 1) {
        final state = list.single as Map<dynamic, dynamic>;
        if (state['error'] != null) break;
        if (expectPaused) {
          if (state['paused'] == true) break;
        } else {
          if (state['paused'] != true &&
              (state['frames'] as num) >
                  (state['id'] == previousId ? previousFrames + 1 : 1)) {
            break;
          }
        }
      }
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    // ignore: avoid_print
    print('GPU-READINESS ${jsonEncode(list)}');
    expect(list, hasLength(1),
        reason: 'Single active EGL session must be maintained');
    final result = list!.single as Map<dynamic, dynamic>;
    expect(result['error'], isNull);
    if (expectPaused) {
      expect(result['paused'], isTrue,
          reason: '3D renderer must pause on non-3D subpages');
      final frozenFrames = (result['frames'] as num).toInt();
      await wait(tester, 1);
      final after = (await native.invokeListMethod<dynamic>('stats'))!.single
          as Map<dynamic, dynamic>;
      expect(after['frames'], frozenFrames,
          reason: 'Paused 3D scene must render zero new frames');
      previousId = (after['id'] as num).toInt();
      previousFrames = frozenFrames;
      return after;
    }
    expect(result['paused'], isFalse);
    expect(result['frames'],
        greaterThan(result['id'] == previousId ? previousFrames + 1 : 1));
    previousId = (result['id'] as num).toInt();
    previousFrames = (result['frames'] as num).toInt();
    expect(result['triangles'], greaterThan(100));
    expect(result['nonSkySamples'], greaterThan(0),
        reason: 'GPU framebuffer must not be just clear color');
    return result;
  }

  testWidgets(
      'native GLES v2.6: 5 pages, 16:9/20:9/4:3 aspect ratios, POIs, presets, telemetry, disposal',
      (tester) async {
    await app.main();
    await wait(tester, 4);
    final reports = <Object>[];
    Future<void> Function()? disposeAudio;

    // 1. 16:9 Lobby & 5 full-screen pages (verifying 3D pause on non-3D pages).
    final lobbyStats = await stats(tester);
    expect(lobbyStats['cornerAlpha'], 255,
        reason: 'Edge-to-edge camp renders opaque sky across the full lobby');
    expect(lobbyStats['glesContextVersion'], 3,
        reason: 'API29 SwiftShader must exercise the ES3 path');
    expect(lobbyStats['rigAnimations'], greaterThanOrEqualTo(14),
        reason: 'Character rig must expose all 14 combat/locomotion clips');
    reports.add(lobbyStats);
    await native.invokeMethod<void>('evidenceMarker', 'lobby');
    await wait(tester, 1);

    for (final entry in [
      ('PASSE DE CAMPO', 'pass', true),
      ('VESTIÁRIO', 'locker', false),
      ('MODOS DE JOGO', 'modes', true),
      ('CARREIRA', 'career', true),
    ]) {
      await tester.tap(find.text(entry.$1).first);
      await wait(tester, 1);
      expect(find.byKey(const ValueKey('nav-back')), findsOneWidget,
          reason: '${entry.$1} must show full-screen VOLTAR action');
      if (entry.$2 == 'pass') {
        await tester.tap(find.byKey(const ValueKey('reward-elite-1')));
        await wait(tester, 1);
      }
      if (entry.$2 == 'locker') {
        expect(find.text('Envelopamentos'), findsOneWidget,
            reason: 'Envelopamentos tab must never truncate');
      }
      await native.invokeMethod<void>('evidenceMarker', entry.$2);
      await wait(tester, 1);
      reports.add(await stats(tester, expectPaused: entry.$3));
    }

    // Return via VOLTAR button to verify navigation state machine back action.
    await tester.tap(find.byKey(const ValueKey('nav-back')));
    await wait(tester, 1);
    expect(find.text('PRONTO!'), findsOneWidget);

    // 2. Multi-aspect ratio verification: 20:9 ultrawide (1600x720) & 4:3 tablet (1024x768).
    await native.invokeMethod<void>('evidenceMarker', 'wmsize-20x9');
    await wait(tester, 2);
    expect(tester.takeException(), isNull);
    await native.invokeMethod<void>('evidenceMarker', 'lobby-20x9');
    await wait(tester, 1);
    await tester.tap(find.text('VESTIÁRIO').first);
    await wait(tester, 1);
    expect(tester.takeException(), isNull);
    await native.invokeMethod<void>('evidenceMarker', 'locker-20x9');
    await wait(tester, 1);

    await native.invokeMethod<void>('evidenceMarker', 'wmsize-4x3');
    await wait(tester, 2);
    await tester.tap(find.text('JOGAR').first);
    await wait(tester, 1);
    expect(tester.takeException(), isNull);
    await native.invokeMethod<void>('evidenceMarker', 'lobby-4x3');
    await wait(tester, 1);
    await tester.tap(find.text('PASSE DE CAMPO').first);
    await wait(tester, 1);
    expect(tester.takeException(), isNull);
    await native.invokeMethod<void>('evidenceMarker', 'pass-4x3');
    await wait(tester, 1);

    // Restore 16:9 (1280x720) and return to Lobby.
    await native.invokeMethod<void>('evidenceMarker', 'wmsize-16x9');
    await wait(tester, 2);
    await tester.tap(find.text('JOGAR').first);
    await wait(tester, 1);

    // Verify thermal headroom channel safely responds on API 29 (<30 fallback).
    final thermal =
        await native.invokeMapMethod<String, dynamic>('thermalHeadroom');
    expect(thermal, isNotNull);
    expect(thermal!['thermalStatus'], isNotNull);

    // 3. Repeated 42m aerial drops, POIs, build/crouch/aim, HUD aspect ratios & quality presets.
    for (var run = 0; run < 2; run++) {
      await tester.tap(find.text('PRONTO!'));
      await wait(tester, 3);
      final scene = tester.widget<GpuScene>(find.byType(GpuScene));
      final game = scene.game!;
      disposeAudio = game.audio?.dispose;
      expect(game.world.bots.where((b) => b.gliding).length, greaterThan(0),
          reason: 'Squad must actually be airborne during the drop');
      expect(game.world.bots.every((b) => b.dropTarget != null), isTrue);
      await native.invokeMethod<void>('evidenceMarker', 'drop-$run');

      for (final bot in game.world.bots) {
        bot.position = const Vec3(36, 2, -74);
        bot.shotCooldown = 100;
      }
      await wait(tester, 11);
      for (var remaining = 0;
          game.world.player.gliding && remaining < 30;
          remaining++) {
        await wait(tester, 1);
      }
      expect(game.world.player.gliding, isFalse);
      expect(game.world.player.position.y.isFinite, isTrue);
      final report = await stats(tester);
      expect(report['lobby'], false);
      expect(report['avgFrameMs'], greaterThanOrEqualTo(0));
      reports.add(report);

      // Exercise build preview + rotate + crouch + ADS.
      game.toggleMode();
      game.selectBuild(BuildKind.wall);
      game.rotateBuild();
      await wait(tester, 1);
      reports.add(await stats(tester));
      game.toggleMode();
      game.toggleCrouch();
      await wait(tester, 1);
      game.toggleCrouch();

      if (run == 0) {
        // Vila da Serraria POI.
        game.world.player.position = const Vec3(0, 3, -85);
        game.world.player.yaw = 0;
        game.cameraRig.reset();
        await wait(tester, 2);
        final villageStats = await stats(tester);
        expect(villageStats['drawnPoiStructures'], greaterThan(5),
            reason: 'POI buildings must draw complete structures');
        await native.invokeMethod<void>('evidenceMarker', 'village');
        await wait(tester, 1);

        // Fazenda dos Celeiros POI (BarnWood + BarnRoof + BarnFrames + Silo + HayBale + Fence).
        game.world.player.position = const Vec3(85, 3.2, -2);
        game.world.player.yaw = 0;
        game.pitch = -0.06;
        game.cameraRig.reset();
        await wait(tester, 2);
        await native.invokeMethod<void>('evidenceMarker', 'barn');
        await wait(tester, 1);

        // Lagoa Cristalina POI + bot rim/health bar readability.
        final targetBot = game.world.bots.first;
        targetBot.gliding = false;
        targetBot.skydiving = false;
        targetBot.grounded = true;
        targetBot.position = const Vec3(32, 0.95, -14);
        targetBot.yaw = 0;
        game.world.player.position = const Vec3(32, 2.8, 2);
        game.world.player.yaw = 3.141592653589793;
        game.pitch = -0.10;
        game.cameraRig.reset();
        await wait(tester, 2);
        await native.invokeMethod<void>('evidenceMarker', 'lagoon');
        await wait(tester, 1);

        // Verify in-match HUD across 20:9 and 4:3 aspect ratios.
        await native.invokeMethod<void>('evidenceMarker', 'wmsize-20x9');
        await wait(tester, 2);
        expect(tester.takeException(), isNull);
        await native.invokeMethod<void>('evidenceMarker', 'hud-20x9');
        await wait(tester, 1);

        await native.invokeMethod<void>('evidenceMarker', 'wmsize-4x3');
        await wait(tester, 2);
        expect(tester.takeException(), isNull);
        await native.invokeMethod<void>('evidenceMarker', 'hud-4x3');
        await wait(tester, 1);

        await native.invokeMethod<void>('evidenceMarker', 'wmsize-16x9');
        await wait(tester, 2);
      }

      game.settings.quality =
          run == 0 ? GraphicsQuality.low : GraphicsQuality.high;
      game.quality.penalty = 0;
      await wait(tester, 2);
      final presetStats = await stats(tester);
      reports.add(presetStats);

      await tester.tap(find.byIcon(Icons.pause));
      await wait(tester, 1);
      await tester.ensureVisible(find.text('CONTINUAR'));
      await tester.tap(find.text('CONTINUAR'));
      await wait(tester, 1);
      reports.add(await stats(tester));
      await tester.tap(find.byIcon(Icons.pause));
      await tester.pump();
      await tester.ensureVisible(find.text('SAIR DA PARTIDA'));
      await tester.tap(find.text('SAIR DA PARTIDA'));
      await wait(tester, 3);
      reports.add(await stats(tester));
    }

    binding.reportData = {
      'nativeGlesSmoke': reports,
      'scope':
          'Android emulator GLES smoke (SwiftShader), not physical-device FPS/thermal verification',
    };
    // ignore: avoid_print
    print('NATIVE-GLES-SMOKE ${jsonEncode(binding.reportData)}');
    await disposeAudio?.call();
    await tester.pumpWidget(const SizedBox.shrink());
    await wait(tester, 2);
    expect(await native.invokeListMethod<dynamic>('stats'), isEmpty);
  });
}
