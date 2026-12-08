import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:sabor_royale/game/controllers/character_controller.dart';
import 'package:sabor_royale/game/controllers/bot_navigation.dart';
import 'package:sabor_royale/game/controllers/game_controller.dart';
import 'package:sabor_royale/game/engine/terrain.dart';
import 'package:sabor_royale/game/engine/world.dart';
import 'package:sabor_royale/game/engine/world_regions.dart';
import 'package:sabor_royale/game/engine/math3d.dart';
import 'package:sabor_royale/game/entities/entities.dart';

void main() {
  test('momentum accelerates, brakes and normalizes camera-relative diagonal',
      () {
    final world = GameWorld()..obstacles.clear();
    final controller = CharacterController();
    final p = world.player;
    controller.move(world, const Vec3(0, 0, 1), 8.2, 1 / 60);
    expect(p.velocity.length, inExclusiveRange(0, 8.2));
    for (var i = 0; i < 60; i++) {
      controller.move(world, const Vec3(0, 0, 1), 8.2, 1 / 60);
    }
    expect(p.velocity.length, closeTo(8.2, .01));
    final before = p.position;
    controller.move(world, Vec3.zero, 8.2, 1 / 60);
    expect(horizontalDistance(before, p.position), greaterThan(0));
    for (var i = 0; i < 30; i++) {
      controller.move(world, Vec3.zero, 8.2, 1 / 60);
    }
    expect(p.velocity.length, lessThan(.02));
  });
  test('responsive jump has real apex and settles on exact ground normal', () {
    final world = GameWorld()..obstacles.clear();
    final controller = CharacterController();
    final p = world.player;
    controller.requestJump();
    var apex = 0.0;
    for (var i = 0; i < 90; i++) {
      controller.move(world, Vec3.zero, 8, 1 / 60);
      CharacterController.vertical(world, p, 1 / 60);
      apex = math.max(apex, p.position.y);
    }
    expect(apex, inInclusiveRange(1.3, 1.5));
    expect(p.grounded, isTrue);
    expect(p.position.y, Terrain.height(p.position.x, p.position.z));
    expect(p.groundNormal.length, closeTo(1, 1e-8));
  });
  test(
      'terrain normal matches the actual triangle and resting on hills never drifts',
      () {
    final world = GameWorld()..obstacles.clear();
    final p = world.player;
    for (final x in [52.2, 112.5, -123.2]) {
      p.position = Vec3(x, Terrain.height(x, 63.4), 63.4);
      final start = p.position;
      for (var i = 0; i < 60; i++) {
        CharacterController.vertical(world, p, 1 / 60);
      }
      expect(p.position.distanceTo(start), lessThan(1e-8));
      final n = Terrain.normal(x, 63.4);
      const epsilon = .001;
      final slope =
          (Terrain.height(x + epsilon, 63.4) - Terrain.height(x, 63.4)) /
              epsilon;
      expect(-n.x / n.y, closeTo(slope, 1e-6));
    }
  });
  test('bot side probes avoid a tree and net-progress watchdog jumps at 0.8s',
      () {
    final world = GameWorld()..obstacles.clear();
    final bot = Bot(Vec3.zero, id: 0, patrolTarget: const Vec3(0, 0, 10));
    world.obstacles.add(const Obstacle(
        position: Vec3(0, 0, 1.4),
        size: Vec3(4, 8, 4),
        kind: ObstacleKind.tree));
    final nav = BotNavigation();
    final direction = nav.steer(world, bot, bot.patrolTarget, 1 / 60);
    expect(direction.x.abs(), greaterThan(.1));
    expect(world.traversable(bot, bot.position + direction * .35), isTrue);
    // Simulate genuinely blocked movement; small side-to-side jitter must not reset net progress.
    for (var i = 0; i < 49; i++) {
      nav.steer(world, bot, bot.patrolTarget, 1 / 60);
    }
    expect(bot.unstuckCount, 1);
    expect(bot.verticalSpeed, 9);
    expect(bot.grounded, isFalse);
    expect(bot.avoidDirection.dot(const Vec3(0, 0, 1)).abs(), lessThan(.01));
  });
  test(
      'expanded GLB footprint is four times the previous area and roads are actual meshes',
      () {
    expect(Terrain.extent * 2, 384);
    final b = File('assets/models/island_world.glb').readAsBytesSync();
    final length = b[12] | b[13] << 8 | b[14] << 16 | b[15] << 24;
    final glb = jsonDecode(utf8.decode(b.sublist(20, 20 + length)))
        as Map<String, dynamic>;
    final accessors = glb['accessors'] as List<dynamic>;
    var minX = double.infinity, maxX = -double.infinity;
    for (final dynamic node in glb['nodes'] as List<dynamic>) {
      if (!(node['name'] as String).startsWith('terrain_')) continue;
      final int position = glb['meshes'][node['mesh']]['primitives'][0]
          ['attributes']['POSITION'] as int;
      final dynamic accessor = accessors[position];
      minX = math.min(minX, (accessor['min'][0] as num).toDouble());
      maxX = math.max(maxX, (accessor['max'][0] as num).toDouble());
    }
    expect(maxX - minX, 384);
    expect(glb['nodes'].any((dynamic n) => n['name'] == 'Roads'), isTrue);
  });
  test(
      'all six town houses have open doors and walkable internal stairs to rooftop',
      () {
    final world = GameWorld();
    final p = world.player;
    for (final center in WorldRegions.houses) {
      final y = Terrain.height(center.x, center.z);
      p.position = Vec3(center.x, y, center.z - 7.3);
      p.grounded = true;
      p.verticalSpeed = 0;
      final path = [
        center + Vec3(0, y, -4.9),
        center + Vec3(3.8, y, -4.9),
        center + Vec3(3.8, y + 3.4, 1.8),
        center + Vec3(0, y + 3.4, 1.8),
        center + Vec3(0, y + 3.4, -4.9),
        center + Vec3(-3.8, y + 3.4, -4.9),
        center + Vec3(-3.8, y + 6.8, 1.8)
      ];
      for (final goal in path) {
        for (var i = 0;
            i < 250 && horizontalDistance(p.position, goal) > .07;
            i++) {
          final delta = Vec3(goal.x - p.position.x, 0, goal.z - p.position.z);
          world.move(p, delta.normalized * math.min(.08, delta.length));
          CharacterController.vertical(world, p, 1 / 60);
        }
        expect(horizontalDistance(p.position, goal), lessThan(.12),
            reason:
                'House ${center.x},${center.z}; goal ${goal.x},${goal.y},${goal.z}; actual ${p.position.x},${p.position.y},${p.position.z}');
      }
      expect(p.position.y, closeTo(y + 6.8, .04));
    }
    expect(world.obstacles.length, lessThan(767));
  });
  test(
      'touch aim assistance is slight and cannot acquire targets through a wall',
      () {
    final game = GameController(aerialDrop: false);
    addTearDown(game.dispose);
    game.world.obstacles.clear();
    for (final bot in game.world.bots) {
      bot.health = 0;
    }
    final bot = game.world.bots.first..health = 100;
    bot.position = const Vec3(.5, 3.85, 25);
    const origin = Vec3(0, 5, 0), forward = Vec3(0, 0, 1);
    final assisted = game.assistedDirection(origin, forward);
    expect(assisted.x, inExclusiveRange(0, .02));
    game.world.obstacles.add(const Obstacle(
        position: Vec3(0, 0, 10),
        size: Vec3(4, 8, .4),
        kind: ObstacleKind.wall));
    expect(game.assistedDirection(origin, forward).x, 0);
  });
  test('backpedal keeps torso and hips forward and reverses the leg gait', () {
    final game = GameController(aerialDrop: false);
    addTearDown(game.dispose);
    game.world.obstacles.clear();
    game.world.loot.clear();
    for (final bot in game.world.bots) {
      bot.position = const Vec3(140, 0, 140);
    }
    game.movement = const Offset(0, 1);
    for (var i = 0; i < 60; i++) {
      game.update(1 / 60);
    }
    expect(game.world.player.position.z, lessThan(-10));
    expect(game.world.player.yaw, 0);
    expect(game.world.player.legsYaw.abs(), lessThan(.1));
    expect(game.world.player.pose.gait, lessThan(0));
  });
  test('bots fire bursts while strafing and prioritize fleeing the storm', () {
    final game = GameController(aerialDrop: false);
    addTearDown(game.dispose);
    game.world.obstacles.clear();
    game.world.loot.clear();
    for (final bot in game.world.bots) {
      bot.position = const Vec3(140, 0, 140);
    }
    final bot = game.world.bots.first;
    bot.position = Vec3(0, Terrain.height(0, 5), 5);
    bot.shotCooldown = 0;
    for (var i = 0; i < 144; i++) {
      game.update(1 / 60);
    }
    expect(bot.burstShots, greaterThanOrEqualTo(4));
    expect(bot.position.x.abs(), greaterThan(1));
    game.world.elapsed = 300;
    bot.position = Vec3(140, Terrain.height(140, 0), 0);
    bot.grounded = true;
    final before = bot.position.x;
    for (var i = 0; i < 60; i++) {
      game.update(1 / 60);
    }
    expect(bot.position.x, lessThan(before - 3));
  });
  test(
      'forest bridge connects both river banks through continuous physical ramps',
      () {
    final world = GameWorld();
    final p = world.player;
    p.position = Vec3(-85, Terrain.height(-85, -19), -19);
    var highest = p.position.y;
    for (var i = 0; i < 510; i++) {
      world.move(p, const Vec3(0, 0, -.08));
      CharacterController.vertical(world, p, 1 / 60);
      highest = math.max(highest, p.position.y);
    }
    expect(p.position.z, lessThan(-58));
    expect(highest, closeTo(4.2, .05));
    expect(p.grounded, isTrue);
  });
}
