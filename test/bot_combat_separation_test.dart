import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:sabor_royale/core/profile/player_profile.dart';
import 'package:sabor_royale/game/controllers/game_controller.dart';
import 'package:sabor_royale/game/engine/math3d.dart';
import 'package:sabor_royale/game/engine/terrain.dart';
import 'package:sabor_royale/game/entities/entities.dart';
import 'package:sabor_royale/game/fsm/bot_fsm.dart';

void main() {
  test(
      'smoke: two bots on opposite sides of an open arena engage and attack each other',
      () {
    final game = GameController(aerialDrop: false);
    addTearDown(game.dispose);
    game.world.obstacles.clear();
    game.world.loot.clear();

    // Keep player far away and silent so only the two bots interact.
    game.world.player.position = Vec3(0, Terrain.height(0, 120), 120);
    game.world.player.crouching = true;
    game.world.player.velocity = Vec3.zero;
    for (var i = 2; i < game.world.bots.length; i++) {
      final extra = game.world.bots[i];
      extra.health = 0;
      extra.shield = 0;
      extra.brain.transition(BotState.eliminated);
    }

    // Flat 56m x 56m arena plateau around (0, 3, -55).
    final a = game.world.bots[0];
    final b = game.world.bots[1];
    a.position = Vec3(-18, Terrain.height(-18, -55), -55);
    b.position = Vec3(18, Terrain.height(18, -55), -55);
    a.yaw = math.pi / 2;
    b.yaw = -math.pi / 2;
    a.patrolTarget = const Vec3(0, 3, -55);
    b.patrolTarget = const Vec3(0, 3, -55);
    a.health = 100;
    a.shield = 100;
    b.health = 100;
    b.shield = 100;
    a.shotCooldown = 0.2;
    b.shotCooldown = 0.2;

    final startGap = horizontalDistance(a.position, b.position);
    var aTargetedB = false, bTargetedA = false;
    var aEnteredCombat = false, bEnteredCombat = false;
    var minGap = startGap;

    for (var step = 0;
        step < 900 &&
            a.alive &&
            b.alive &&
            (a.health + a.shield >= 200 || b.health + b.shield >= 200);
        step++) {
      game.update(1 / 60);
      final gap = horizontalDistance(a.position, b.position);
      if (gap < minGap) {
        minGap = gap;
      }
      if (identical(a.brain.currentTarget, b)) {
        aTargetedB = true;
      }
      if (identical(b.brain.currentTarget, a)) {
        bTargetedA = true;
      }
      if (a.brain.state == BotState.engage ||
          a.brain.state == BotState.strafe ||
          a.brain.state == BotState.takeCover ||
          a.brain.state == BotState.flee) {
        aEnteredCombat = true;
      }
      if (b.brain.state == BotState.engage ||
          b.brain.state == BotState.strafe ||
          b.brain.state == BotState.takeCover ||
          b.brain.state == BotState.flee) {
        bEnteredCombat = true;
      }
    }

    expect(aTargetedB, isTrue);
    expect(bTargetedA, isTrue);
    expect(aEnteredCombat, isTrue);
    expect(bEnteredCombat, isTrue);
    expect(a.burstShots, greaterThan(0));
    expect(b.burstShots, greaterThan(0));
    expect(a.health + a.shield, lessThan(200));
    expect(b.health + b.shield, lessThan(200));
    expect(minGap, lessThan(startGap));

    // Continue until elimination and verify bot-vs-bot kill feed entry.
    for (var step = 0; step < 2400 && a.alive && b.alive; step++) {
      game.update(1 / 60);
    }
    expect(a.alive && b.alive, isFalse);
    expect(game.eliminations, 0);
    expect(
      game.killFeed.any((e) =>
          (e.killer == 'ECO-1' && e.victim == 'ECO-2') ||
          (e.killer == 'ECO-2' && e.victim == 'ECO-1')),
      isTrue,
    );
  });

  test(
      'target priority, gunshot investigation and damage reaction (turn, cover, low-HP flee)',
      () {
    final game = GameController(aerialDrop: false);
    addTearDown(game.dispose);
    game.world.obstacles.clear();
    game.world.loot.clear();
    for (var i = 3; i < game.world.bots.length; i++) {
      game.world.bots[i].health = 0;
      game.world.bots[i].brain.transition(BotState.eliminated);
    }

    final observer = game.world.bots[0];
    final nearBot = game.world.bots[1];
    final farDuelist = game.world.bots[2];

    // 1. Nearest visible target wins (bot at 12m beats player at 34m; player at 8m beats bot at 12m).
    observer.position = Vec3(0, Terrain.height(0, 0), 0);
    observer.yaw = 0;
    nearBot.position = Vec3(0, Terrain.height(0, 12), 12);
    nearBot.shotCooldown = 99;
    farDuelist.position = Vec3(0, Terrain.height(0, -130), -130);
    game.world.player.position = Vec3(5, Terrain.height(5, 34), 34);
    game.update(1 / 60);
    expect(identical(observer.combatTarget, nearBot), isTrue);

    game.world.player.position = Vec3(0, Terrain.height(0, 8), 8);
    game.update(1 / 60);
    expect(identical(observer.combatTarget, game.world.player), isTrue);

    // 2. Gunshot behind opaque wall makes unengaged bot investigate shot origin.
    game.world.player.position = Vec3(0, Terrain.height(0, 120), 120);
    game.world.player.crouching = true;
    observer.combatTarget = null;
    observer.lastKnownTargetPos = null;
    observer.targetMemoryRemaining = 0;
    observer.heardRemaining = 0;
    observer.heardPosition = null;
    observer.hadLineOfSight = false;
    observer.hurtRemaining = 0;
    observer.position = Vec3(-16, Terrain.height(-16, -55), -55);
    observer.yaw = -math.pi / 2;

    game.world.obstacles.add(Obstacle(
      position: Vec3(0, Terrain.height(0, -55) - 1, -55),
      size: const Vec3(1.2, 8, 30),
      kind: ObstacleKind.wall,
    ));
    nearBot.position = Vec3(14, Terrain.height(14, -55), -55);
    nearBot.yaw = 0;
    nearBot.reactionRemaining = 0;
    nearBot.shotCooldown = 0;
    farDuelist.position = Vec3(14, Terrain.height(14, -51), -51);
    farDuelist.shotCooldown = 99;
    farDuelist.health = 100;
    farDuelist.shield = 100;

    // Tick 1: nearBot (bots[1]) fires and broadcasts gunshot; Tick 2: observer (bots[0]) enters investigate.
    game.update(1 / 60);
    game.update(1 / 60);
    expect(observer.heardRemaining, greaterThan(0));
    expect(observer.heardPosition, isNotNull);
    expect(observer.brain.state, BotState.investigate);

    // 3. Damage reaction: victim shot from behind turns to shooter, seeks cover, and flees when HP < 32.
    game.world.obstacles.clear();
    game.world.obstacles.add(Obstacle(
      position: Vec3(5, Terrain.height(5, -53), -53),
      size: const Vec3(3, 3, 3),
      kind: ObstacleKind.crate,
    ));
    final attacker = nearBot;
    final victim = farDuelist;
    victim.position = Vec3(0, Terrain.height(0, -55), -55);
    victim.yaw = 0; // Facing +Z, away from attacker at z = -60.
    victim.shield = 0;
    victim.health = 75;
    victim.hurtRemaining = 0;
    victim.coverCooldown = 0;
    victim.combatTarget = null;

    attacker.position = Vec3(0, Terrain.height(0, -60), -60);
    attacker.yaw = 0; // Facing +Z straight at victim's back (5m < 6.5m).
    attacker.shotCooldown = 0;
    attacker.reactionRemaining = 0;

    game.update(1 / 60);
    expect(victim.health, lessThan(75));
    expect(identical(victim.lastAttacker, attacker), isTrue);
    // Victim turned ~180 deg toward -Z (yaw near +-pi) to face the shooter.
    expect(math.cos(victim.yaw - math.pi), greaterThan(0.9));
    expect(victim.brain.state, BotState.takeCover);

    // Drop victim health below 32 -> transitions to flee away from shooter.
    game.world.obstacles.clear();
    victim.health = 24;
    victim.cover = null;
    final distBeforeFlee =
        horizontalDistance(victim.position, attacker.position);
    attacker.shotCooldown = 99;
    for (var i = 0; i < 35; i++) {
      game.update(1 / 60);
    }
    expect(victim.brain.state, BotState.flee);
    expect(
      horizontalDistance(victim.position, attacker.position),
      greaterThan(distBeforeFlee),
    );
  });

  test(
      'smoke: multiple bots stacked in an enclosed room separate within seconds without reallocating buffers',
      () {
    final game = GameController(aerialDrop: false);
    addTearDown(game.dispose);
    game.world.obstacles.clear();
    game.world.loot.clear();
    game.world.player.position = Vec3(0, Terrain.height(0, -135), -135);
    game.world.player.crouching = true;

    const cx = 0.0, cz = 40.0;
    final baseY = Terrain.height(cx, cz) - 1.5;
    // Closed 8m x 8m four-wall room around (0, y, 40).
    game.world.obstacles.addAll([
      Obstacle(
          position: Vec3(cx - 4, baseY, cz),
          size: const Vec3(0.8, 5, 8.8),
          kind: ObstacleKind.wall),
      Obstacle(
          position: Vec3(cx + 4, baseY, cz),
          size: const Vec3(0.8, 5, 8.8),
          kind: ObstacleKind.wall),
      Obstacle(
          position: Vec3(cx, baseY, cz - 4),
          size: const Vec3(8.8, 5, 0.8),
          kind: ObstacleKind.wall),
      Obstacle(
          position: Vec3(cx, baseY, cz + 4),
          size: const Vec3(8.8, 5, 0.8),
          kind: ObstacleKind.wall),
    ]);

    final spawn = Vec3(cx, Terrain.height(cx, cz), cz);
    for (var i = 0; i < game.world.bots.length; i++) {
      final b = game.world.bots[i];
      b.position = spawn;
      b.patrolTarget = spawn;
      b.health = 5000;
      b.shield = 5000;
      b.shotCooldown = 999;
    }

    final idsBefore = game.world.spatial.actorIdsBuffer;
    final dataBefore = game.world.spatial.actorDataBuffer;

    // Step 3 seconds (180 ticks) and verify smooth separation inside the room.
    for (var step = 0; step < 180; step++) {
      game.update(1 / 60);
    }

    expect(identical(game.world.spatial.actorIdsBuffer, idsBefore), isTrue);
    expect(identical(game.world.spatial.actorDataBuffer, dataBefore), isTrue);

    var minPairDist = double.infinity;
    for (var i = 0; i < game.world.bots.length; i++) {
      final a = game.world.bots[i];
      expect((a.position.x - cx).abs(), lessThan(3.6));
      expect((a.position.z - cz).abs(), lessThan(3.6));
      for (var j = i + 1; j < game.world.bots.length; j++) {
        final d = horizontalDistance(a.position, game.world.bots[j].position);
        if (d < minPairDist) {
          minPairDist = d;
        }
      }
    }
    expect(minPairDist, greaterThan(0.82));
  });

  test('smoke: player walking straight into a bot never passes through it', () {
    // 1. Stationary bot (training mode) backed by a wall: player cannot cross past z = bot.z.
    final stationary = GameController(
      aerialDrop: false,
      mode: ArenaMode.training,
    );
    addTearDown(stationary.dispose);
    stationary.world.obstacles.clear();
    stationary.world.loot.clear();
    for (var i = 1; i < stationary.world.bots.length; i++) {
      stationary.world.bots[i].position = const Vec3(90, 0, 90);
    }

    final y0 = Terrain.height(0, 0);
    stationary.world.obstacles.add(Obstacle(
      position: Vec3(0, y0 - 1.5, 1.25),
      size: const Vec3(6, 5, 0.8),
      kind: ObstacleKind.wall,
    ));

    final dummy = stationary.world.bots.first;
    dummy.position = Vec3(0, y0, 0);
    dummy.patrolTarget = dummy.position;

    final p1 = stationary.world.player;
    p1.position = Vec3(0, Terrain.height(0, -3.2), -3.2);
    p1.yaw = 0; // Facing +Z directly through the bot at z = 0.
    stationary.sprint = true;
    stationary.movement = const Offset(0, -1);

    for (var step = 0; step < 120; step++) {
      stationary.update(1 / 60);
      expect(horizontalDistance(p1.position, dummy.position),
          greaterThanOrEqualTo(0.84));
      expect(p1.position.z, lessThan(dummy.position.z - 0.75));
    }

    // 2. Live combat bot (solo mode): sprinting continuously into a moving bot never overlaps it.
    final live = GameController(aerialDrop: false);
    addTearDown(live.dispose);
    live.world.obstacles.clear();
    live.world.loot.clear();
    for (var i = 1; i < live.world.bots.length; i++) {
      live.world.bots[i].health = 0;
      live.world.bots[i].brain.transition(BotState.eliminated);
    }
    final activeBot = live.world.bots.first;
    activeBot.position = Vec3(0, y0, 0);
    activeBot.shotCooldown = 999;
    final p2 = live.world.player;
    p2.position = Vec3(0, Terrain.height(0, -3.2), -3.2);
    live.sprint = true;
    live.movement = const Offset(0, -1);

    for (var step = 0; step < 120; step++) {
      final toBot = activeBot.position - p2.position;
      p2.yaw = math.atan2(toBot.x, toBot.z);
      activeBot.shotCooldown = 999;
      live.update(1 / 60);
      expect(horizontalDistance(p2.position, activeBot.position),
          greaterThanOrEqualTo(0.84));
    }
  });
}
