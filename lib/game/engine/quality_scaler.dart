import 'dart:math' as math;
import 'dart:typed_data';
import '../../core/profile/player_profile.dart';

/// Hysteresis, ADPF thermal headroom, first-run 10s mini-benchmark, and
/// rolling 300-frame telemetry (mean, p50, p95, p99).
class QualityScaler {
  static const int windowCapacity = 300;

  int penalty = 0, thermalPenalty = 0, samples = 0;
  double averageMs = 16.0, _window = 0;
  double lastThermalHeadroom = -1;
  int lastThermalStatus = -1;
  int _bad = 0, _good = 0;

  final Float64List _ring = Float64List(windowCapacity);
  final Float64List _scratch = Float64List(windowCapacity);
  int _ringCount = 0, _ringCursor = 0;

  double _benchElapsedMs = 0;
  int _benchSamples = 0;
  GraphicsQuality? recommendedInitialQuality;

  void sample(double ms) {
    if (ms <= 0 || ms > 250) return;
    averageMs += (ms - averageMs) * .06;
    samples++;
    _ring[_ringCursor] = ms;
    _ringCursor = (_ringCursor + 1) % windowCapacity;
    if (_ringCount < windowCapacity) _ringCount++;

    if (recommendedInitialQuality == null) {
      _benchElapsedMs += ms;
      _benchSamples++;
      if (_benchElapsedMs >= 10000 && _benchSamples >= 90) {
        final p95 = p95Ms;
        recommendedInitialQuality = p95 <= 16.8
            ? GraphicsQuality.high
            : p95 <= 25.5
                ? GraphicsQuality.medium
                : GraphicsQuality.low;
      }
    }

    _window += ms;
    if (_window < 2000 || samples < 30) return;
    _window = 0;
    if (averageMs > 19) {
      _bad++;
      _good = 0;
    } else if (averageMs < 13.5) {
      _good++;
      _bad = 0;
    } else {
      _bad = 0;
      _good = 0;
    }
    if (_bad >= 2 && penalty < 2) {
      penalty++;
      _bad = 0;
    }
    if (_good >= 6 && penalty > 0) {
      penalty--;
      _good = 0;
    }
  }

  /// Applies Android 11+ ADPF thermal headroom / status without violating the
  /// OS 10-second polling limit (enforced on the native side).
  void applyThermal({required double headroom, required int status}) {
    lastThermalHeadroom = headroom;
    lastThermalStatus = status;
    if (headroom < 0 && status < 0) {
      // Pre-API 29/30 fallback relies on frame-time penalty in sample().
      thermalPenalty = 0;
      return;
    }
    if ((headroom >= 1.0) || status >= 3) {
      thermalPenalty = 2;
    } else if ((headroom >= 0.86) || status == 2) {
      thermalPenalty = 1;
    } else if ((headroom < 0 || headroom < 0.75) && status <= 1) {
      thermalPenalty = 0;
    }
  }

  double get meanMs {
    if (_ringCount == 0) return averageMs;
    var sum = 0.0;
    for (var i = 0; i < _ringCount; i++) {
      sum += _ring[i];
    }
    return sum / _ringCount;
  }

  double _percentile(int pct) {
    if (_ringCount == 0) return averageMs;
    for (var i = 0; i < _ringCount; i++) {
      _scratch[i] = _ring[i];
    }
    final sub = _scratch.sublist(0, _ringCount)..sort();
    final idx = ((sub.length * pct) ~/ 100).clamp(0, sub.length - 1);
    return sub[idx];
  }

  double get p50Ms => _percentile(50);
  double get p95Ms => _percentile(95);
  double get p99Ms => _percentile(99);

  int level(GraphicsQuality preset) {
    final effectivePenalty = math.max(penalty, thermalPenalty);
    final lvl = 2 - preset.index + effectivePenalty;
    return lvl.clamp(0, 2);
  }

  double presetRenderScale(GraphicsQuality preset) => switch (level(preset)) {
        0 => 1.00,
        1 => 0.80,
        _ => 0.60,
      };

  static int tierFromBenchmarkMs(double meanMs, double p95Ms) {
    if (p95Ms <= 16.8 && meanMs <= 15.5) return 2;
    if (p95Ms <= 25.5 && meanMs <= 22.0) return 1;
    return 0;
  }

  int targetFps(GraphicsQuality preset) => level(preset) == 2 ? 30 : 60;

  double distance(GraphicsQuality preset) =>
      switch (level(preset)) { 0 => 90, 1 => 68, _ => 48 };

  Map<String, Object> snapshot(GraphicsQuality preset) => {
        'preset': preset.name,
        'effectiveTier': level(preset),
        'renderScale': presetRenderScale(preset),
        'targetFps': targetFps(preset),
        'samples': samples,
        'meanMs': double.parse(meanMs.toStringAsFixed(2)),
        'p50Ms': double.parse(p50Ms.toStringAsFixed(2)),
        'p95Ms': double.parse(p95Ms.toStringAsFixed(2)),
        'p99Ms': double.parse(p99Ms.toStringAsFixed(2)),
        'thermalHeadroom': lastThermalHeadroom,
        'thermalStatus': lastThermalStatus,
      };
}
