import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Machine IDs stored in the zero-allocation transition ring buffer.
class FsmMachineId {
  static const int navigation = 0;
  static const int matchPhase = 1;
  static const int playerFsm = 2;
  static const int hfsmMotion = 3;
  static const int hfsmAction = 4;

  static const List<String> names = [
    'Navegacao',
    'FasePartida',
    'PlayerFsm',
    'HFSM.Movimento',
    'HFSM.Acao',
  ];

  static const List<List<String>> stateTables = [
    ['lobby', 'pass', 'locker', 'modes', 'career', 'inMatch'],
    ['playing', 'victory', 'eliminated', 'paused'],
    [
      'idle',
      'gliding',
      'running',
      'sprinting',
      'jumping',
      'falling',
      'aiming',
      'shooting',
      'building',
      'reloading',
      'eliminated',
    ],
    [
      'root',
      'alive',
      'airborne',
      'grounded',
      'moving',
      'skydiving',
      'gliding',
      'idle',
      'walk',
      'run',
      'sprint',
      'jump',
      'fall',
      'landing',
      'eliminated',
    ],
    [
      'root',
      'active',
      'combat',
      'work',
      'ready',
      'aiming',
      'firing',
      'reloading',
      'harvesting',
      'building',
      'healing',
      'disabled',
    ],
  ];

  static String machineName(int id) =>
      (id >= 0 && id < names.length) ? names[id] : 'FSM($id)';

  static String stateName(int machineId, int stateIndex) {
    if (machineId >= 0 && machineId < stateTables.length) {
      final table = stateTables[machineId];
      if (stateIndex >= 0 && stateIndex < table.length) {
        return table[stateIndex];
      }
    }
    return 's$stateIndex';
  }
}

/// Fixed-buffer in-match performance recorder.
///
/// Hot-path per-frame methods ([recordFrameAndLogic], [recordRenderSend],
/// [recordTransition]) mutate pre-allocated typed arrays and primitive fields
/// only, without allocating Dart objects per frame. Every 2 seconds of active
/// match time, the aggregated window is written into a 30-slot circular buffer
/// (covering the last 60 seconds) and persisted to disk.
class FrameProfiler {
  FrameProfiler({this.filePath, this.autoPersist = true});

  static const int windowSlots = 30; // 30 x 2s = last 60s
  static const int flushIntervalUs = 2000000; // 2.0s
  static const int overlayIntervalUs = 500000; // 0.5s
  static const int frameSampleCapacity = 512;
  static const int transitionCapacity = 20;
  static const String defaultFileName = 'timberfall_perf_60s.json';

  static const List<String> stageNames = [
    'lógica no Dart',
    'montar a cena',
    'mandar pro renderizador nativo',
    'desenhar',
  ];

  String? filePath;
  bool autoPersist;

  final Stopwatch _clock = Stopwatch()..start();
  int get clockUs => _clock.elapsedMicroseconds;

  // Per-frame sample buffers for the active 2-second slice (pre-allocated).
  final Int32List _frameUsBuf = Int32List(frameSampleCapacity);
  final Int32List _sortScratchUs = Int32List(frameSampleCapacity);
  int _frameSampleCount = 0;
  int _windowTotalFrames = 0;
  int _windowOver33Count = 0;
  int _windowAccumUs = 0;
  int _overlayAccumUs = 0;

  // Stage accumulators in microseconds for the active 2-second slice.
  int _logicUsSum = 0;
  int _logicSamples = 0;
  int _sceneBuildUsSum = 0;
  int _sceneBuildSamples = 0;
  int _nativeSendUsSum = 0;
  int _nativeSendSamples = 0;

  // Latest native renderer / memory / thermal values (updated off hot path).
  double _nativeDrawMs = 0.0;
  int _trianglesPerFrame = 0;
  int _drawCallsPerFrame = 0;
  double _memoryMb = 0.0;
  double _nativeHeapMb = -1.0;
  double _javaHeapMb = -1.0;
  int _availRamMb = -1;
  int _totalRamMb = -1;
  int _prevNativeFrames = -1;
  int _prevNativeDrawNs = 0;
  int _prevNativeTriangles = 0;
  int _prevNativeDrawCalls = 0;

  // Latest match context primitives.
  int _lastMatchMs = 0;
  int _lastQualityPreset = 1;
  int _lastEffectiveTier = 1;
  double _lastRenderScale = 0.80;
  int _lastThermalStatus = -1;
  double _lastThermalHeadroom = -1.0;

  // Previous state indices for zero-allocation transition detection.
  int _prevNavState = -1;
  int _prevPhaseState = -1;
  int _prevPlayerState = -1;
  int _prevMotionState = -1;
  int _prevActionState = -1;

  // 30-slot circular buffer (last 60 seconds, 1 slot every 2 seconds).
  final Float64List _slotElapsedSec = Float64List(windowSlots);
  final Int32List _slotFrames = Int32List(windowSlots);
  final Float64List _slotP50Ms = Float64List(windowSlots);
  final Float64List _slotP95Ms = Float64List(windowSlots);
  final Float64List _slotP99Ms = Float64List(windowSlots);
  final Int32List _slotOver33 = Int32List(windowSlots);
  final Float64List _slotLogicMs = Float64List(windowSlots);
  final Float64List _slotSceneMs = Float64List(windowSlots);
  final Float64List _slotSendMs = Float64List(windowSlots);
  final Float64List _slotDrawMs = Float64List(windowSlots);
  final Int32List _slotTriangles = Int32List(windowSlots);
  final Int32List _slotDrawCalls = Int32List(windowSlots);
  final Float64List _slotMemoryMb = Float64List(windowSlots);
  final Int32List _slotAvailRamMb = Int32List(windowSlots);
  final Int32List _slotThermalStatus = Int32List(windowSlots);
  final Float64List _slotThermalHeadroom = Float64List(windowSlots);
  final Int32List _slotQualityPreset = Int32List(windowSlots);
  final Int32List _slotEffectiveTier = Int32List(windowSlots);
  final Float64List _slotRenderScale = Float64List(windowSlots);
  int _slotCursor = 0;
  int _slotCount = 0;
  int _flushSequence = 0;

  // 20-slot circular state-machine transition buffer.
  final Int32List _trMachine = Int32List(transitionCapacity);
  final Int32List _trFrom = Int32List(transitionCapacity);
  final Int32List _trTo = Int32List(transitionCapacity);
  final Int64List _trWhenMs = Int64List(transitionCapacity);
  int _trCursor = 0;
  int _trCount = 0;

  // Live HUD overlay values (updated at 2 Hz only when overlay is active).
  double overlayFps = 0.0;
  double overlayP95Ms = 0.0;
  int overlaySlowestStageIndex = 0;
  double overlaySlowestStageMs = 0.0;
  final ValueNotifier<int> overlayRevision = ValueNotifier<int>(0);

  bool _ioBusy = false;
  bool _ioDirty = false;
  Future<void>? _inFlightWrite;

  // Expose backing buffers in tests to verify identity across thousands of frames.
  @visibleForTesting
  Int32List get debugFrameBuffer => _frameUsBuf;
  @visibleForTesting
  Int32List get debugScratchBuffer => _sortScratchUs;
  @visibleForTesting
  Float64List get debugSlotP95Buffer => _slotP95Ms;
  @visibleForTesting
  Int32List get debugTransitionFromBuffer => _trFrom;

  int get recordedWindowCount => _slotCount;
  int get recordedTransitionCount => _trCount;
  int get flushSequence => _flushSequence;

  /// Records a state-machine transition without allocating objects.
  void recordTransition(
    int machineId,
    int fromIndex,
    int toIndex,
    int whenMs,
  ) {
    if (fromIndex < 0 || fromIndex == toIndex) return;
    _trMachine[_trCursor] = machineId;
    _trFrom[_trCursor] = fromIndex;
    _trTo[_trCursor] = toIndex;
    _trWhenMs[_trCursor] = whenMs;
    _trCursor = (_trCursor + 1) % transitionCapacity;
    if (_trCount < transitionCapacity) _trCount++;
  }

  /// Tracks navigation FSM transitions using integer enum indices.
  void observeNavigation(int navPageIndex, int whenMs) {
    if (_prevNavState >= 0 && _prevNavState != navPageIndex) {
      recordTransition(
          FsmMachineId.navigation, _prevNavState, navPageIndex, whenMs);
    }
    _prevNavState = navPageIndex;
  }

  /// Records scene-packet assembly and native channel submission times in µs.
  /// Zero object allocations.
  void recordRenderSend({
    required int sceneBuildUs,
    required int nativeSendUs,
  }) {
    if (sceneBuildUs >= 0) {
      _sceneBuildUsSum += sceneBuildUs;
      _sceneBuildSamples++;
    }
    if (nativeSendUs >= 0) {
      _nativeSendUsSum += nativeSendUs;
      _nativeSendSamples++;
    }
  }

  /// Updates native draw/geometry/memory/thermal values (polled every 1-2s).
  void updateNativeSnapshot({
    int? totalFrames,
    int? totalDrawNs,
    int? totalTriangles,
    int? totalDrawCalls,
    double? lastDrawMs,
    int? lastTriangles,
    int? lastDrawCalls,
    double? nativeHeapMb,
    double? javaHeapMb,
    int? availRamMb,
    int? totalRamMb,
    int? thermalStatus,
    double? thermalHeadroom,
    String? resolvedFilesDir,
  }) {
    if (resolvedFilesDir != null &&
        resolvedFilesDir.isNotEmpty &&
        (filePath == null || filePath!.isEmpty)) {
      filePath = '$resolvedFilesDir/$defaultFileName';
    }
    if (totalFrames != null &&
        totalDrawNs != null &&
        totalTriangles != null &&
        totalDrawCalls != null) {
      if (_prevNativeFrames >= 0 && totalFrames > _prevNativeFrames) {
        final df = totalFrames - _prevNativeFrames;
        final dNs = totalDrawNs - _prevNativeDrawNs;
        final dTri = totalTriangles - _prevNativeTriangles;
        final dDc = totalDrawCalls - _prevNativeDrawCalls;
        if (dNs >= 0) _nativeDrawMs = (dNs / 1e6) / df;
        if (dTri >= 0) _trianglesPerFrame = (dTri / df).round();
        if (dDc >= 0) _drawCallsPerFrame = (dDc / df).round();
      } else {
        if (lastDrawMs != null && lastDrawMs >= 0) _nativeDrawMs = lastDrawMs;
        if (lastTriangles != null && lastTriangles >= 0) {
          _trianglesPerFrame = lastTriangles;
        }
        if (lastDrawCalls != null && lastDrawCalls >= 0) {
          _drawCallsPerFrame = lastDrawCalls;
        }
      }
      _prevNativeFrames = totalFrames;
      _prevNativeDrawNs = totalDrawNs;
      _prevNativeTriangles = totalTriangles;
      _prevNativeDrawCalls = totalDrawCalls;
    } else {
      if (lastDrawMs != null && lastDrawMs >= 0) _nativeDrawMs = lastDrawMs;
      if (lastTriangles != null && lastTriangles >= 0) {
        _trianglesPerFrame = lastTriangles;
      }
      if (lastDrawCalls != null && lastDrawCalls >= 0) {
        _drawCallsPerFrame = lastDrawCalls;
      }
    }
    if (nativeHeapMb != null && nativeHeapMb >= 0) {
      _nativeHeapMb = nativeHeapMb;
    }
    if (javaHeapMb != null && javaHeapMb >= 0) {
      _javaHeapMb = javaHeapMb;
    }
    if (availRamMb != null && availRamMb >= 0) {
      _availRamMb = availRamMb;
    }
    if (totalRamMb != null && totalRamMb >= 0) {
      _totalRamMb = totalRamMb;
    }
    if (thermalStatus != null) {
      _lastThermalStatus = thermalStatus;
    }
    if (thermalHeadroom != null) {
      _lastThermalHeadroom = thermalHeadroom;
    }
    _refreshProcessMemoryMb();
  }

  void _refreshProcessMemoryMb() {
    var rssMb = 0.0;
    try {
      rssMb = ProcessInfo.currentRss / (1024.0 * 1024.0);
    } catch (_) {
      rssMb = 0.0;
    }
    if (rssMb > 0) {
      _memoryMb = rssMb;
    } else if (_nativeHeapMb >= 0 || _javaHeapMb >= 0) {
      _memoryMb = (_nativeHeapMb > 0 ? _nativeHeapMb : 0.0) +
          (_javaHeapMb > 0 ? _javaHeapMb : 0.0);
    }
  }

  /// Hot-path per-frame entry point. Performs zero heap allocations on frames
  /// within the 2-second aggregation window.
  void recordFrameAndLogic({
    required int frameUs,
    required int logicUs,
    required int matchElapsedMs,
    required bool paused,
    required int phaseIndex,
    required int playerStateIndex,
    required int motionStateIndex,
    required int actionStateIndex,
    required int qualityPresetIndex,
    required int effectiveTier,
    required double renderScale,
    int? thermalStatus,
    double? thermalHeadroom,
    bool overlayEnabled = false,
  }) {
    _lastMatchMs = matchElapsedMs;
    final effectivePhase = paused ? 3 : phaseIndex;
    if (_prevPhaseState >= 0 && _prevPhaseState != effectivePhase) {
      recordTransition(
          FsmMachineId.matchPhase, _prevPhaseState, effectivePhase, matchElapsedMs);
    }
    _prevPhaseState = effectivePhase;

    if (_prevPlayerState >= 0 && _prevPlayerState != playerStateIndex) {
      recordTransition(FsmMachineId.playerFsm, _prevPlayerState,
          playerStateIndex, matchElapsedMs);
    }
    _prevPlayerState = playerStateIndex;

    if (_prevMotionState >= 0 && _prevMotionState != motionStateIndex) {
      recordTransition(FsmMachineId.hfsmMotion, _prevMotionState,
          motionStateIndex, matchElapsedMs);
    }
    _prevMotionState = motionStateIndex;

    if (_prevActionState >= 0 && _prevActionState != actionStateIndex) {
      recordTransition(FsmMachineId.hfsmAction, _prevActionState,
          actionStateIndex, matchElapsedMs);
    }
    _prevActionState = actionStateIndex;

    if (paused || frameUs <= 0 || frameUs > 2000000) {
      return;
    }

    _lastQualityPreset = qualityPresetIndex;
    _lastEffectiveTier = effectiveTier;
    _lastRenderScale = renderScale;
    if (thermalStatus != null) _lastThermalStatus = thermalStatus;
    if (thermalHeadroom != null) _lastThermalHeadroom = thermalHeadroom;

    if (_frameSampleCount < frameSampleCapacity) {
      _frameUsBuf[_frameSampleCount++] = frameUs;
    } else {
      // Overwrite ring tail without allocating if FPS exceeds 256 Hz.
      _frameUsBuf[_windowTotalFrames % frameSampleCapacity] = frameUs;
    }
    _windowTotalFrames++;
    if (frameUs > 33000) {
      _windowOver33Count++;
    }
    if (logicUs >= 0) {
      _logicUsSum += logicUs;
      _logicSamples++;
    }

    _windowAccumUs += frameUs;
    _overlayAccumUs += frameUs;

    if (overlayEnabled && _overlayAccumUs >= overlayIntervalUs) {
      _updateOverlaySnapshot();
      _overlayAccumUs = 0;
    }

    if (_windowAccumUs >= flushIntervalUs) {
      _commitTwoSecondWindow();
    }
  }

  void _updateOverlaySnapshot() {
    final n = _frameSampleCount;
    if (n <= 0 || _overlayAccumUs <= 0) return;
    for (var i = 0; i < n; i++) {
      _sortScratchUs[i] = _frameUsBuf[i];
    }
    _inPlaceSortInt32(_sortScratchUs, n);
    final p95Idx = ((n * 95) ~/ 100).clamp(0, n - 1);
    overlayP95Ms = _sortScratchUs[p95Idx] / 1000.0;
    overlayFps = _windowAccumUs > 0
        ? (_windowTotalFrames * 1000000.0) / _windowAccumUs
        : 0.0;

    final s0 = _logicSamples > 0 ? (_logicUsSum / _logicSamples) / 1000.0 : 0.0;
    final s1 = _sceneBuildSamples > 0
        ? (_sceneBuildUsSum / _sceneBuildSamples) / 1000.0
        : 0.0;
    final s2 = _nativeSendSamples > 0
        ? (_nativeSendUsSum / _nativeSendSamples) / 1000.0
        : 0.0;
    final s3 = _nativeDrawMs;

    var maxIdx = 0;
    var maxVal = s0;
    if (s1 > maxVal) {
      maxIdx = 1;
      maxVal = s1;
    }
    if (s2 > maxVal) {
      maxIdx = 2;
      maxVal = s2;
    }
    if (s3 > maxVal) {
      maxIdx = 3;
      maxVal = s3;
    }
    overlaySlowestStageIndex = maxIdx;
    overlaySlowestStageMs = maxVal;
    overlayRevision.value++;
  }

  void _commitTwoSecondWindow() {
    final n = _frameSampleCount;
    if (n <= 0) {
      _windowAccumUs = 0;
      return;
    }
    for (var i = 0; i < n; i++) {
      _sortScratchUs[i] = _frameUsBuf[i];
    }
    _inPlaceSortInt32(_sortScratchUs, n);

    final p50Ms = _sortScratchUs[((n * 50) ~/ 100).clamp(0, n - 1)] / 1000.0;
    final p95Ms = _sortScratchUs[((n * 95) ~/ 100).clamp(0, n - 1)] / 1000.0;
    final p99Ms = _sortScratchUs[((n * 99) ~/ 100).clamp(0, n - 1)] / 1000.0;

    final logicMs =
        _logicSamples > 0 ? (_logicUsSum / _logicSamples) / 1000.0 : 0.0;
    final sceneMs = _sceneBuildSamples > 0
        ? (_sceneBuildUsSum / _sceneBuildSamples) / 1000.0
        : 0.0;
    final sendMs = _nativeSendSamples > 0
        ? (_nativeSendUsSum / _nativeSendSamples) / 1000.0
        : 0.0;
    final drawMs = _nativeDrawMs;

    if (_memoryMb <= 0) {
      _refreshProcessMemoryMb();
    } else {
      _refreshProcessMemoryMb();
    }

    final slot = _slotCursor;
    _slotElapsedSec[slot] = _lastMatchMs / 1000.0;
    _slotFrames[slot] = _windowTotalFrames;
    _slotP50Ms[slot] = p50Ms;
    _slotP95Ms[slot] = p95Ms;
    _slotP99Ms[slot] = p99Ms;
    _slotOver33[slot] = _windowOver33Count;
    _slotLogicMs[slot] = logicMs;
    _slotSceneMs[slot] = sceneMs;
    _slotSendMs[slot] = sendMs;
    _slotDrawMs[slot] = drawMs;
    _slotTriangles[slot] = _trianglesPerFrame;
    _slotDrawCalls[slot] = _drawCallsPerFrame;
    _slotMemoryMb[slot] = _memoryMb;
    _slotAvailRamMb[slot] = _availRamMb;
    _slotThermalStatus[slot] = _lastThermalStatus;
    _slotThermalHeadroom[slot] = _lastThermalHeadroom;
    _slotQualityPreset[slot] = _lastQualityPreset;
    _slotEffectiveTier[slot] = _lastEffectiveTier;
    _slotRenderScale[slot] = _lastRenderScale;

    _slotCursor = (_slotCursor + 1) % windowSlots;
    if (_slotCount < windowSlots) _slotCount++;
    _flushSequence++;

    // Keep overlay synchronized at the 2s boundary as well.
    overlayFps = _windowAccumUs > 0
        ? (_windowTotalFrames * 1000000.0) / _windowAccumUs
        : 0.0;
    overlayP95Ms = p95Ms;
    var maxIdx = 0;
    var maxVal = logicMs;
    if (sceneMs > maxVal) {
      maxIdx = 1;
      maxVal = sceneMs;
    }
    if (sendMs > maxVal) {
      maxIdx = 2;
      maxVal = sendMs;
    }
    if (drawMs > maxVal) {
      maxIdx = 3;
      maxVal = drawMs;
    }
    overlaySlowestStageIndex = maxIdx;
    overlaySlowestStageMs = maxVal;
    overlayRevision.value++;

    // Reset current 2s slice counters in place.
    _frameSampleCount = 0;
    _windowTotalFrames = 0;
    _windowOver33Count = 0;
    _windowAccumUs = 0;
    _overlayAccumUs = 0;
    _logicUsSum = 0;
    _logicSamples = 0;
    _sceneBuildUsSum = 0;
    _sceneBuildSamples = 0;
    _nativeSendUsSum = 0;
    _nativeSendSamples = 0;

    if (autoPersist && filePath != null && filePath!.isNotEmpty) {
      _scheduleDiskWrite();
    }
  }

  /// In-place insertion/shell sort on [buf] over `0..count-1` with zero allocations.
  static void _inPlaceSortInt32(Int32List buf, int count) {
    var gap = count >> 1;
    while (gap > 0) {
      for (var i = gap; i < count; i++) {
        final temp = buf[i];
        var j = i;
        while (j >= gap && buf[j - gap] > temp) {
          buf[j] = buf[j - gap];
          j -= gap;
        }
        buf[j] = temp;
      }
      gap >>= 1;
    }
  }

  void _scheduleDiskWrite() {
    if (_ioBusy) {
      _ioDirty = true;
      return;
    }
    _ioBusy = true;
    _inFlightWrite = _writeLoop();
  }

  Future<void> _writeLoop() async {
    try {
      do {
        _ioDirty = false;
        final target = filePath;
        if (target == null || target.isEmpty) break;
        final payload = encodeCircularJson();
        final file = File(target);
        await file.parent.create(recursive: true);
        final tmp = File('$target.tmp');
        await tmp.writeAsString(payload, flush: true);
        await tmp.rename(target);
      } while (_ioDirty);
    } catch (_) {
      // Never propagate background telemetry I/O errors into gameplay.
    } finally {
      _ioBusy = false;
    }
  }

  /// Waits for any pending async 2-second file write to finish.
  Future<void> flushPending() async {
    final f = _inFlightWrite;
    if (f != null) {
      await f;
    }
  }

  /// Writes the current circular buffer synchronously (useful on pause/exit/tests).
  void flushNowSync() {
    final target = filePath;
    if (target == null || target.isEmpty) return;
    final payload = encodeCircularJson();
    final file = File(target);
    file.parent.createSync(recursive: true);
    final tmp = File('$target.tmp');
    tmp.writeAsStringSync(payload, flush: true);
    tmp.renameSync(target);
  }

  static double _r2(double v) => (v * 100.0).roundToDouble() / 100.0;

  static String qualityPresetLabel(int index) => switch (index) {
        0 => 'Entrada',
        1 => 'Intermediario',
        2 => 'Topo',
        _ => 'Preset($index)',
      };

  static String effectiveTierLabel(int tier) => switch (tier) {
        0 => 'Topo',
        1 => 'Intermediario',
        _ => 'Entrada',
      };

  static String thermalStatusLabel(int status) => switch (status) {
        0 => 'none',
        1 => 'light',
        2 => 'moderate',
        3 => 'severe',
        4 => 'critical',
        5 => 'emergency',
        6 => 'shutdown',
        _ => 'indisponivel',
      };

  /// Exports the circular 60s window (up to 30 x 2s records) and last 20 FSM
  /// transitions in chronological order.
  Map<String, Object?> toSnapshotMap() {
    final windows = <Map<String, Object?>>[];
    final startSlot =
        _slotCount < windowSlots ? 0 : _slotCursor; // oldest -> newest
    for (var i = 0; i < _slotCount; i++) {
      final idx = (startSlot + i) % windowSlots;
      windows.add({
        'tSec': _r2(_slotElapsedSec[idx]),
        'frames': _slotFrames[idx],
        'frameMs': {
          'p50': _r2(_slotP50Ms[idx]),
          'p95': _r2(_slotP95Ms[idx]),
          'p99': _r2(_slotP99Ms[idx]),
        },
        'framesOver33Ms': _slotOver33[idx],
        'stagesMs': {
          'logicDart': _r2(_slotLogicMs[idx]),
          'sceneBuild': _r2(_slotSceneMs[idx]),
          'nativeSend': _r2(_slotSendMs[idx]),
          'draw': _r2(_slotDrawMs[idx]),
        },
        'trianglesPerFrame': _slotTriangles[idx],
        'drawCallsPerFrame': _slotDrawCalls[idx],
        'memory': {
          'processMb': _r2(_slotMemoryMb[idx]),
          'availRamMb': _slotAvailRamMb[idx],
          if (_nativeHeapMb >= 0) 'nativeHeapMb': _r2(_nativeHeapMb),
          if (_javaHeapMb >= 0) 'javaHeapMb': _r2(_javaHeapMb),
          if (_totalRamMb >= 0) 'totalRamMb': _totalRamMb,
        },
        'thermal': {
          'statusCode': _slotThermalStatus[idx],
          'status': thermalStatusLabel(_slotThermalStatus[idx]),
          'headroom': _r2(_slotThermalHeadroom[idx]),
        },
        'quality': {
          'preset': qualityPresetLabel(_slotQualityPreset[idx]),
          'activeTier': effectiveTierLabel(_slotEffectiveTier[idx]),
          'renderScale': _r2(_slotRenderScale[idx]),
        },
      });
    }

    final transitions = <Map<String, Object?>>[];
    final trStart = _trCount < transitionCapacity ? 0 : _trCursor;
    for (var i = 0; i < _trCount; i++) {
      final idx = (trStart + i) % transitionCapacity;
      final m = _trMachine[idx];
      transitions.add({
        'machine': FsmMachineId.machineName(m),
        'from': FsmMachineId.stateName(m, _trFrom[idx]),
        'to': FsmMachineId.stateName(m, _trTo[idx]),
        'whenMs': _trWhenMs[idx],
      });
    }

    return {
      'schema': 'timberfall.perf.60s.v1',
      'intervalSeconds': 2,
      'maxWindowSeconds': 60,
      'windowCount': windows.length,
      'windows': windows,
      'transitions': transitions,
    };
  }

  String encodeCircularJson() => jsonEncode(toSnapshotMap());

  /// Reads a previously persisted circular file from disk (offline).
  static Map<String, dynamic>? readPersistedFileSync(String path) {
    try {
      final f = File(path);
      if (!f.existsSync()) return null;
      final raw = f.readAsStringSync();
      if (raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  void dispose() {
    _clock.stop();
    overlayRevision.dispose();
  }
}

/// Shared offline registry linking the active match's [FrameProfiler] and
/// native device/exit info for the Settings "Relatório de desempenho" screen.
class PerfDiagnosticsService {
  PerfDiagnosticsService._();
  static final PerfDiagnosticsService instance = PerfDiagnosticsService._();

  static const MethodChannel _gpuChannel = MethodChannel('timberfall/gpu');

  FrameProfiler? activeProfiler;
  String? cachedFilesDir;
  int lastNavPageIndex = 0;
  final Stopwatch appClock = Stopwatch()..start();

  // Keep lobby/menu navigation transitions ready to seed a match profiler.
  final FrameProfiler _sessionNavTracker = FrameProfiler(autoPersist: false);

  void recordAppNavigation(int pageIndex) {
    final nowMs = appClock.elapsedMilliseconds;
    lastNavPageIndex = pageIndex;
    _sessionNavTracker.observeNavigation(pageIndex, nowMs);
    activeProfiler?.observeNavigation(pageIndex, nowMs);
  }

  void attachMatchProfiler(FrameProfiler profiler) {
    // Copy recent navigation transitions into the new match profiler.
    final snap = _sessionNavTracker.toSnapshotMap();
    final navList = snap['transitions'];
    if (navList is List<Object?>) {
      for (final item in navList) {
        if (item is Map<Object?, Object?>) {
          final fromName = item['from'] as String? ?? '';
          final toName = item['to'] as String? ?? '';
          final whenMs = (item['whenMs'] as num?)?.toInt() ?? 0;
          final fromIdx = FsmMachineId.stateTables[0].indexOf(fromName);
          final toIdx = FsmMachineId.stateTables[0].indexOf(toName);
          if (fromIdx >= 0 && toIdx >= 0) {
            profiler.recordTransition(
                FsmMachineId.navigation, fromIdx, toIdx, whenMs);
          }
        }
      }
    }
    profiler.observeNavigation(lastNavPageIndex, appClock.elapsedMilliseconds);
    if (cachedFilesDir != null && cachedFilesDir!.isNotEmpty) {
      profiler.filePath ??= '$cachedFilesDir/${FrameProfiler.defaultFileName}';
    }
    activeProfiler = profiler;
  }

  void detachMatchProfiler(FrameProfiler profiler) {
    if (identical(activeProfiler, profiler)) {
      activeProfiler = null;
    }
  }

  Future<String?> resolveFilesDir() async {
    if (cachedFilesDir != null && cachedFilesDir!.isNotEmpty) {
      return cachedFilesDir;
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final info =
            await _gpuChannel.invokeMapMethod<String, dynamic>('deviceExitReport');
        final dir = info?['filesDir'] as String?;
        if (dir != null && dir.isNotEmpty) {
          cachedFilesDir = dir;
          activeProfiler?.filePath ??= '$dir/${FrameProfiler.defaultFileName}';
          return dir;
        }
      } catch (_) {}
    }
    try {
      cachedFilesDir = Directory.systemTemp.path;
      return cachedFilesDir;
    } catch (_) {
      return null;
    }
  }

  /// Builds the offline performance report (<= 8 KB) using native device/exit
  /// info and the active or persisted 60-second circular log.
  Future<String> buildCurrentReport() async {
    Map<String, dynamic>? deviceInfo;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        deviceInfo =
            await _gpuChannel.invokeMapMethod<String, dynamic>('deviceExitReport');
        final dir = deviceInfo?['filesDir'] as String?;
        if (dir != null && dir.isNotEmpty) {
          cachedFilesDir = dir;
        }
      } catch (_) {}
    }

    Map<String, dynamic>? circularData;
    final live = activeProfiler;
    if (live != null && live.recordedWindowCount > 0) {
      circularData = jsonDecode(live.encodeCircularJson()) as Map<String, dynamic>;
    } else {
      final dir = cachedFilesDir ?? await resolveFilesDir();
      if (dir != null && dir.isNotEmpty) {
        circularData = FrameProfiler.readPersistedFileSync(
          '$dir/${FrameProfiler.defaultFileName}',
        );
      }
      if (circularData == null && live != null) {
        circularData =
            jsonDecode(live.encodeCircularJson()) as Map<String, dynamic>;
      }
    }

    return PerformanceReportBuilder.buildReportText(
      deviceInfo: deviceInfo,
      circularLog: circularData,
    );
  }
}

/// Offline text formatter for the "Relatório de desempenho" screen.
/// Enforces a hard ceiling of 8 KB (`8192` UTF-8 bytes).
class PerformanceReportBuilder {
  static const int maxReportBytes = 8192;

  static String buildReportText({
    Map<String, dynamic>? deviceInfo,
    Map<String, dynamic>? circularLog,
  }) {
    final d = deviceInfo ?? const <String, dynamic>{};
    final manufacturer = _clean(d['manufacturer'], fallback: '');
    final model = _clean(d['model'], fallback: 'Modelo desconhecido');
    final device = _clean(d['device'], fallback: '-');
    final hardware = _clean(d['hardware'], fallback: '-');
    final androidRel = _clean(d['androidRelease'], fallback: 'N/D');
    final sdkInt = (d['sdkInt'] as num?)?.toInt() ?? -1;

    final totalRamMb = (d['totalRamMb'] as num?)?.toInt() ?? -1;
    final availRamMb = (d['availRamMb'] as num?)?.toInt() ?? -1;
    final nativeKb = (d['nativeHeapKb'] as num?)?.toInt() ?? -1;
    final javaKb = (d['javaHeapKb'] as num?)?.toInt() ?? -1;
    final lowMem = d['lowMemory'] == true;

    final gpuVendor = _clean(d['gpuVendor'], fallback: 'N/D');
    final gpuRenderer = _clean(d['gpuRenderer'], fallback: 'N/D');
    final gpuVersion = _clean(d['gpuVersion'], fallback: '');

    final buf = StringBuffer();
    buf.writeln('=== TIMBERFALL - RELATÓRIO DE DESEMPENHO ===');
    final fullModel =
        manufacturer.isEmpty ? model : '$manufacturer $model'.trim();
    buf.writeln('Modelo: $fullModel ($device / $hardware)');
    buf.writeln(
      sdkInt > 0
          ? 'Android: $androidRel (API $sdkInt)'
          : 'Android: $androidRel',
    );
    if (totalRamMb > 0) {
      final procParts = <String>[];
      if (nativeKb >= 0) {
        procParts.add('Nativo ${(nativeKb / 1024.0).toStringAsFixed(1)} MB');
      }
      if (javaKb >= 0) {
        procParts.add('Java ${(javaKb / 1024.0).toStringAsFixed(1)} MB');
      }
      final procStr =
          procParts.isEmpty ? '' : ' | Processo: ${procParts.join(', ')}';
      buf.writeln(
        'RAM: $totalRamMb MB total | $availRamMb MB livre${lowMem ? ' (PRESSAO DE RAM)' : ''}$procStr',
      );
    } else {
      var rssMb = 0.0;
      try {
        rssMb = ProcessInfo.currentRss / (1024.0 * 1024.0);
      } catch (_) {}
      buf.writeln(
        rssMb > 0
            ? 'RAM: total N/D | Processo RSS: ${rssMb.toStringAsFixed(1)} MB'
            : 'RAM: N/D',
      );
    }
    buf.writeln(
      gpuVersion.isEmpty
          ? 'GPU: $gpuVendor - $gpuRenderer'
          : 'GPU: $gpuVendor - $gpuRenderer ($gpuVersion)',
    );

    buf.writeln();
    buf.writeln('--- ÚLTIMO ENCERRAMENTO (getHistoricalProcessExitReasons) ---');
    final exitSupported =
        d['exitSupported'] == true || (sdkInt >= 30 && d.containsKey('hasExit'));
    if (sdkInt > 0 && sdkInt < 30 && !exitSupported) {
      buf.writeln(
          'Indisponível nesta versão do sistema (requer Android 11 / API 30+).');
    } else if (!exitSupported && sdkInt <= 0) {
      buf.writeln('Indisponível fora do Android 11+ (API 30+).');
    } else if (d['hasExit'] == true) {
      final reasonName = _clean(d['exitReasonName'], fallback: 'UNKNOWN');
      final reasonCode = (d['exitReasonCode'] as num?)?.toInt() ?? 0;
      final status = (d['exitStatus'] as num?)?.toInt() ?? 0;
      final pssKb = (d['exitPssKb'] as num?)?.toInt() ?? 0;
      final rssKb = (d['exitRssKb'] as num?)?.toInt() ?? 0;
      final tsMs = (d['exitTimestampMs'] as num?)?.toInt() ?? 0;
      final desc = _clean(d['exitDescription'], fallback: '', maxLen: 200);
      final whenStr = tsMs > 0
          ? DateTime.fromMillisecondsSinceEpoch(tsMs, isUtc: true)
              .toIso8601String()
          : 'N/D';
      buf.writeln('Motivo: $reasonName [código=$reasonCode, status=$status]');
      buf.writeln(
        'Quando: $whenStr | PSS=${(pssKb / 1024.0).toStringAsFixed(1)} MB | RSS=${(rssKb / 1024.0).toStringAsFixed(1)} MB',
      );
      if (desc.isNotEmpty) {
        buf.writeln('Descrição: $desc');
      }
    } else {
      buf.writeln(
          'Nenhum encerramento anterior registrado pelo Android (lista vazia).');
    }

    buf.writeln();
    buf.writeln('--- RESUMO DOS ÚLTIMOS 60 S DE PARTIDA ---');
    final windowsRaw = circularLog?['windows'];
    final List<Object?> windows =
        windowsRaw is List<Object?> ? windowsRaw : const <Object?>[];
    if (windows.isEmpty) {
      buf.writeln(
          'Nenhuma janela de 2 s gravada ainda. Entre numa partida por pelo menos 2 s.');
    } else {
      var totalFrames = 0;
      var totalOver33 = 0;
      var sumP50 = 0.0;
      var sumP95 = 0.0;
      var sumP99 = 0.0;
      var maxP99 = 0.0;
      var sumLogic = 0.0;
      var sumScene = 0.0;
      var sumSend = 0.0;
      var sumDraw = 0.0;
      var sumTris = 0;
      var maxTris = 0;
      var sumDraws = 0;
      var maxDraws = 0;
      var lastMem = 0.0;
      var maxMem = 0.0;
      var lastAvail = -1;
      var lastThermal = 'indisponivel';
      var lastHeadroom = -1.0;
      var lastPreset = 'N/D';
      var lastTier = 'N/D';
      var lastScale = 0.0;

      final count = windows.length;
      final firstT = _numAt(windows.first, const ['tSec']);
      final lastT = _numAt(windows.last, const ['tSec']);

      for (final item in windows) {
        if (item is! Map<Object?, Object?>) continue;
        final f = (item['frames'] as num?)?.toInt() ?? 0;
        final o33 = (item['framesOver33Ms'] as num?)?.toInt() ?? 0;
        final p50 = _numAt(item, const ['frameMs', 'p50']);
        final p95 = _numAt(item, const ['frameMs', 'p95']);
        final p99 = _numAt(item, const ['frameMs', 'p99']);
        final lg = _numAt(item, const ['stagesMs', 'logicDart']);
        final sc = _numAt(item, const ['stagesMs', 'sceneBuild']);
        final sn = _numAt(item, const ['stagesMs', 'nativeSend']);
        final dr = _numAt(item, const ['stagesMs', 'draw']);
        final tri = (item['trianglesPerFrame'] as num?)?.toInt() ?? 0;
        final dc = (item['drawCallsPerFrame'] as num?)?.toInt() ?? 0;
        final mem = _numAt(item, const ['memory', 'processMb']);
        final av = _intAt(item, const ['memory', 'availRamMb'], fallback: -1);

        totalFrames += f;
        totalOver33 += o33;
        sumP50 += p50;
        sumP95 += p95;
        sumP99 += p99;
        if (p99 > maxP99) maxP99 = p99;
        sumLogic += lg;
        sumScene += sc;
        sumSend += sn;
        sumDraw += dr;
        sumTris += tri;
        if (tri > maxTris) maxTris = tri;
        sumDraws += dc;
        if (dc > maxDraws) maxDraws = dc;
        lastMem = mem;
        if (mem > maxMem) maxMem = mem;
        if (av >= 0) lastAvail = av;

        final thMap = item['thermal'];
        if (thMap is Map<Object?, Object?>) {
          lastThermal = _clean(thMap['status'], fallback: lastThermal);
          lastHeadroom = (thMap['headroom'] as num?)?.toDouble() ?? lastHeadroom;
        }
        final qMap = item['quality'];
        if (qMap is Map<Object?, Object?>) {
          lastPreset = _clean(qMap['preset'], fallback: lastPreset);
          lastTier = _clean(qMap['activeTier'], fallback: lastTier);
          lastScale = (qMap['renderScale'] as num?)?.toDouble() ?? lastScale;
        }
      }

      final avgP50 = sumP50 / count;
      final avgP95 = sumP95 / count;
      final avgP99 = sumP99 / count;
      final avgLogic = sumLogic / count;
      final avgScene = sumScene / count;
      final avgSend = sumSend / count;
      final avgDraw = sumDraw / count;

      final stageVals = <double>[avgLogic, avgScene, avgSend, avgDraw];
      var slowestIdx = 0;
      for (var i = 1; i < stageVals.length; i++) {
        if (stageVals[i] > stageVals[slowestIdx]) slowestIdx = i;
      }

      buf.writeln(
        'Janelas gravadas (a cada 2 s): $count/${FrameProfiler.windowSlots} (t=${firstT.toStringAsFixed(1)}s .. ${lastT.toStringAsFixed(1)}s)',
      );
      buf.writeln(
        'Tempo do quadro: p50=${avgP50.toStringAsFixed(2)} ms | p95=${avgP95.toStringAsFixed(2)} ms | p99=${avgP99.toStringAsFixed(2)} ms (pico p99=${maxP99.toStringAsFixed(2)} ms)',
      );
      buf.writeln('Quadros acima de 33 ms: $totalOver33 de $totalFrames');
      buf.writeln(
        'Etapas (ms/quadro): lógica no Dart=${avgLogic.toStringAsFixed(2)} | montar a cena=${avgScene.toStringAsFixed(2)} | mandar pro renderizador nativo=${avgSend.toStringAsFixed(2)} | desenhar=${avgDraw.toStringAsFixed(2)}',
      );
      buf.writeln(
        'Etapa mais lenta: ${FrameProfiler.stageNames[slowestIdx]} (${stageVals[slowestIdx].toStringAsFixed(2)} ms)',
      );
      buf.writeln(
        'Geometria/quadro: ${(sumTris / count).round()} triângulos (pico $maxTris) | ${(sumDraws / count).round()} draw calls (pico $maxDraws)',
      );
      buf.writeln(
        'Memória na partida: processo ${lastMem.toStringAsFixed(1)} MB (pico ${maxMem.toStringAsFixed(1)} MB)${lastAvail >= 0 ? ' | RAM livre $lastAvail MB' : ''}',
      );
      buf.writeln(
        'Status térmico: $lastThermal${lastHeadroom >= 0 ? ' (headroom ${lastHeadroom.toStringAsFixed(2)})' : ''}',
      );
      buf.writeln(
        'Qualidade e escala em uso: predefinição $lastPreset -> ativo $lastTier | escala ${(lastScale * 100).round()}%',
      );

      buf.writeln();
      buf.writeln('--- AMOSTRAS DE 2 S (${windows.length}) ---');
      for (final item in windows) {
        if (item is! Map<Object?, Object?>) continue;
        final t = _numAt(item, const ['tSec']).toStringAsFixed(0);
        final p50 = _numAt(item, const ['frameMs', 'p50']).toStringAsFixed(1);
        final p95 = _numAt(item, const ['frameMs', 'p95']).toStringAsFixed(1);
        final p99 = _numAt(item, const ['frameMs', 'p99']).toStringAsFixed(1);
        final o33 = (item['framesOver33Ms'] as num?)?.toInt() ?? 0;
        final lg =
            _numAt(item, const ['stagesMs', 'logicDart']).toStringAsFixed(1);
        final sc =
            _numAt(item, const ['stagesMs', 'sceneBuild']).toStringAsFixed(1);
        final sn =
            _numAt(item, const ['stagesMs', 'nativeSend']).toStringAsFixed(1);
        final dr = _numAt(item, const ['stagesMs', 'draw']).toStringAsFixed(1);
        final tri = (item['trianglesPerFrame'] as num?)?.toInt() ?? 0;
        final dc = (item['drawCallsPerFrame'] as num?)?.toInt() ?? 0;
        final mem =
            _numAt(item, const ['memory', 'processMb']).toStringAsFixed(0);
        final thObj = item['thermal'];
        final th = thObj is Map<Object?, Object?>
            ? _clean(thObj['status'], fallback: '-')
            : '-';
        final qObj = item['quality'];
        final tier = qObj is Map<Object?, Object?>
            ? _clean(qObj['activeTier'], fallback: '-')
            : '-';
        final scl = qObj is Map<Object?, Object?>
            ? (((qObj['renderScale'] as num?) ?? 0) * 100).round()
            : 0;
        buf.writeln(
          '[${t}s] p50=$p50 p95=$p95 p99=$p99 >33=$o33 | L=$lg C=$sc E=$sn D=$dr | tri=$tri dc=$dc | ${mem}MB | $th | $tier@${scl}%',
        );
      }
    }

    final trRaw = circularLog?['transitions'];
    final List<Object?> transitions =
        trRaw is List<Object?> ? trRaw : const <Object?>[];
    buf.writeln();
    buf.writeln(
      '--- ÚLTIMAS 20 TRANSIÇÕES DA MÁQUINA DE ESTADOS (${transitions.length}) ---',
    );
    if (transitions.isEmpty) {
      buf.writeln('Nenhuma transição registrada.');
    } else {
      final start = transitions.length > 20 ? transitions.length - 20 : 0;
      for (var i = start; i < transitions.length; i++) {
        final tr = transitions[i];
        if (tr is! Map<Object?, Object?>) continue;
        final machine = _clean(tr['machine'], fallback: 'FSM');
        final from = _clean(tr['from'], fallback: '?');
        final to = _clean(tr['to'], fallback: '?');
        final whenMs = (tr['whenMs'] as num?)?.toInt() ?? 0;
        buf.writeln(
          '[${(whenMs / 1000.0).toStringAsFixed(2)}s] $machine: $from -> $to',
        );
      }
    }

    return enforceUtf8Limit(buf.toString(), maxReportBytes);
  }

  /// Truncates [input] cleanly on a line/rune boundary so its UTF-8 byte length
  /// is strictly `<= maxBytes`.
  static String enforceUtf8Limit(String input, int maxBytes) {
    final encoded = utf8.encode(input);
    if (encoded.length <= maxBytes) return input;
    const suffix = '\n[... truncado no limite de 8 KB]\n';
    final suffixBytes = utf8.encode(suffix).length;
    final budget = maxBytes - suffixBytes;
    if (budget <= 0) return '';

    final lines = input.split('\n');
    final out = StringBuffer();
    var used = 0;
    for (final line in lines) {
      final lineBytes = utf8.encode(line).length + 1;
      if (used + lineBytes > budget) break;
      out.writeln(line);
      used += lineBytes;
    }
    if (used == 0) {
      // Single ultra-long line fallback: walk runes safely within byte budget.
      for (final rune in input.runes) {
        final ch = String.fromCharCode(rune);
        final b = utf8.encode(ch).length;
        if (used + b > budget) break;
        out.write(ch);
        used += b;
      }
    }
    final result = '${out.toString().trimRight()}$suffix';
    return utf8.encode(result).length <= maxBytes ? result : '';
  }

  static String _clean(Object? value, {required String fallback, int maxLen = 96}) {
    if (value == null) return fallback;
    final s = value.toString().replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();
    if (s.isEmpty) return fallback;
    return s.length <= maxLen ? s : s.substring(0, maxLen);
  }

  static double _numAt(Object? root, List<String> path) {
    Object? cur = root;
    for (final key in path) {
      if (cur is Map<Object?, Object?>) {
        cur = cur[key];
      } else {
        return 0.0;
      }
    }
    return cur is num ? cur.toDouble() : 0.0;
  }

  static int _intAt(Object? root, List<String> path, {int fallback = 0}) {
    Object? cur = root;
    for (final key in path) {
      if (cur is Map<Object?, Object?>) {
        cur = cur[key];
      } else {
        return fallback;
      }
    }
    return cur is num ? cur.toInt() : fallback;
  }
}
