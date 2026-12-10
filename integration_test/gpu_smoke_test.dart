import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sabor_royale/main.dart' as app;
import 'package:sabor_royale/core/profile/player_profile.dart';
import 'package:sabor_royale/game/ui/gpu_scene.dart';
import 'package:sabor_royale/game/engine/math3d.dart';
import 'package:sabor_royale/game/entities/entities.dart';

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
  Future<Map<dynamic, dynamic>> stats(WidgetTester tester) async {
    List<dynamic>? list;
    for (var attempt = 0; attempt < 300; attempt++) {
      list = await native.invokeListMethod<dynamic>('stats');
      if (list != null && list.length == 1) {
        final state = list.single as Map<dynamic, dynamic>;
        if (state['error'] != null ||
            (state['frames'] as num) >
                (state['id'] == previousId ? previousFrames + 1 : 1)) {
          break;
        }
      }
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    // ignore: avoid_print
    print('GPU-READINESS ${jsonEncode(list)}');
    expect(list, hasLength(1),
        reason: 'Previous lobby/game EGL session must be released');
    final result = list!.single as Map<dynamic, dynamic>;
    expect(result['error'], isNull);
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
      'native GLES: lobby, repeated 42m drops, presets, pause/resume, disposal',
      (tester) async {
    await app.main();
    await wait(tester, 4);
    final reports = <Object>[];
    Future<void> Function()? disposeAudio;
    final lobbyStats = await stats(tester);
    expect(lobbyStats['cornerAlpha'], 255,
        reason: 'Living camp now renders an opaque sky across the full lobby');
    expect(lobbyStats['glesContextVersion'], 3,
        reason: 'API29 SwiftShader must exercise the ES3 path');
    reports.add(lobbyStats);
    await native.invokeMethod<void>('evidenceMarker', 'lobby');
    await wait(tester, 1);
    for (final entry in [
      ('PASSE DE CAMPO', 'pass'),
      ('VESTIÁRIO', 'locker'),
      ('MODOS DE JOGO', 'modes'),
      ('CARREIRA', 'career')
    ]) {
      await tester.tap(find.text(entry.$1).first);
      await wait(tester, 1);
      if (entry.$2 == 'pass') {
        await tester.tap(find.byKey(const ValueKey('reward-elite-1')));
        await wait(tester, 1);
      }
      await native.invokeMethod<void>('evidenceMarker', entry.$2);
      await wait(tester, 1);
      reports.add(await stats(tester));
    }
    await tester.tap(find.text('JOGAR'));
    await wait(tester, 1);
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
      // Keep this a rendering/drop test, not a bot survival lottery.
      for (final bot in game.world.bots) {
        bot.position = const Vec3(70, 0, 70);
        bot.shotCooldown = 100;
      }
      await wait(tester, 11);
      // Slow software GLES/debug emulators may drop simulation catch-up steps;
      // allow bounded additional wall time, without asserting device FPS.
      for (var remaining = 0;
          game.world.player.gliding && remaining < 30;
          remaining++) {
        await wait(tester, 1);
      }
      expect(game.world.player.gliding, isFalse);
      expect(game.world.player.position.y.isFinite, isTrue);
      final report = await stats(tester);
      expect(report['lobby'], false);
      reports.add(report);
      // Exercise the new transparent preview pipeline against opaque depth.
      game.toggleMode();
      game.selectBuild(BuildKind.ramp);
      await wait(tester, 1);
      reports.add(await stats(tester));
      game.toggleMode();
      if (run == 0) {
        game.world.player.position = const Vec3(0, 3, -85);
        game.world.player.yaw = 0;
        game.cameraRig.reset();
        await wait(tester, 2);
        await native.invokeMethod<void>('evidenceMarker', 'village');
        await wait(tester, 1);
        game.world.player.position = const Vec3(32, 3, 7);
        game.world.player.yaw = 3.141592653589793;
        game.pitch = -.2;
        game.cameraRig.reset();
        await wait(tester, 2);
        await native.invokeMethod<void>('evidenceMarker', 'lagoon');
        await wait(tester, 1);
        game.world.player.position = const Vec3(-85, 3, -22);
        game.world.player.yaw = 3.141592653589793;
        game.cameraRig.reset();
        await wait(tester, 2);
        await native.invokeMethod<void>('evidenceMarker', 'river');
        await wait(tester, 1);
      }
      game.settings.quality =
          run == 0 ? GraphicsQuality.low : GraphicsQuality.high;
      game.quality.penalty = 0;
      await wait(tester, 2);
      reports.add(await stats(tester));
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
    // Emulator evidence only, never presented as performance on the user's phone.
    binding.reportData = {
      'nativeGlesSmoke': reports,
      'scope':
          'Android emulator GLES smoke, not physical-device FPS/crash verification'
    };
    // ignore: avoid_print
    print('NATIVE-GLES-SMOKE ${jsonEncode(binding.reportData)}');
    // Await async plugin disposal, not just the synchronous widget lifecycle.
    await disposeAudio?.call();
    // Dispose lobby/audio before the test binding stops accepting frame work.
    await tester.pumpWidget(const SizedBox.shrink());
    await wait(tester, 2);
    expect(await native.invokeListMethod<dynamic>('stats'), isEmpty);
  });
}
