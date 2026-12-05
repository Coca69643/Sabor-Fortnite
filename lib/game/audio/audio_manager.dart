import 'dart:math' as math;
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
  heal
}

/// WAV PCM synthesis in an isolate, Android SoundPool mixing (max 8 voices).
/// No downloaded audio, plugin dependency or per-shot decoding/IO.
class AudioManager {
  static const _channel = MethodChannel('zerivolt/platform');
  bool enabled = true;
  double masterVolume = .7;
  bool _ready = false;
  bool _disposed = false;

  Future<void> initialize() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final waves = await compute(synthesizeSounds, 0);
      if (_disposed) return;
      await _channel.invokeMethod<void>('prepareAudio', waves);
      if (_disposed) {
        await _channel.invokeMethod<void>('releaseAudio');
      } else {
        _ready = true;
      }
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  Future<void> play(GameSound sound,
      {double volume = .6, double pitch = 1}) async {
    if (!_ready || !enabled || _disposed) return;
    try {
      await _channel.invokeMethod<void>('playSound', {
        'name': sound.name,
        'volume': (volume * masterVolume).clamp(0.0, 1.0),
        'rate': pitch.clamp(.5, 2.0),
      });
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  Future<void> pause() async {
    if (!_ready) return;
    try {
      await _channel.invokeMethod<void>('pauseAudio');
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    if (!_ready) return;
    try {
      await _channel.invokeMethod<void>('releaseAudio');
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
    _ready = false;
  }
}

Map<String, Uint8List> synthesizeSounds(int seed) {
  final random = math.Random(seed);
  return {
    for (final sound in GameSound.values)
      sound.name: synthesizeWav(sound, random)
  };
}

Uint8List synthesizeWav(GameSound sound, math.Random random) {
  const rate = 22050;
  final duration = switch (sound) {
    GameSound.shotgun => .32,
    GameSound.shieldBreak => .42,
    GameSound.chest => .6,
    GameSound.storm => .7,
    GameSound.heal => .45,
    _ => .16,
  };
  final samples = (duration * rate).round();
  final bytes = ByteData(44 + samples * 2);
  void ascii(int offset, String s) {
    for (var i = 0; i < s.length; i++) {
      bytes.setUint8(offset + i, s.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  bytes.setUint32(4, 36 + samples * 2, Endian.little);
  ascii(8, 'WAVEfmt ');
  bytes.setUint32(16, 16, Endian.little);
  bytes.setUint16(20, 1, Endian.little);
  bytes.setUint16(22, 1, Endian.little);
  bytes.setUint32(24, rate, Endian.little);
  bytes.setUint32(28, rate * 2, Endian.little);
  bytes.setUint16(32, 2, Endian.little);
  bytes.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  bytes.setUint32(40, samples * 2, Endian.little);
  for (var i = 0; i < samples; i++) {
    final t = i / rate;
    final u = i / samples;
    final noise = random.nextDouble() * 2 - 1;
    final envelope = math.min(1.0, t * 400) * math.pow(1 - u, 2.3);
    final wave = switch (sound) {
      GameSound.step => noise * .25 + math.sin(t * 2 * math.pi * 85) * .35,
      GameSound.rifle =>
        noise * .65 + math.sin(2 * math.pi * (180 * t - 350 * t * t)) * .35,
      GameSound.shotgun => noise * .8 + math.sin(t * 2 * math.pi * 68) * .5,
      GameSound.pickaxe => math.sin(t * 2 * math.pi * 360) * .4 + noise * .2,
      GameSound.shieldBreak =>
        math.sin(2 * math.pi * (1400 * t - 1300 * t * t)) * .5 + noise * .4,
      GameSound.chest => math.sin(t *
              2 *
              math.pi *
              (u < .3
                  ? 523
                  : u < .6
                      ? 659
                      : 784)) *
          .6,
      GameSound.build => math.sin(t * 2 * math.pi * 240) * .4 + noise * .25,
      GameSound.storm =>
        math.sin(t * 2 * math.pi * 220) * math.sin(t * 20) * .6,
      GameSound.jump => math.sin(2 * math.pi * (180 * t + 1400 * t * t)) * .45,
      GameSound.heal => math.sin(2 * math.pi * (600 * t + 500 * t * t)) * .5,
    };
    bytes.setInt16(44 + i * 2,
        (wave * envelope * 24000).clamp(-32767, 32767).round(), Endian.little);
  }
  return bytes.buffer.asUint8List();
}
