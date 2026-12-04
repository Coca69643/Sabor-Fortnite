import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum GraphicsQuality { low, medium, high }

enum ArenaMode { solo, quick }

class GameSettings {
  double cameraSensitivity = 1;
  double aimSensitivity = 0.55;
  bool invertY = false;
  bool sound = true;
  GraphicsQuality quality = GraphicsQuality.medium;
}

class Appearance {
  int skin = 0;
  int backpack = 0;
  int weapon = 0;
  static const skinColors = [0xFF36DDCA, 0xFFF38B63, 0xFFB293FF, 0xFFF3CA64];
  static const weaponColors = [0xFFFFDC78, 0xFF7EE9FF, 0xFFF49CF5];
}

/// Android-native SharedPreferences via a tiny plugin-free MethodChannel.
/// Missing channel on tests/other targets falls back to session storage.
class PlayerProfile extends ChangeNotifier {
  bool _disposed = false;
  final settings = GameSettings();
  final appearance = Appearance();
  ArenaMode mode = ArenaMode.solo;
  int xp = 0;
  int coins = 200;
  final Set<int> unlocked = {0, 1};
  static const _channel = MethodChannel('zerivolt/platform');
  int get level => 1 + xp ~/ 250;

  Future<void> load() async {
    try {
      final raw = await _channel.invokeMethod<String>('loadProfile');
      if (raw == null || _disposed) return;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      xp = ((data['xp'] as num?)?.toInt() ?? 0).clamp(0, 10000000).toInt();
      coins =
          ((data['coins'] as num?)?.toInt() ?? 200).clamp(0, 10000000).toInt();
      appearance.skin =
          ((data['skin'] as num?)?.toInt() ?? 0).clamp(0, 3).toInt();
      appearance.backpack =
          ((data['backpack'] as num?)?.toInt() ?? 0).clamp(0, 2).toInt();
      appearance.weapon =
          ((data['weapon'] as num?)?.toInt() ?? 0).clamp(0, 2).toInt();
      settings.cameraSensitivity =
          ((data['camera'] as num?)?.toDouble() ?? 1).clamp(.3, 2.5).toDouble();
      settings.aimSensitivity =
          ((data['aim'] as num?)?.toDouble() ?? .55).clamp(.2, 1.5).toDouble();
      settings.invertY = data['invert'] == true;
      settings.sound = data['sound'] != false;
      settings.quality = GraphicsQuality.values[
          ((data['quality'] as num?)?.toInt() ?? 1).clamp(0, 2).toInt()];
      final owned = data['unlocked'];
      if (owned is List<Object?>) {
        unlocked
            .addAll(owned.whereType<int>().where((id) => id >= 0 && id < 4));
      }
      if (!unlocked.contains(appearance.skin)) appearance.skin = 0;
      notifyListeners();
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    } on FormatException {
      return;
    } on TypeError {
      return;
    }
  }

  Future<void> save() async {
    if (_disposed) return;
    notifyListeners();
    try {
      await _channel.invokeMethod<void>(
          'saveProfile',
          jsonEncode({
            'xp': xp,
            'coins': coins,
            'skin': appearance.skin,
            'backpack': appearance.backpack,
            'weapon': appearance.weapon,
            'camera': settings.cameraSensitivity,
            'aim': settings.aimSensitivity,
            'invert': settings.invertY,
            'quality': settings.quality.index,
            'sound': settings.sound,
            'unlocked': unlocked.toList(),
          }));
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  bool unlock(int id) {
    if (id < 2 || id > 3 || unlocked.contains(id) || coins < 150) return false;
    coins -= 150;
    unlocked.add(id);
    return true;
  }

  void reward({required int eliminations, required bool victory}) {
    xp += 40 + eliminations * 25 + (victory ? 150 : 0);
    coins += 20 + eliminations * 15 + (victory ? 100 : 0);
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
