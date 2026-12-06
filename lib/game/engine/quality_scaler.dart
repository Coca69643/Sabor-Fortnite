import '../../core/profile/player_profile.dart';

/// Hysteresis and cooldown prevent quality flapping. Measures whole Flutter
/// frame timings, not just simulation wall time. Never changes saved preference.
class QualityScaler {
  int penalty = 0, samples = 0;
  double averageMs = 16.0, _window = 0;
  int _bad = 0, _good = 0;
  double get resolution => penalty == 0
      ? 1
      : penalty == 1
          ? .85
          : .7;
  void sample(double ms) {
    if (ms <= 0 || ms > 250) return;
    averageMs += (ms - averageMs) * .06;
    samples++;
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

  int level(GraphicsQuality preset) {
    final level = 2 - preset.index + penalty;
    return level.clamp(0, 2);
  }

  double distance(GraphicsQuality preset) =>
      switch (level(preset)) { 0 => 90, 1 => 68, _ => 48 };
}
