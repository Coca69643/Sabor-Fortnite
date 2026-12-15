import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sabor_royale/game/telemetry/perf_diagnostics.dart';

void main() {
  test(
      'smoke: circular 60s file records every 2s and keeps last 30 windows and 20 transitions',
      () async {
    final tmpDir = Directory.systemTemp.createTempSync('timberfall_ring_smoke_');
    addTearDown(() {
      if (tmpDir.existsSync()) {
        tmpDir.deleteSync(recursive: true);
      }
    });
    final logPath = '${tmpDir.path}/${FrameProfiler.defaultFileName}';
    final profiler = FrameProfiler(filePath: logPath);
    addTearDown(profiler.dispose);

    final refFrameBuf = profiler.debugFrameBuffer;
    final refScratchBuf = profiler.debugScratchBuffer;
    final refSlotBuf = profiler.debugSlotP95Buffer;
    final refTrBuf = profiler.debugTransitionFromBuffer;

    // Seed 26 state-machine transitions; circular buffer must keep the last 20.
    for (var i = 0; i < 26; i++) {
      final fromIdx = i % 10;
      final toIdx = (i + 1) % 10;
      profiler.recordTransition(
        FsmMachineId.playerFsm,
        fromIdx,
        toIdx,
        (i + 1) * 500,
      );
    }

    var nativeFrames = 0;
    var nativeDrawNs = 0;
    var nativeTriangles = 0;
    var nativeDrawCalls = 0;
    var matchMs = 0;

    // Simulate 35 slices of 2 seconds (= 70s total, 4200 frames).
    for (var slice = 0; slice < 35; slice++) {
      for (var f = 0; f < 120; f++) {
        // Inject 2 frames > 33 ms per 2s slice; remaining 118 frames at 16 ms.
        final frameUs = (f == 10 || f == 70) ? 40000 : 16000;
        matchMs += frameUs ~/ 1000;

        nativeFrames += 1;
        nativeDrawNs += 5400000; // 5.4 ms draw
        nativeTriangles += 12600;
        nativeDrawCalls += 172;
        if (f == 0) {
          profiler.updateNativeSnapshot(
            totalFrames: nativeFrames,
            totalDrawNs: nativeDrawNs,
            totalTriangles: nativeTriangles,
            totalDrawCalls: nativeDrawCalls,
            lastDrawMs: 5.4,
            lastTriangles: 12600,
            lastDrawCalls: 172,
            nativeHeapMb: 64.5,
            javaHeapMb: 28.0,
            availRamMb: 1850,
            totalRamMb: 4096,
            thermalStatus: 1,
            thermalHeadroom: 0.62,
          );
        }

        profiler.recordRenderSend(
          sceneBuildUs: 450,
          nativeSendUs: 1100,
        );
        profiler.recordFrameAndLogic(
          frameUs: frameUs,
          logicUs: 820,
          matchElapsedMs: matchMs,
          paused: false,
          phaseIndex: 0,
          playerStateIndex: 2,
          motionStateIndex: 9,
          actionStateIndex: 4,
          qualityPresetIndex: 1,
          effectiveTier: 1,
          renderScale: 0.80,
          thermalStatus: 1,
          thermalHeadroom: 0.62,
          overlayEnabled: true,
        );
      }
      // Top up the remaining 16 ms so each slice crosses the 2.0s threshold.
      matchMs += 16;
      profiler.recordFrameAndLogic(
        frameUs: 16000,
        logicUs: 800,
        matchElapsedMs: matchMs,
        paused: false,
        phaseIndex: 0,
        playerStateIndex: 2,
        motionStateIndex: 9,
        actionStateIndex: 4,
        qualityPresetIndex: 1,
        effectiveTier: 1,
        renderScale: 0.80,
        thermalStatus: 1,
        thermalHeadroom: 0.62,
        overlayEnabled: true,
      );
    }

    await profiler.flushPending();
    profiler.flushNowSync();

    // Backing buffers retain exact object identity across >4200 frames.
    expect(identical(profiler.debugFrameBuffer, refFrameBuf), isTrue);
    expect(identical(profiler.debugScratchBuffer, refScratchBuf), isTrue);
    expect(identical(profiler.debugSlotP95Buffer, refSlotBuf), isTrue);
    expect(identical(profiler.debugTransitionFromBuffer, refTrBuf), isTrue);

    final persisted = FrameProfiler.readPersistedFileSync(logPath);
    expect(persisted, isNotNull);
    expect(persisted!['intervalSeconds'], 2);
    expect(persisted['maxWindowSeconds'], 60);

    final windows = persisted['windows'] as List<dynamic>;
    expect(windows.length, 30);

    final firstWin = windows.first as Map<String, dynamic>;
    final lastWin = windows.last as Map<String, dynamic>;
    expect((firstWin['tSec'] as num).toDouble(), greaterThan(10.0));
    expect((lastWin['tSec'] as num).toDouble(),
        greaterThan((firstWin['tSec'] as num).toDouble() + 55.0));

    expect(lastWin['framesOver33Ms'], 2);
    final frameMs = lastWin['frameMs'] as Map<String, dynamic>;
    expect((frameMs['p50'] as num).toDouble(), closeTo(16.0, 0.5));
    expect((frameMs['p95'] as num).toDouble(), closeTo(16.0, 0.5));
    expect((frameMs['p99'] as num).toDouble(), closeTo(40.0, 0.5));

    final stages = lastWin['stagesMs'] as Map<String, dynamic>;
    expect((stages['logicDart'] as num).toDouble(), greaterThan(0.5));
    expect((stages['sceneBuild'] as num).toDouble(), greaterThan(0.3));
    expect((stages['nativeSend'] as num).toDouble(), greaterThan(0.8));
    expect((stages['draw'] as num).toDouble(), closeTo(5.4, 0.2));

    expect(lastWin['trianglesPerFrame'], 12600);
    expect(lastWin['drawCallsPerFrame'], 172);
    expect((lastWin['memory'] as Map<String, dynamic>)['availRamMb'], 1850);
    expect((lastWin['thermal'] as Map<String, dynamic>)['status'], 'light');
    expect((lastWin['quality'] as Map<String, dynamic>)['renderScale'], 0.8);

    final transitions = persisted['transitions'] as List<dynamic>;
    expect(transitions.length, 20);
    final oldestKept = transitions.first as Map<String, dynamic>;
    final newestKept = transitions.last as Map<String, dynamic>;
    expect(oldestKept['whenMs'], 7 * 500);
    expect(newestKept['whenMs'], 26 * 500);
    expect(newestKept['from'], isNotEmpty);
    expect(newestKept['to'], isNotEmpty);
  });

  test(
      'smoke: offline performance report text includes device, GPU, 60s summary, exit reason and stays <= 8 KB',
      () {
    final profiler = FrameProfiler(autoPersist: false);
    addTearDown(profiler.dispose);

    for (var i = 0; i < 22; i++) {
      profiler.recordTransition(
        FsmMachineId.hfsmMotion,
        6 + (i % 5),
        6 + ((i + 1) % 5),
        i * 1200,
      );
    }
    for (var slice = 0; slice < 30; slice++) {
      profiler.updateNativeSnapshot(
        lastDrawMs: 6.8,
        lastTriangles: 14200,
        lastDrawCalls: 184,
        nativeHeapMb: 72.0,
        javaHeapMb: 31.0,
        availRamMb: 1420,
        totalRamMb: 4096,
        thermalStatus: 2,
        thermalHeadroom: 0.88,
      );
      for (var f = 0; f < 125; f++) {
        profiler.recordRenderSend(sceneBuildUs: 500, nativeSendUs: 1200);
        profiler.recordFrameAndLogic(
          frameUs: f == 0 ? 38000 : 16500,
          logicUs: 900,
          matchElapsedMs: (slice + 1) * 2000,
          paused: false,
          phaseIndex: 0,
          playerStateIndex: 2,
          motionStateIndex: 8,
          actionStateIndex: 4,
          qualityPresetIndex: 1,
          effectiveTier: 1,
          renderScale: 0.80,
          thermalStatus: 2,
          thermalHeadroom: 0.88,
        );
      }
    }

    final circularMap =
        jsonDecode(profiler.encodeCircularJson()) as Map<String, dynamic>;
    final android14Text = PerformanceReportBuilder.buildReportText(
      deviceInfo: {
        'manufacturer': 'Motorola',
        'model': 'Moto G54',
        'device': 'cancunf',
        'hardware': 'mt6855',
        'androidRelease': '14',
        'sdkInt': 34,
        'totalRamMb': 4096,
        'availRamMb': 1420,
        'nativeHeapKb': 73728,
        'javaHeapKb': 31744,
        'lowMemory': false,
        'gpuVendor': 'Imagination Technologies',
        'gpuRenderer': 'IMG BXM-8-256',
        'gpuVersion': 'OpenGL ES 3.2',
        'exitSupported': true,
        'hasExit': true,
        'exitReasonCode': 5,
        'exitReasonName': 'CRASH_NATIVE (falha nativa C/GLES)',
        'exitStatus': 11,
        'exitPssKb': 215040,
        'exitRssKb': 286720,
        'exitTimestampMs': 1765500000000,
        'exitDescription': 'signal 11 (SIGSEGV), code 1 (SEGV_MAPERR) ' * 20,
      },
      circularLog: circularMap,
    );

    final utf8Bytes = utf8.encode(android14Text).length;
    expect(utf8Bytes, lessThanOrEqualTo(8192));
    expect(android14Text, contains('Motorola Moto G54'));
    expect(android14Text, contains('Android: 14 (API 34)'));
    expect(android14Text, contains('4096 MB total'));
    expect(android14Text, contains('IMG BXM-8-256'));
    expect(android14Text, contains('getHistoricalProcessExitReasons'));
    expect(android14Text, contains('CRASH_NATIVE'));
    expect(android14Text, contains('lógica no Dart='));
    expect(android14Text, contains('montar a cena='));
    expect(android14Text, contains('mandar pro renderizador nativo='));
    expect(android14Text, contains('desenhar='));
    expect(android14Text, contains('Etapa mais lenta: desenhar'));
    expect(android14Text, contains('Quadros acima de 33 ms: 30'));
    expect(android14Text, contains('ÚLTIMAS 20 TRANSIÇÕES'));

    // Also verify Android < 11 fallback and strict 8 KB ceiling on huge input.
    final preAndroid11 = PerformanceReportBuilder.buildReportText(
      deviceInfo: {
        'manufacturer': 'Samsung',
        'model': 'Galaxy A10',
        'androidRelease': '10',
        'sdkInt': 29,
        'exitSupported': false,
      },
      circularLog: circularMap,
    );
    expect(utf8.encode(preAndroid11).length, lessThanOrEqualTo(8192));
    expect(preAndroid11, contains('requer Android 11 / API 30+'));

    final huge = PerformanceReportBuilder.enforceUtf8Limit('áéíóú linha\n' * 2000, 8192);
    expect(utf8.encode(huge).length, lessThanOrEqualTo(8192));
  });
}
