import 'package:flutter_test/flutter_test.dart';
import 'package:sabor_royale/game/controllers/game_controller.dart';
import 'package:sabor_royale/game/engine/math3d.dart';
import 'package:sabor_royale/game/engine/world.dart';
import 'package:sabor_royale/game/entities/entities.dart';

void tick(GameController game, double seconds) {
  for (var i = 0; i < (seconds * 60).ceil(); i++) {
    game.update(1 / 60);
  }
}

void main() {
  late GameController game;
  setUp(() => game = GameController(aerialDrop: false));
  tearDown(() => game.dispose());

  test('world starts with seven bots, drops and a safe spawn', () {
    expect(game.world.aliveBots, 7);
    expect(game.world.loot.length, greaterThan(5));
    expect(game.world.blocked(game.world.player.position), isFalse);
    expect(game.outsideStorm, isFalse);
  });

  test('movement is relative to yaw and diagonal speed is normalized', () {
    game.world.obstacles.clear();
    final start = game.world.player.position;
    game.movement = const Offset(1, -1);
    tick(game, 1);
    expect(
      horizontalDistance(start, game.world.player.position),
      inInclusiveRange(7.5, 8.2),
    );
  });

  test('reload transfers reserve only once and preserves ammunition', () {
    game.magazine = 5;
    game.reserve = 12;
    game.reload();
    game.reload();
    tick(game, 1);
    expect(game.magazine, 5);
    tick(game, 1);
    expect(game.magazine, 17);
    expect(game.reserve, 0);
  });

  test('jump returns to ground without sinking', () {
    game.jump();
    tick(game, 0.2);
    expect(game.world.player.position.y, greaterThan(0));
    tick(game, 1);
    expect(game.world.player.position.y, 0);
    expect(game.world.player.grounded, isTrue);
  });

  test(
    'build spends selected material, blocks duplicate placement and rays',
    () {
      game.toggleMode();
      final before = game.world.obstacles.length;
      final preview = game.buildPreview;
      game.build();
      expect(game.world.obstacles.length, before + 1);
      expect(game.wood, 80);
      expect(game.validBuild, isFalse);
      final hit = game.world.obstacleHit(
        preview.position + const Vec3(0, 1, -4),
        const Vec3(0, 0, 1),
        game.world.obstacles.last,
      );
      expect(hit, isNotNull);
      tick(game, 0.6);
      game.build();
      expect(game.wood, 80);
    },
  );

  test('ramps use an inclined floor and triangular ray volume', () {
    final world = GameWorld()..obstacles.clear();
    const ramp = Obstacle(
      position: Vec3.zero,
      size: Vec3(4, 3, 6),
      kind: ObstacleKind.ramp,
    );
    world.obstacles.add(ramp);
    expect(world.floorAt(const Vec3(0, 1.5, 0), 1.5), 1.5);
    expect(
      world.obstacleHit(const Vec3(0, 2.5, -4), const Vec3(0, 0, 1), ramp),
      closeTo(6, 0.001),
    );
    expect(
      world.obstacleHit(const Vec3(0, 4, -4), const Vec3(0, 0, 1), ramp),
      isNull,
    );
  });

  test('storm closes to a bounded radius and damages shield before health', () {
    game.world.elapsed = 420;
    expect(game.world.stormRadius, 8);
    game.world.player.position = const Vec3(78, 0, 78);
    game.world.player.shield = 4;
    tick(game, 1);
    expect(game.world.player.shield, 0);
    expect(game.world.player.health, closeTo(96, 0.1));
    game.world.elapsed = 999;
    expect(game.world.stormRadius, 8);
  });

  test('pause freezes world and clears held controls', () {
    game.movement = const Offset(1, 0);
    game.firing = true;
    game.setPaused(true);
    tick(game, 1);
    expect(game.world.elapsed, 0);
    expect(game.movement, Offset.zero);
    expect(game.firing, isFalse);
  });

  test('hitscan eliminates a visible bot and consumes ammunition', () {
    game.world.obstacles.clear();
    for (final bot in game.world.bots.skip(1)) {
      bot.health = 0;
    }
    game.world.bots.first.position = Vec3(game.camera.position.x, 0, 10);
    game.world.bots.first.health =
        WeaponStats.damage(WeaponSlot.rifle, WeaponRarity.common).toDouble();
    game.world.bots.first.shield = 0;
    game.firing = true;
    tick(game, 0.55);
    expect(game.eliminations, 1);
    expect(game.phase, MatchPhase.victory);
    expect(game.magazine, lessThan(30));
  });

  test('health drops are collected only when useful', () {
    game.world.loot.clear();
    final drop = Loot(game.world.player.position, LootKind.health);
    game.world.loot.add(drop);
    game.update(1 / 60);
    expect(drop.collected, isFalse);
    game.world.player.health = 50;
    game.update(1 / 60);
    expect(drop.collected, isTrue);
    expect(game.world.player.health, 90);
  });

  test('elimination and victory end simulation', () {
    game.world.player.health = 0;
    game.update(1 / 60);
    expect(game.phase, MatchPhase.eliminated);
    final elapsed = game.world.elapsed;
    tick(game, 1);
    expect(game.world.elapsed, elapsed);
  });
}
