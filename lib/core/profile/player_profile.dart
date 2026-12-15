import 'dart:convert';
import 'dart:math' as math;
import 'cosmetics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum GraphicsQuality { low, medium, high }

enum ArenaMode { solo, quick, training }

/// Three explicit mobile aim modes defined by Stage 4 of the audit.
enum AimMode { manual, assisted, autoFire }

class GameSettings {
  double volume = .7;
  double cameraSensitivity = 1;
  double aimSensitivity = 0.55;
  double scopeSensitivity = 0.35;
  bool invertY = false;
  bool sound = true;
  bool lobbyMusic = true;
  bool autoPickup = true;
  bool leftHanded = false;
  bool debugBounds = false;
  bool showPerfOverlay = false;
  bool benchmarkDone = false;
  double renderScale = 0.0; // 0.0 = automatic preset (0.60 / 0.80 / 1.00)
  double hudScale = 1.0;
  double hudOpacity = 0.92;
  AimMode aimMode = AimMode.assisted;
  GraphicsQuality quality = GraphicsQuality.medium;

  bool get aimAssist => aimMode != AimMode.manual;
  set aimAssist(bool enabled) {
    aimMode = enabled ? AimMode.assisted : AimMode.manual;
  }

  double effectiveRenderScale(int effectiveQualityTier) {
    if (renderScale >= 0.50 && renderScale <= 1.0) {
      return renderScale;
    }
    return effectiveQualityTier == 0
        ? 1.0
        : effectiveQualityTier == 1
            ? 0.80
            : 0.60;
  }
}

class Appearance {
  int skin = 0;
  int backpack = 0;
  int weapon = 0;
  int extractor = 0;
  int emote = 0;
  Appearance copy() => Appearance()
    ..skin = skin
    ..backpack = backpack
    ..weapon = weapon
    ..extractor = extractor
    ..emote = emote;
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
  int get passLevel => level.clamp(1, 20).toInt();
  bool elite = false;
  int matches = 0, wins = 0, totalKills = 0, totalShots = 0, totalHits = 0;
  double get accuracy => totalShots == 0 ? 0 : 100 * totalHits / totalShots;
  final List<Map<String, dynamic>> history = [];
  final Set<String> claimed = {};
  final Set<String> owned = {
    for (final item in cosmeticCatalog)
      if (item.variant == 0 ||
          (item.kind != CosmeticKind.extractor &&
              item.kind != CosmeticKind.emote &&
              item.kind != CosmeticKind.outfit))
        item.id,
    'outfit:1'
  };

  bool owns(CosmeticItem item) => item.kind == CosmeticKind.outfit
      ? unlocked.contains(item.variant)
      : owned.contains(item.id);

  bool isEquipped(CosmeticItem item) => switch (item.kind) {
        CosmeticKind.outfit => appearance.skin == item.variant,
        CosmeticKind.backpack => appearance.backpack == item.variant,
        CosmeticKind.extractor => appearance.extractor == item.variant,
        CosmeticKind.wrap => appearance.weapon == item.variant,
        CosmeticKind.emote => appearance.emote == item.variant,
      };

  bool buyCosmetic(CosmeticItem item) {
    if (owns(item)) return false;
    final cost = item.creditPrice;
    if (cost <= 0 || coins < cost) return false;
    coins -= cost;
    owned.add(item.id);
    if (item.kind == CosmeticKind.outfit) {
      unlocked.add(item.variant);
    }
    return true;
  }

  bool buyElite() {
    if (elite || coins < 500) {
      return false;
    }
    coins -= 500;
    elite = true;
    return true;
  }

  bool claim(FieldReward reward) {
    if (reward.tier < 1 ||
        reward.tier > 20 ||
        reward.tier > passLevel ||
        (reward.elite && !elite) ||
        claimed.contains(reward.id)) {
      return false;
    }
    final canonical = FieldReward.at(reward.tier, reward.elite);
    claimed.add(canonical.id);
    coins += canonical.credits;
    final item = canonical.item;
    if (item != null) {
      owned.add(item.id);
      if (item.kind == CosmeticKind.outfit) {
        unlocked.add(item.variant);
      }
    }
    return true;
  }

  bool equip(CosmeticItem item) {
    if (!cosmeticCatalog.contains(item) || !owns(item)) {
      return false;
    }
    switch (item.kind) {
      case CosmeticKind.outfit:
        appearance.skin = item.variant;
      case CosmeticKind.backpack:
        appearance.backpack = item.variant;
      case CosmeticKind.extractor:
        appearance.extractor = item.variant;
      case CosmeticKind.wrap:
        appearance.weapon = item.variant;
      case CosmeticKind.emote:
        appearance.emote = item.variant;
    }
    return true;
  }

  void recordMatch(
      {required int eliminations,
      required bool victory,
      required int shots,
      required int hits,
      required double seconds}) {
    if (mode == ArenaMode.training) {
      return;
    }
    matches++;
    if (victory) {
      wins++;
    }
    totalKills += eliminations;
    totalShots += shots;
    totalHits += hits.clamp(0, shots).toInt();
    history.insert(0, {
      'date': DateTime.now().toUtc().toIso8601String(),
      'mode': mode.index,
      'kills': eliminations,
      'victory': victory,
      'shots': shots,
      'hits': hits.clamp(0, shots),
      'seconds': seconds.round()
    });
    if (history.length > 30) {
      history.removeRange(30, history.length);
    }
  }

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
      if (raw == null || _disposed) {
        return;
      }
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
      appearance.extractor =
          ((data['extractor'] as num?)?.toInt() ?? 0).clamp(0, 3).toInt();
      appearance.emote =
          ((data['emote'] as num?)?.toInt() ?? 0).clamp(0, 3).toInt();
      elite = data['elite'] == true;
      mode = ArenaMode
          .values[((data['mode'] as num?)?.toInt() ?? 0).clamp(0, 2).toInt()];
      matches =
          ((data['matches'] as num?)?.toInt() ?? 0).clamp(0, 10000000).toInt();
      // Reconcile pre-v2.5 migrated profiles that accumulated XP before match
      // counters existed, ensuring 0 matches never shows an impossible level > 1.
      if (!data.containsKey('matches') && xp > 0) {
        matches = math.max(1, (xp / 90).ceil());
      } else if (matches == 0 && history.isEmpty && data['schema'] == null) {
        xp = 0;
      }
      wins = ((data['wins'] as num?)?.toInt() ?? 0).clamp(0, matches).toInt();
      totalKills =
          ((data['kills'] as num?)?.toInt() ?? 0).clamp(0, 100000000).toInt();
      totalShots =
          ((data['shots'] as num?)?.toInt() ?? 0).clamp(0, 100000000).toInt();
      totalHits =
          ((data['hits'] as num?)?.toInt() ?? 0).clamp(0, totalShots).toInt();
      final savedOwned = data['owned'];
      if (savedOwned is List<dynamic>) {
        owned.addAll(savedOwned
            .whereType<String>()
            .where((id) => cosmeticCatalog.any((item) => item.id == id)));
      }
      final savedClaims = data['claimed'];
      if (savedClaims is List<dynamic>) {
        claimed.addAll(savedClaims.whereType<String>());
      }
      final savedHistory = data['history'];
      if (savedHistory is List<dynamic>) {
        history.clear();
        for (final entry in savedHistory.take(30)) {
          if (entry is Map<String, dynamic>) {
            history.add(entry);
          }
        }
      }
      if (!owned.contains('extractor:${appearance.extractor}')) {
        appearance.extractor = 0;
      }
      if (!owned.contains('emote:${appearance.emote}')) {
        appearance.emote = 0;
      }
      settings.cameraSensitivity =
          ((data['camera'] as num?)?.toDouble() ?? 1).clamp(.3, 2.5).toDouble();
      settings.aimSensitivity =
          ((data['aim'] as num?)?.toDouble() ?? .55).clamp(.2, 1.5).toDouble();
      settings.scopeSensitivity =
          ((data['scope'] as num?)?.toDouble() ?? .35).clamp(.15, 1.2).toDouble();
      settings.volume = ((data['volume'] as num?)?.toDouble() ?? .7)
          .clamp(0.0, 1.0)
          .toDouble();
      settings.invertY = data['invert'] == true;
      settings.sound = data['sound'] != false;
      settings.lobbyMusic = data['lobbyMusic'] != false;
      settings.autoPickup = data['autoPickup'] != false;
      settings.leftHanded = data['leftHanded'] == true;
      settings.showPerfOverlay = data['showPerfOverlay'] == true;
      settings.benchmarkDone = data['benchmarkDone'] == true;
      settings.renderScale = ((data['renderScale'] as num?)?.toDouble() ?? 0.0)
          .clamp(0.0, 1.0)
          .toDouble();
      settings.hudScale = ((data['hudScale'] as num?)?.toDouble() ?? 1.0)
          .clamp(0.8, 1.25)
          .toDouble();
      settings.hudOpacity = ((data['hudOpacity'] as num?)?.toDouble() ?? 0.92)
          .clamp(0.45, 1.0)
          .toDouble();
      settings.aimMode = AimMode.values[
          ((data['aimMode'] as num?)?.toInt() ?? 1).clamp(0, 2).toInt()];
      settings.quality = GraphicsQuality.values[
          ((data['quality'] as num?)?.toInt() ?? 1).clamp(0, 2).toInt()];
      final legacyOwned = data['unlocked'];
      if (legacyOwned is List<Object?>) {
        unlocked.addAll(
            legacyOwned.whereType<int>().where((id) => id >= 0 && id < 4));
      }
      if (!unlocked.contains(appearance.skin)) {
        appearance.skin = 0;
      }
      if (migrating) {
        await prefs.setString(storageKey, jsonEncode(data));
      }
      if (!_disposed) {
        notifyListeners();
      }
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
    if (_disposed) {
      return;
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          storageKey,
          jsonEncode({
            'schema': 5,
            'extractor': appearance.extractor,
            'emote': appearance.emote,
            'elite': elite,
            'owned': owned.toList(),
            'claimed': claimed.toList(),
            'mode': mode.index,
            'matches': matches,
            'wins': wins,
            'kills': totalKills,
            'shots': totalShots,
            'hits': totalHits,
            'history': history,
            'volume': settings.volume,
            'xp': xp,
            'coins': coins,
            'skin': appearance.skin,
            'backpack': appearance.backpack,
            'weapon': appearance.weapon,
            'camera': settings.cameraSensitivity,
            'aim': settings.aimSensitivity,
            'scope': settings.scopeSensitivity,
            'invert': settings.invertY,
            'quality': settings.quality.index,
            'sound': settings.sound,
            'lobbyMusic': settings.lobbyMusic,
            'autoPickup': settings.autoPickup,
            'leftHanded': settings.leftHanded,
            'showPerfOverlay': settings.showPerfOverlay,
            'benchmarkDone': settings.benchmarkDone,
            'renderScale': settings.renderScale,
            'hudScale': settings.hudScale,
            'hudOpacity': settings.hudOpacity,
            'aimMode': settings.aimMode.index,
            'unlocked': unlocked.toList(),
          }));
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  bool unlock(int id) {
    if (id < 2 || id > 3 || unlocked.contains(id) || coins < 150) {
      return false;
    }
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
