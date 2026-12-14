import 'dart:math' as math;
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../engine/math3d.dart';
import '../entities/entities.dart';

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
  hitmarker,
  headshot,
  kill,
  damage,
  lobbyMusic,
}

/// Hybrid audio engine: native Android SoundPool (`timberfall/audio`) for
/// zero-allocation low-latency stereo + pitch-varied SFX, with `AudioPool`
/// fallback and looped `AudioPlayer` for ambient lobby music.
class AudioManager {
  static const MethodChannel _nativeChannel = MethodChannel('timberfall/audio');
  static const List<double> _variations = [0.94, 1.00, 1.06];

  bool enabled = true;
  bool musicEnabled = true;
  double masterVolume = .7;
  bool _disposed = false;
  int _variationCursor = 0;

  final Map<GameSound, AudioPool> _pools = {};
  final List<StopFunction> _stops = [];
  final Map<GameSound, int> _voices = {};
  AudioPlayer? _musicPlayer;
  bool _musicPlaying = false;

  Future<void> initialize() async {
    try {
      for (final sound in GameSound.values) {
        if (_disposed) return;
        if (sound == GameSound.lobbyMusic) continue;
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

  double nextVariation([double basePitch = 1.0]) {
    final factor = _variations[_variationCursor % _variations.length];
    _variationCursor = (_variationCursor + 1) & 0x7fffffff;
    return (basePitch * factor).clamp(0.55, 1.95).toDouble();
  }

  /// Computes distance-attenuated left/right stereo gains for 3D world cues.
  ({double left, double right, double gain}) spatialize({
    required Vec3 listener,
    required double listenerYaw,
    required Vec3 source,
    double maxDistance = 58.0,
    double baseVolume = 0.75,
  }) {
    final dx = source.x - listener.x;
    final dy = source.y - listener.y;
    final dz = source.z - listener.z;
    final dist = math.sqrt(dx * dx + dy * dy + dz * dz);
    if (dist >= maxDistance) {
      return (left: 0.0, right: 0.0, gain: 0.0);
    }
    final norm = (1.0 - dist / maxDistance).clamp(0.0, 1.0);
    final falloff = math.pow(norm, 1.55).toDouble();
    final gain = (baseVolume * falloff * masterVolume).clamp(0.0, 1.0).toDouble();
    // Listener right vector at yaw (where +Z is forward at yaw=0, +X is right).
    final rightX = -math.cos(listenerYaw);
    final rightZ = math.sin(listenerYaw);
    final horiz = math.max(0.001, math.sqrt(dx * dx + dz * dz));
    final pan = ((dx * rightX + dz * rightZ) / horiz).clamp(-1.0, 1.0);
    final left = (gain * (1.0 - pan * 0.48)).clamp(0.0, 1.0).toDouble();
    final right = (gain * (1.0 + pan * 0.48)).clamp(0.0, 1.0).toDouble();
    return (left: left, right: right, gain: gain);
  }

  Future<void> playFootstep({
    MaterialKind? surface,
    double volume = 0.28,
    Vec3? listener,
    double listenerYaw = 0,
    Vec3? source,
  }) {
    final surfacePitch = switch (surface) {
      MaterialKind.metal => 1.40,
      MaterialKind.stone => 1.20,
      MaterialKind.wood => 1.04,
      null => 0.86,
    };
    if (listener != null && source != null) {
      return playSpatial(
        GameSound.step,
        listener: listener,
        listenerYaw: listenerYaw,
        source: source,
        maxDistance: 34,
        volume: volume,
        pitch: surfacePitch,
      );
    }
    return play(GameSound.step, volume: volume, pitch: surfacePitch);
  }

  Future<void> playSpatial(
    GameSound sound, {
    required Vec3 listener,
    required double listenerYaw,
    required Vec3 source,
    double maxDistance = 58.0,
    double volume = 0.75,
    double pitch = 1.0,
  }) async {
    if (_disposed || !enabled || masterVolume <= 0) return;
    final mix = spatialize(
      listener: listener,
      listenerYaw: listenerYaw,
      source: source,
      maxDistance: maxDistance,
      baseVolume: volume,
    );
    if (mix.gain < 0.015) return;
    final rate = nextVariation(pitch);
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final played = await _nativeChannel.invokeMethod<bool>('play', {
          'cue': sound.name,
          'left': mix.left,
          'right': mix.right,
          'rate': rate,
          'priority': sound == GameSound.headshot || sound == GameSound.kill ? 2 : 1,
        });
        if (played == true) return;
      } on MissingPluginException {
        // Fallback to AudioPool below.
      } on PlatformException {
        // Fallback to AudioPool below.
      }
    }
    await _playFallbackPool(sound, mix.gain);
  }

  Future<void> play(GameSound sound,
      {double volume = .6, double pitch = 1}) async {
    if (_disposed || !enabled || masterVolume <= 0) {
      return;
    }
    if (sound == GameSound.lobbyMusic) {
      await setLobbyMusic(true);
      return;
    }
    final gain = (volume * masterVolume).clamp(0.0, 1.0).toDouble();
    final rate = nextVariation(pitch);
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final played = await _nativeChannel.invokeMethod<bool>('play', {
          'cue': sound.name,
          'left': gain,
          'right': gain,
          'rate': rate,
          'priority':
              sound == GameSound.headshot || sound == GameSound.kill ? 2 : 1,
        });
        if (played == true) return;
      } on MissingPluginException {
        // Fallback to AudioPool below.
      } on PlatformException {
        // Fallback to AudioPool below.
      }
    }
    await _playFallbackPool(sound, gain);
  }

  Future<void> _playFallbackPool(GameSound sound, double gain) async {
    if ((_voices[sound] ?? 0) >= 3) return;
    final pool = _pools[sound];
    if (pool == null) return;
    _voices[sound] = (_voices[sound] ?? 0) + 1;
    try {
      final stop = await pool.start(volume: gain);
      if (_disposed || !enabled) {
        await stop();
        return;
      }
      _stops.add(stop);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      _stops.remove(stop);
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

  Future<void> setLobbyMusic(bool active) async {
    if (_disposed) return;
    final shouldPlay = active && enabled && musicEnabled && masterVolume > 0.01;
    final vol = (0.26 * masterVolume).clamp(0.0, 1.0).toDouble();
    try {
      await _nativeChannel.invokeMethod<bool>('setLobbyMusic', <String, Object>{
        'active': shouldPlay,
        'volume': vol,
      });
      _musicPlaying = shouldPlay;
      return;
    } on MissingPluginException {
      // Non-Android / unit test fallback below.
    } on PlatformException {
      // Fallback below.
    }
    if (!shouldPlay) {
      if (_musicPlaying) {
        _musicPlaying = false;
        try {
          await _musicPlayer?.pause();
        } catch (_) {}
      }
      return;
    }
    try {
      final player = _musicPlayer ??= AudioPlayer();
      await player.setReleaseMode(ReleaseMode.loop);
      await player.setVolume(vol);
      if (!_musicPlaying) {
        _musicPlaying = true;
        await player.play(AssetSource('audio/lobbyMusic.wav'));
      }
    } on MissingPluginException {
      _musicPlaying = false;
    } on PlatformException {
      _musicPlaying = false;
    } catch (_) {
      _musicPlaying = false;
    }
  }

  Future<void> pause() async {
    await setLobbyMusic(false);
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
    try {
      await _musicPlayer?.dispose();
    } catch (_) {}
    _musicPlayer = null;
    for (final pool in _pools.values) {
      try {
        await pool.dispose();
      } catch (_) {/* Safe on unsupported targets. */}
    }
    _pools.clear();
  }
}
