import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:sabor_royale/game/controllers/game_controller.dart';
import 'package:sabor_royale/game/engine/math3d.dart';
import 'package:sabor_royale/game/engine/island_pois.dart';
import 'package:sabor_royale/game/engine/world.dart';
import 'package:sabor_royale/game/entities/entities.dart';

void main() {
  late GameController game;
  setUp(() => game = GameController(aerialDrop: false));
  tearDown(() => game.dispose());
  void clearArena() {
    game.world.obstacles.clear();
    game.world.loot.clear();
    for (final bot in game.world.bots) {
      bot.position = Vec3(60.0 + bot.id, 0, 65);
    }
  }

  void tick(double seconds) {
    for (var i = 0; i < (seconds * 60).ceil(); i++) {
      game.update(1 / 60);
    }
  }

  test('extractor gathers only the hit deposit, with finite resource yield',
      () {
    clearArena();
    game.selectSlot(WeaponSlot.pickaxe);
    final p = game.world.player.position;
    game.world.obstacles.add(Obstacle(
        position: p + const Vec3(0, 0, 2),
        size: const Vec3(3, 7, 3),
        kind: ObstacleKind.tree));
    final beforeWood = game.wood, beforeStone = game.stone;
    game.firing = true;
    game.update(1 / 60);
    expect(game.effects.particles, isNotEmpty);
    tick(3.2);
    game.firing = false;
    expect(game.wood, beforeWood + 72);
    expect(game.stone, beforeStone);
    expect(game.world.obstacles.where((o) => o.kind == ObstacleKind.tree),
        isEmpty);
  });
  test('rock and wall impacts award stone and Ferragem separately', () {
    clearArena();
    final p = game.world.player.position;
    for (final kind in [ObstacleKind.rock, ObstacleKind.wall]) {
      game.world.obstacles
        ..clear()
        ..add(Obstacle(
            position: p + const Vec3(0, 0, 2),
            size: const Vec3(2, 2, .4),
            kind: kind));
      game.gather();
    }
    expect(game.stone, 70);
    expect(game.metal, 48);
    expect(game.wood, 100);
  });
  test('floor consumes selected metal; invalid placement consumes nothing', () {
    clearArena();
    game.toggleMode();
    game.selectBuild(BuildKind.floor);
    game.material = MaterialKind.metal;
    game.build();
    expect(game.metal, 20);
    expect(game.world.obstacles.single.kind, ObstacleKind.floor);
    tick(.6);
    game.build();
    expect(game.metal, 20);
  });
  test('all rarities change both real damage and cadence', () {
    for (final slot in [WeaponSlot.rifle, WeaponSlot.shotgun]) {
      for (var i = 1; i < 4; i++) {
        expect(WeaponStats.damage(slot, WeaponRarity.values[i]),
            greaterThan(WeaponStats.damage(slot, WeaponRarity.values[i - 1])));
        expect(WeaponStats.cooldown(slot, WeaponRarity.values[i]),
            lessThan(WeaponStats.cooldown(slot, WeaponRarity.values[i - 1])));
      }
    }
  });
  test('shotgun fires six nonparallel pellets for one shell', () {
    clearArena();
    game.selectSlot(WeaponSlot.shotgun);
    game.firing = true;
    game.update(1 / 60);
    expect(game.magazine, 7);
    expect(game.world.tracers.length, 6);
    final a = (game.world.tracers.first.end - game.world.tracers.first.start)
        .normalized;
    final b = (game.world.tracers.last.end - game.world.tracers.last.start)
        .normalized;
    expect(a.dot(b), lessThan(.999));
  });
  test('camera projects feet above inventory in normal landscape framing', () {
    clearArena();
    final camera = game.camera;
    final feet = camera.toView(game.world.player.position);
    final screenY = .5 - feet.y * camera.focalScale / feet.z;
    expect(screenY, lessThan(.835));
    expect(screenY, greaterThan(.5));
  });
  test('central tower guarantees epic and legendary chests; POIs are distinct',
      () {
    final loot = game.world.loot.where((l) =>
        horizontalDistance(l.position, IslandPois.tower) < 4 &&
        l.kind == LootKind.chest);
    expect(loot.map((l) => l.rarity),
        containsAll([WeaponRarity.epic, WeaponRarity.legendary]));
    for (var i = 0; i < 4; i++) {
      expect(game.world.poiAt(IslandPois.centers[i]), IslandPois.names[i]);
    }
  });
  test('solar house ramp meets its walkable roof', () {
    final center = IslandPois.village + const Vec3(-6, 0, 0);
    var y = 0.0;
    for (var z = -9.95; z <= -1; z += .1) {
      final p = center + Vec3(2.2, y, z);
      y = game.world.floorAt(p, y);
    }
    expect(y, closeTo(3.4 + GameWorld.terrainHeight(center.x, center.z), .02));
  });
  test('bots seek nearby loot and damage provokes a defensive wall', () {
    clearArena();
    final bot = game.world.bots.first;
    bot.position = Vec3(0, GameWorld.terrainHeight(0, 40), 40);
    final loot = Loot(bot.position + const Vec3(0, 0, 1), LootKind.chest,
        rarity: WeaponRarity.epic);
    game.world.loot.add(loot);
    tick(.9);
    expect(loot.collected, isTrue);
    expect(bot.rarity, WeaponRarity.epic);
    bot.hurtRemaining = .5;
    bot.health = 70;
    game.update(1 / 60);
    expect(bot.builtCover, isTrue);
    expect(game.world.obstacles.any((o) => o.built), isTrue);
  });
  test('bot-on-bot death enters kill feed without crediting player', () {
    clearArena();
    final a = game.world.bots[0], b = game.world.bots[1];
    a.position = Vec3(0, GameWorld.terrainHeight(0, 40), 40);
    b.position = Vec3(0, GameWorld.terrainHeight(0, 44), 44);
    a.shotCooldown = 0;
    b.shield = 0;
    b.health = 1;
    game.update(1 / 60);
    expect(b.alive, isFalse);
    expect(game.eliminations, 0);
    expect(game.killFeed.any((e) => e.killer == 'ECO-1' && e.victim == 'ECO-2'),
        isTrue);
  });
  test('lagoon bridge connects to ramps without a jump', () {
    final world = GameWorld();
    var y = 0.0;
    for (var z = -16.4; z < 0; z += .1) {
      final p = IslandPois.lagoon + Vec3(0, y, z);
      y = world.floorAt(p, y);
    }
    expect(y, closeTo(.95, .02));
  });
  test('solar roof is accessible through actual movement without jumping', () {
    final center = IslandPois.village + const Vec3(-6, 0, 0);
    game.world.player.position = center + const Vec3(2.2, 0, -10.5);
    game.movement = const Offset(0, -1);
    tick(1.3);
    expect(game.world.player.position.z, greaterThan(center.z - 2));
    expect(game.world.player.position.y,
        closeTo(3.4 + GameWorld.terrainHeight(center.x, center.z), .02));
    expect(game.world.player.grounded, isTrue);
  });
  test('body hit stays white and counts only effective damage', () {
    clearArena();
    final bot = game.world.bots.first;
    bot.position = Vec3(game.camera.position.x, 0, 10);
    bot.shield = 0;
    bot.health = 20;
    final cam = game.camera;
    game.pitch =
        math.atan2(.95 - cam.position.y, bot.position.z - cam.position.z);
    game.cameraRig.reset();
    game.firing = true;
    game.update(1 / 60);
    expect(game.hitMarker, greaterThan(0));
    expect(game.headshotMarker, isFalse);
    expect(game.damageDealt, 20);
    expect(game.eliminations, 1);
  });
  test('headshots set the gold hit marker and deal bonus damage', () {
    clearArena();
    final bot = game.world.bots.first;
    bot.position = Vec3(game.camera.position.x, 0, 10);
    bot.shield = 0;
    bot.health = 100;
    final cam = game.camera;
    game.pitch =
        math.atan2(1.82 - cam.position.y, bot.position.z - cam.position.z);
    game.cameraRig.reset();
    game.firing = true;
    game.update(1 / 60);
    expect(game.hitMarker, greaterThan(0));
    expect(game.headshotMarker, isTrue);
    expect(game.damageDealt, greaterThan(28));
  });
}
