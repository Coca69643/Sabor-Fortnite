import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum GraphicsQuality { low, medium, high }

enum ArenaMode { solo, quick }

class GameSettings {
  double volume = .7;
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
  static const skinColors = [0xFF8A9A65, 0xFFB77552, 0xFF7394A0, 0xFFD1AE5A];
  static const weaponColors = [0xFFB79B60, 0xFF7B8C8D, 0xFF986C4E];
}

/// Persistent shared_preferences profile, migrating the v2 native JSON once.
class PlayerProfile extends ChangeNotifier {
  bool _disposed = false;
  final settings = GameSettings();
  final appearance = Appearance();
  ArenaMode mode = ArenaMode.solo;
  int xp = 0;
  int coins = 200;
  final Set<int> unlocked = {0, 1};
  static const _legacyChannel = MethodChannel('zerivolt/platform');
  static const storageKey = 'zerivolt.profile.v3';
  int get level => 1 + xp ~/ 250;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      var raw = prefs.getString(storageKey);
      var migrating = false;
      if (raw == null) {
        try {
          raw = await _legacyChannel.invokeMethod<String>('loadProfile');
        } on MissingPluginException {
          raw = null;
        } on PlatformException {
          raw = null;
        }
        migrating = raw != null;
      }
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
      settings.volume = ((data['volume'] as num?)?.toDouble() ?? .7)
          .clamp(0.0, 1.0)
          .toDouble();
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
      if (migrating) await prefs.setString(storageKey, jsonEncode(data));
      if (!_disposed) notifyListeners();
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
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          storageKey,
          jsonEncode({
            'schema': 3,
            'volume': settings.volume,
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

  MatchReward reward({required int eliminations, required bool victory}) {
    final reward = MatchReward(
        previousXp: xp,
        xp: 40 + eliminations * 25 + (victory ? 150 : 0),
        coins: 20 + eliminations * 15 + (victory ? 100 : 0));
    xp += reward.xp;
    coins += reward.coins;
    return reward;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class MatchReward {
  const MatchReward(
      {required this.previousXp, required this.xp, required this.coins});
  final int previousXp, xp, coins;
}
