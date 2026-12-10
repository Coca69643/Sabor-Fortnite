import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sabor_royale/core/profile/player_profile.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => TestDefaultBinaryMessengerBinding
      .instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
          const MethodChannel('zerivolt/platform'), null));

  test('profile survives a new instance with rewards, ownership and settings',
      () async {
    final first = PlayerProfile();
    first.unlock(2);
    first.appearance.skin = 2;
    first.appearance.weapon = 1;
    first.appearance.backpack = 2;
    first.reward(eliminations: 3, victory: true);
    first.settings.cameraSensitivity = 1.8;
    first.settings.volume = .24;
    first.settings.invertY = true;
    first.settings.quality = GraphicsQuality.low;
    await first.save();
    first.dispose();
    final restored = PlayerProfile();
    await restored.load();
    expect(restored.xp, 265);
    expect(restored.level, 2);
    expect(restored.coins, 215);
    expect(restored.unlocked, contains(2));
    expect(restored.appearance.skin, 2);
    expect(restored.appearance.weapon, 1);
    expect(restored.appearance.backpack, 2);
    expect(restored.settings.cameraSensitivity, 1.8);
    expect(restored.settings.volume, .24);
    expect(restored.settings.invertY, isTrue);
    expect(restored.settings.quality, GraphicsQuality.low);
    restored.dispose();
  });
  test('v2 native JSON migrates once, with existing values intact', () async {
    var reads = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('zerivolt/platform'),
            (call) async {
      reads++;
      return jsonEncode({
        'xp': 700,
        'coins': 400,
        'skin': 3,
        'unlocked': [0, 1, 3],
        'camera': 1.4,
        'sound': false
      });
    });
    final profile = PlayerProfile();
    await profile.load();
    expect(profile.xp, 700);
    expect(profile.appearance.skin, 3);
    expect(profile.settings.sound, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(PlayerProfile.storageKey), isNotNull);
    final second = PlayerProfile();
    await second.load();
    expect(reads, 1);
    expect(second.coins, 400);
    profile.dispose();
    second.dispose();
  });
  test('malformed stored profile keeps usable defaults', () async {
    SharedPreferences.setMockInitialValues(
        {PlayerProfile.storageKey: 'broken JSON'});
    final profile = PlayerProfile();
    await profile.load();
    expect(profile.level, 1);
    expect(profile.settings.volume, .7);
    profile.dispose();
  });
}
