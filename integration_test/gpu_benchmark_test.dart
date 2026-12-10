import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sabor_royale/game/ui/gpu_scene.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('native GLES draws 5000 indexed triangles from binary GLB',
      (tester) async {
    expect(const bool.fromEnvironment('GPU_BENCHMARK'), isTrue);
    await tester
        .pumpWidget(const MaterialApp(home: Scaffold(body: GpuScene())));
    for (var i = 0; i < 80; i++) {
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    const channel = MethodChannel('timberfall/gpu');
    final scenes = await channel.invokeListMethod<dynamic>('stats');
    expect(scenes, hasLength(1));
    final stats = scenes!.single as Map<dynamic, dynamic>;
    expect(stats['error'], isNull);
    expect(stats['benchmark'], true);
    expect(stats['triangles'], 5000);
    expect(stats['drawCalls'], 1);
    expect(stats['nonSkySamples'], greaterThan(0));
    expect(stats['frames'], greaterThan(30));
    binding.reportData = {
      'native5000': stats,
      'scope':
          'Emulator GLES/SwiftShader execution, NOT physical device FPS. submitMs measures CPU submission including swap, NOT GPU timing.'
    };
    // ignore: avoid_print
    print('NATIVE-5000-TRIANGLES ${jsonEncode(binding.reportData)}');
    await tester.pumpWidget(const SizedBox.shrink());
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(await channel.invokeListMethod<dynamic>('stats'), isEmpty);
  });
}
