import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum GameSound {
  step,
  rifle,
  shotgun,
  pickaxe,
  shieldBreak,
  chest,
  build,
  storm,
  jump,
  heal,
  hitmarker
}

/// Pre-generated PCM assets + audioplayers low-latency pools. No synthesis/IO
/// on the game tick. Platform/mute failures never stop simulation.
class AudioManager {
  bool enabled = true;
  double masterVolume = .7;
  bool _disposed = false;
  final Map<GameSound, AudioPool> _pools = {};
  final List<StopFunction> _stops = [];
  final Map<GameSound, int> _voices = {};
  Future<void> initialize() async {
    try {
      for (final sound in GameSound.values) {
        if (_disposed) return;
        final pool = await AudioPool.create(
            source: AssetSource('audio/${sound.name}.wav'),
            maxPlayers: 3,
            minPlayers: 1,
            playerMode: PlayerMode.lowLatency);
        if (_disposed) {
          await pool.dispose();
          return;
        }
        _pools[sound] = pool;
      }
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    } catch (error) {
      debugPrint('TIMBERFALL audio disabled safely: $error');
    }
  }

  Future<void> play(GameSound sound,
      {double volume = .6, double pitch = 1}) async {
    if (_disposed ||
        !enabled ||
        masterVolume <= 0 ||
        (_voices[sound] ?? 0) >= 3) {
      return;
    }
    final pool = _pools[sound];
    if (pool == null) return;
    _voices[sound] = (_voices[sound] ?? 0) + 1;
    try {
      final stop = await pool.start(
          volume: (volume * masterVolume).clamp(0.0, 1.0).toDouble());
      if (_disposed || !enabled) {
        await stop();
        return;
      }
      _stops.add(stop);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      _stops.remove(stop);
      // SoundPool/lowLatency does NOT send onPlayerComplete to AudioPool.
      // Explicitly return the voice; otherwise each shot leaks an AudioPlayer
      // and its FramePositionUpdater despite the audible WAV having ended.
      await stop();
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    } catch (error) {
      debugPrint('TIMBERFALL audio playback fallback: $error');
    } finally {
      _voices[sound] = (_voices[sound] ?? 1) - 1;
    }
  }

  Future<void> pause() async {
    final stops = List<StopFunction>.of(_stops);
    _stops.clear();
    for (final stop in stops) {
      try {
        await stop();
      } catch (_) {/* Device/plugin teardown. */}
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    await pause();
    for (final pool in _pools.values) {
      try {
        await pool.dispose();
      } catch (_) {/* Safe on unsupported targets. */}
    }
    _pools.clear();
  }
}
