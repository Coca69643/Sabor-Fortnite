import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../engine/camera.dart';
import '../engine/math3d.dart';
import '../engine/world.dart';
import '../entities/entities.dart';

/// Deterministic simulation independent of widget layout and ticker ownership.
/// Renderer listens at frame rate; HUD listens at 10 Hz or on explicit actions.
class GameController extends ChangeNotifier {
  GameController({int seed = 42}) : world = GameWorld(seed: seed);
  final GameWorld world;
  final hud = ValueNotifier<int>(0);
  MatchPhase phase = MatchPhase.playing;
  Offset movement = Offset.zero;
  double pitch = -0.08;
  double sensitivity = 1;
  bool firing = false;
  bool building = false;
  bool paused = false;
  BuildKind buildKind = BuildKind.wall;
  MaterialKind material = MaterialKind.wood;
  int magazine = 30;
  int reserve = 120;
  int wood = 100;
  int stone = 60;
  int eliminations = 0;
  double reloadRemaining = 0;
  double hitMarker = 0;
  double damageFlash = 0;
  double _shotCooldown = 0;
  double _hudElapsed = 0;
  double _messageRemaining = 5;
  String message = 'Pegue os drops. Sobreviva. Seja o último!';
  final math.Random _random = math.Random(81);

  GameCamera get camera => GameCamera.follow(world, pitch);
  int get materials => material == MaterialKind.wood ? wood : stone;
  bool get outsideStorm =>
      horizontalDistance(world.player.position, Vec3.zero) > world.stormRadius;
  bool get canBuild =>
      building &&
      materials >= 20 &&
      world.obstacles.where((o) => o.built).length < 48;

  void look(Offset delta) {
    if (paused || phase != MatchPhase.playing) return;
    world.player.yaw = wrapAngle(
      world.player.yaw + delta.dx * 0.005 * sensitivity,
    );
    pitch =
        (pitch - delta.dy * 0.004 * sensitivity).clamp(-0.75, 0.65).toDouble();
  }

  void jump() {
    if (world.player.grounded && !paused && phase == MatchPhase.playing) {
      world.player.verticalSpeed = 7;
      world.player.grounded = false;
    }
  }

  void toggleMode() {
    building = !building;
    firing = false;
    hud.value++;
  }

  void selectBuild(BuildKind value) {
    buildKind = value;
    hud.value++;
  }

  void toggleMaterial() {
    material =
        material == MaterialKind.wood ? MaterialKind.stone : MaterialKind.wood;
    hud.value++;
  }

  void reload() {
    if (reloadRemaining > 0 || magazine == 30 || reserve == 0 || paused) return;
    reloadRemaining = 1.65;
    hud.value++;
  }

  void setPaused(bool value) {
    paused = value;
    movement = Offset.zero;
    firing = false;
    hud.value++;
  }

  void announce(String text) {
    message = text;
    _messageRemaining = 2.8;
    hud.value++;
  }

  Obstacle get buildPreview {
    final player = world.player;
    final position =
        player.position + const Vec3(0, 0, 4.4).rotateY(player.yaw);
    return Obstacle(
      position: Vec3(position.x, 0, position.z),
      size: buildKind == BuildKind.wall
          ? const Vec3(4, 3.2, 0.4)
          : const Vec3(4, 3, 5),
      kind: buildKind == BuildKind.wall ? ObstacleKind.wall : ObstacleKind.ramp,
      yaw: player.yaw,
      built: true,
      stone: material == MaterialKind.stone,
    );
  }

  bool get validBuild {
    final preview = buildPreview;
    if (preview.position.x.abs() > 75 || preview.position.z.abs() > 75) {
      return false;
    }
    for (final o in world.obstacles) {
      if (horizontalDistance(o.position, preview.position) < 2.8) return false;
    }
    for (final bot in world.bots) {
      if (bot.alive &&
          horizontalDistance(bot.position, preview.position) < 2.6) {
        return false;
      }
    }
    return true;
  }

  void build() {
    if (paused || phase != MatchPhase.playing || _shotCooldown > 0) return;
    if (!canBuild) {
      announce(
        materials < 20
            ? 'Materiais insuficientes! Custo: 20.'
            : 'Limite de 48 construções.',
      );
      return;
    }
    if (!validBuild) {
      announce('Local ocupado. Procure um espaço livre.');
      return;
    }
    world.obstacles.add(buildPreview);
    if (material == MaterialKind.wood) {
      wood -= 20;
    } else {
      stone -= 20;
    }
    _shotCooldown = 0.45;
    hud.value++;
  }

  void update(double delta) {
    if (paused || phase != MatchPhase.playing) return;
    final dt = delta.clamp(0.0, 1 / 30).toDouble();
    world.elapsed += dt;
    _shotCooldown = math.max(0, _shotCooldown - dt);
    hitMarker = math.max(0, hitMarker - dt);
    damageFlash = math.max(0, damageFlash - dt);
    _messageRemaining -= dt;
    if (_messageRemaining <= 0) message = '';
    world.tracers.removeWhere((t) => (t.remaining -= dt) <= 0);
    final player = world.player;
    final length = movement.distance;
    if (length > 0.03) {
      final input = length > 1 ? movement / length : movement;
      final velocity =
          Vec3(input.dx, 0, -input.dy).rotateY(player.yaw) * (7.3 * dt);
      world.move(player, velocity);
    }
    _gravity(player, dt);
    if (reloadRemaining > 0) {
      reloadRemaining = math.max(0, reloadRemaining - dt);
      if (reloadRemaining == 0) {
        final amount = math.min(30 - magazine, reserve);
        magazine += amount;
        reserve -= amount;
      }
    }
    if (firing) {
      if (building) {
        build();
      } else {
        _shoot();
      }
    }
    for (final bot in world.bots) {
      if (bot.alive) _updateBot(bot, dt);
    }
    if (outsideStorm) _damage(player, dt * 8);
    for (final bot in world.bots) {
      if (bot.alive &&
          horizontalDistance(bot.position, Vec3.zero) > world.stormRadius) {
        bot.health = math.max(0, bot.health - dt * 10);
      }
    }
    if (player.alive) _collectLoot();
    if (!player.alive) {
      phase = MatchPhase.eliminated;
    } else if (world.aliveBots == 0) {
      phase = MatchPhase.victory;
    }
    _hudElapsed += dt;
    if (_hudElapsed >= 0.1 || phase != MatchPhase.playing) {
      _hudElapsed = 0;
      hud.value++;
    }
    notifyListeners();
  }

  void _gravity(Actor actor, double dt) {
    final floor = world.floorAt(actor.position, actor.position.y);
    if (actor.position.y <= floor + 0.12 && actor.verticalSpeed <= 0) {
      actor.position = Vec3(actor.position.x, floor, actor.position.z);
      actor.verticalSpeed = 0;
      actor.grounded = true;
    } else {
      actor.grounded = false;
    }
    if (!actor.grounded) {
      actor.verticalSpeed -= 19 * dt;
      final y = math.max(floor, actor.position.y + actor.verticalSpeed * dt);
      actor.position = Vec3(actor.position.x, y, actor.position.z);
      if (y <= floor) {
        actor.grounded = true;
        actor.verticalSpeed = 0;
      }
    }
  }

  void _shoot() {
    if (_shotCooldown > 0 || reloadRemaining > 0) return;
    if (magazine == 0) {
      reload();
      return;
    }
    magazine--;
    _shotCooldown = 0.17;
    final cam = camera;
    var distance = world.raycastObstacles(cam.position, cam.forward, 100);
    for (final bot in world.bots) {
      if (!bot.alive) continue;
      final hit = raySphere(
        cam.position,
        cam.forward,
        bot.position + const Vec3(0, 1.1, 0),
        0.85,
      );
      if (hit != null && hit < distance) distance = hit;
    }
    final target = cam.position + cam.forward * distance;
    final muzzle = world.player.position +
        const Vec3(0.4, 1.38, 0.8).rotateY(world.player.yaw);
    final direction = (target - muzzle).normalized;
    var bulletDistance = world.raycastObstacles(
      muzzle,
      direction,
      muzzle.distanceTo(target) + 0.2,
    );
    Bot? victim;
    for (final bot in world.bots) {
      if (!bot.alive) continue;
      final hit = raySphere(
        muzzle,
        direction,
        bot.position + const Vec3(0, 1.1, 0),
        0.86,
      );
      if (hit != null && hit < bulletDistance) {
        bulletDistance = hit;
        victim = bot;
      }
    }
    world.tracers.add(Tracer(muzzle, muzzle + direction * bulletDistance));
    if (victim != null) {
      victim.health = math.max(0, victim.health - 34);
      hitMarker = 0.18;
      if (!victim.alive) {
        eliminations++;
        world.loot.add(Loot(victim.position, LootKind.ammo));
        world.loot.add(
          Loot(victim.position + const Vec3(1, 0, 0), LootKind.wood),
        );
        announce('Eliminação confirmada! + munição e madeira');
      }
    }
    hud.value++;
  }

  void _updateBot(Bot bot, double dt) {
    final player = world.player;
    final distance = horizontalDistance(bot.position, player.position);
    var target = bot.patrolTarget;
    final inStorm =
        horizontalDistance(bot.position, Vec3.zero) > world.stormRadius - 3;
    if (inStorm) {
      target = Vec3.zero;
    } else if (distance < 32) {
      target = player.position;
    } else if (horizontalDistance(bot.position, target) < 2) {
      bot.patrolTarget = Vec3(
        (bot.position.x + _random.nextDouble() * 18 - 9)
            .clamp(-48.0, 48.0)
            .toDouble(),
        0,
        (bot.position.z + _random.nextDouble() * 18 - 9)
            .clamp(-48.0, 48.0)
            .toDouble(),
      );
    }
    final direction = (target - bot.position);
    bot.yaw = math.atan2(direction.x, direction.z);
    if (distance > 12 || inStorm || distance >= 32) {
      final before = bot.position;
      world.move(
        bot,
        Vec3(direction.x, 0, direction.z).normalized * (dt * 3.1),
      );
      if (horizontalDistance(before, bot.position) < dt * 0.5) {
        bot.stuckTime += dt;
        final sidestep = Vec3(math.cos(bot.yaw), 0, -math.sin(bot.yaw));
        world.move(bot, sidestep * (dt * 3.5 * (bot.id.isEven ? 1 : -1)));
        if (bot.stuckTime > 1.2 && bot.grounded) {
          bot.verticalSpeed = 7;
          bot.grounded = false;
          bot.stuckTime = 0;
        }
      } else {
        bot.stuckTime = 0;
      }
    }
    _gravity(bot, dt);
    bot.shotCooldown -= dt;
    if (distance < 29 && bot.shotCooldown <= 0) {
      bot.shotCooldown = 1.5 + _random.nextDouble() * 1.3;
      final origin = bot.position + const Vec3(0, 1.4, 0);
      final aim = player.position + const Vec3(0, 1.1, 0);
      final toPlayer = aim - origin;
      if (world.raycastObstacles(origin, toPlayer.normalized, toPlayer.length) <
          toPlayer.length - 0.5) {
        return;
      }
      final accurate = _random.nextDouble() < 0.52;
      final end =
          accurate ? aim : aim + Vec3(2 + _random.nextDouble() * 2, 1, 0);
      world.tracers.add(Tracer(origin, end, enemy: true));
      if (accurate) _damage(player, 7);
    }
  }

  void _damage(Actor actor, double amount) {
    final absorbed = math.min(actor.shield, amount);
    actor.shield -= absorbed;
    actor.health = math.max(0, actor.health - (amount - absorbed));
    damageFlash = 0.2;
  }

  void _collectLoot() {
    for (final loot in world.loot) {
      if (loot.collected ||
          loot.position.distanceTo(world.player.position) > 2.1) {
        continue;
      }
      switch (loot.kind) {
        case LootKind.health:
          if (world.player.health >= 100) continue;
          world.player.health = math.min(100, world.player.health + 40);
          announce('+40 de vida');
        case LootKind.shield:
          if (world.player.shield >= 100) continue;
          world.player.shield = math.min(100, world.player.shield + 50);
          announce('+50 de escudo');
        case LootKind.ammo:
          reserve += 45;
          announce('+45 munições');
        case LootKind.wood:
          wood += 60;
          announce('+60 de madeira');
        case LootKind.stone:
          stone += 60;
          announce('+60 de pedra');
      }
      loot.collected = true;
    }
  }

  @override
  void dispose() {
    hud.dispose();
    super.dispose();
  }
}
