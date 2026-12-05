import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import '../../core/profile/player_profile.dart';
import '../audio/audio_manager.dart';
import '../engine/camera.dart';
import '../engine/math3d.dart';
import '../engine/world.dart';
import '../entities/entities.dart';
import '../fsm/player_fsm.dart';
import '../fsm/bot_fsm.dart';
import '../vfx/effects.dart';

class GameController extends ChangeNotifier {
  GameController(
      {int seed = 42,
      GameSettings? settings,
      Appearance? appearance,
      this.audio,
      ArenaMode mode = ArenaMode.solo})
      : settings = settings ?? GameSettings(),
        world = GameWorld(seed: seed, quick: mode == ArenaMode.quick) {
    if (appearance != null) world.player.appearance = appearance;
  }
  final GameWorld world;
  final GameSettings settings;
  final AudioManager? audio;
  final effects = Effects();
  final cameraRig = CameraRig();
  final hud = ValueNotifier<int>(0);
  MatchPhase phase = MatchPhase.playing;
  Offset movement = Offset.zero;
  double pitch = -.09;
  double get sensitivity => settings.cameraSensitivity;
  set sensitivity(double value) => settings.cameraSensitivity = value;
  bool firing = false, building = false, paused = false, aiming = false;
  bool sprint = false;
  BuildKind buildKind = BuildKind.wall;
  MaterialKind material = MaterialKind.wood;
  WeaponSlot slot = WeaponSlot.rifle;
  WeaponRarity rarity = WeaponRarity.common;
  int _rifleAmmo = 30, _shotgunAmmo = 8;
  int get magazine => slot == WeaponSlot.shotgun ? _shotgunAmmo : _rifleAmmo;
  set magazine(int value) {
    if (slot == WeaponSlot.shotgun) {
      _shotgunAmmo = value;
    } else {
      _rifleAmmo = value;
    }
  }

  int reserve = 120,
      wood = 100,
      stone = 60,
      metal = 40,
      eliminations = 0,
      medkits = 2;
  double damageDealt = 0;
  bool headshotMarker = false;
  final List<KillEvent> killFeed = [];
  final Map<Obstacle, int> _resourceHits = {};
  int get placement => phase == MatchPhase.victory ? 1 : world.aliveBots + 1;
  String get materialLabel =>
      const ['MADEIRA', 'PEDRA', 'VOLT-METAL'][material.index];
  double reloadRemaining = 0,
      hitMarker = 0,
      damageFlash = 0,
      damageDirection = 0,
      directionalHit = 0;
  double _shotCooldown = 0,
      _hudElapsed = 0,
      _messageRemaining = 5,
      _footstep = 0,
      _stormAlarm = 0,
      _stormSpark = 0;
  String message = 'Explore as ruínas. Domine a tempestade.';
  final math.Random _random = math.Random(81);
  GameCamera get camera => cameraRig.get(world, pitch, aiming);
  int get materials => switch (material) {
        MaterialKind.wood => wood,
        MaterialKind.stone => stone,
        MaterialKind.metal => metal
      };
  int get capacity => slot == WeaponSlot.shotgun ? 8 : 30;
  bool get outsideStorm =>
      horizontalDistance(world.player.position, Vec3.zero) > world.stormRadius;
  bool get canBuild =>
      building &&
      materials >= 20 &&
      world.obstacles.where((o) => o.built).length < 48;

  void look(Offset delta) {
    if (paused || phase != MatchPhase.playing) return;
    final sensitivity =
        aiming ? settings.aimSensitivity : settings.cameraSensitivity;
    world.player.yaw =
        wrapAngle(world.player.yaw + delta.dx * .005 * sensitivity);
    pitch =
        (pitch + delta.dy * .004 * sensitivity * (settings.invertY ? 1 : -1))
            .clamp(-.75, .65)
            .toDouble();
  }

  void jump() {
    if (world.player.grounded && !paused && phase == MatchPhase.playing) {
      world.player.verticalSpeed = 7;
      world.player.grounded = false;
      effects.burst(world.player.position, const Color(0xBBD9D7AB),
          count: 8, force: 1.5);
      audio?.play(GameSound.jump);
    }
  }

  void toggleAim() {
    aiming = !aiming;
    sprint = false;
    hud.value++;
  }

  void toggleMode() {
    building = !building;
    firing = false;
    aiming = false;
    hud.value++;
  }

  void selectBuild(BuildKind value) {
    buildKind = value;
    hud.value++;
  }

  void toggleMaterial() {
    material =
        MaterialKind.values[(material.index + 1) % MaterialKind.values.length];
    hud.value++;
  }

  void selectSlot(WeaponSlot value) {
    if (reloadRemaining > 0) return;
    slot = value;
    world.player.extracting = value == WeaponSlot.pickaxe;
    building = false;
    firing = false;
    if (value == WeaponSlot.heal) useMedkit();
    hud.value++;
  }

  void useMedkit() {
    final p = world.player;
    if (medkits <= 0 || !p.alive || (p.health >= 100 && p.shield >= 100)) {
      return;
    }
    medkits--;
    p.health = math.min(100, p.health + 40);
    p.shield = math.min(100, p.shield + 25);
    audio?.play(GameSound.heal);
    effects.burst(p.position + const Vec3(0, 1, 0), const Color(0xFF75F9BD));
    announce('Núcleo usado: +40 vida / +25 escudo');
  }

  void reload() {
    if (reloadRemaining > 0 || magazine >= capacity || reserve == 0 || paused) {
      return;
    }
    reloadRemaining = slot == WeaponSlot.shotgun ? 2.1 : 1.65;
    hud.value++;
  }

  void setPaused(bool value) {
    paused = value;
    movement = Offset.zero;
    firing = false;
    if (value) audio?.pause();
    hud.value++;
  }

  void announce(String text) {
    message = text;
    _messageRemaining = 2.8;
    hud.value++;
  }

  Obstacle get buildPreview {
    final p =
        world.player.position + const Vec3(0, 0, 4.4).rotateY(world.player.yaw);
    return Obstacle(
        position: Vec3(p.x, world.floorAt(p, world.player.position.y), p.z),
        size: buildKind == BuildKind.wall
            ? const Vec3(4, 3.2, .4)
            : buildKind == BuildKind.floor
                ? const Vec3(4, .18, 4)
                : const Vec3(4, 3, 5),
        kind: buildKind == BuildKind.wall
            ? ObstacleKind.wall
            : buildKind == BuildKind.floor
                ? ObstacleKind.floor
                : ObstacleKind.ramp,
        yaw: world.player.yaw,
        built: true,
        stone: material == MaterialKind.stone,
        metal: material == MaterialKind.metal);
  }

  bool get validBuild {
    final p = buildPreview.position;
    if (p.x.abs() > 75 || p.z.abs() > 75) return false;
    for (final o in world.obstacles) {
      final preview = buildPreview;
      final local = (p - o.position).rotateY(-o.yaw);
      if (p.y < o.position.y + o.size.y - .02 &&
          p.y + preview.size.y > o.position.y + .02 &&
          local.x.abs() < (o.size.x + preview.size.x) / 2 + .05 &&
          local.z.abs() < (o.size.z + preview.size.z) / 2 + .05) {
        return false;
      }
    }
    return !world.bots
        .any((b) => b.alive && horizontalDistance(b.position, p) < 2.6);
  }

  void build() {
    if (paused || phase != MatchPhase.playing || _shotCooldown > 0) return;
    if (!canBuild) {
      announce(materials < 20
          ? 'Custo: 20 materiais.'
          : 'Limite de 48 construções.');
      return;
    }
    if (!validBuild) {
      announce('Local ocupado. Procure espaço livre.');
      return;
    }
    world.obstacles.add(buildPreview);
    if (material == MaterialKind.wood) {
      wood -= 20;
    } else if (material == MaterialKind.stone) {
      stone -= 20;
    } else {
      metal -= 20;
    }
    _shotCooldown = .45;
    audio?.play(GameSound.build);
    effects.burst(
        buildPreview.position + const Vec3(0, 1, 0), const Color(0xFF68EBFF));
    hud.value++;
  }

  void update(double delta) {
    if (paused || phase != MatchPhase.playing) return;
    final dt = delta.clamp(0.0, 1 / 30).toDouble();
    world.elapsed += dt;
    if (audio != null) {
      audio!.enabled = settings.sound;
      audio!.masterVolume = settings.volume;
    }
    killFeed.removeWhere((e) => world.elapsed - e.time > 6);
    effects.update(dt);
    _stormSpark -= dt;
    if (settings.quality != GraphicsQuality.low &&
        _stormSpark <= 0 &&
        (horizontalDistance(world.player.position, Vec3.zero) -
                    world.stormRadius)
                .abs() <
            12) {
      _stormSpark = .7;
      final a = math.atan2(world.player.position.x, world.player.position.z) +
          (_random.nextDouble() - .5) * .08;
      final x = math.sin(a) * world.stormRadius,
          z = math.cos(a) * world.stormRadius;
      effects.burst(Vec3(x, GameWorld.terrainHeight(x, z) + 1.5, z),
          const Color(0xFFA3DFFF),
          count: 3, force: 1.5);
    }
    directionalHit = math.max(0, directionalHit - dt);
    _shotCooldown = math.max(0, _shotCooldown - dt);
    hitMarker = math.max(0, hitMarker - dt);
    damageFlash = math.max(0, damageFlash - dt);
    _messageRemaining -= dt;
    if (_messageRemaining <= 0) message = '';
    world.tracers.removeWhere((t) => (t.remaining -= dt) <= 0);
    final player = world.player;
    final previous = player.position;
    final length = movement.distance;
    if (length > .03) {
      final input = length > 1 ? movement / length : movement;
      final speed = aiming
          ? 3.8
          : sprint && !building
              ? 9.8
              : 7.3;
      world.move(player,
          Vec3(input.dx, 0, -input.dy).rotateY(player.yaw) * (speed * dt));
    }
    player.speed =
        dt > 0 ? horizontalDistance(previous, player.position) / dt : 0;
    _gravity(player, dt);
    _footstep -= dt;
    if (player.speed > 1 && player.grounded && _footstep <= 0) {
      _footstep = sprint ? .22 : .34;
      audio?.play(GameSound.step, volume: .22);
      if (settings.quality != GraphicsQuality.low) {
        effects.burst(player.position, const Color(0x88D8D3AB),
            count: 3, force: .7);
      }
    }
    if (reloadRemaining > 0) {
      reloadRemaining = math.max(0, reloadRemaining - dt);
      if (reloadRemaining == 0) {
        final count = math.min(math.max(0, capacity - magazine), reserve);
        magazine += count;
        reserve -= count;
      }
    }
    cameraRig.update(world, pitch, aiming, sprint && player.speed > 7.6, dt);
    if (firing) {
      if (building) {
        build();
      } else {
        _shoot();
      }
    }
    _animate(player, dt, aiming: aiming, shooting: firing && _shotCooldown > 0);
    for (final bot in world.bots) {
      if (bot.alive) {
        _updateBot(bot, dt);
      } else {
        bot.dissolve = math.min(1, bot.dissolve + dt * 1.8);
      }
    }
    if (outsideStorm) {
      final wasAlive = player.alive;
      _damage(player, dt * 8);
      if (wasAlive && !player.alive) {
        killFeed.insert(0, KillEvent('TEMPESTADE', 'VOCÊ', world.elapsed));
      }
      _stormAlarm -= dt;
      if (_stormAlarm <= 0) {
        _stormAlarm = 3;
        audio?.play(GameSound.storm, volume: .45);
      }
    }
    for (final bot in world.bots) {
      if (bot.alive &&
          horizontalDistance(bot.position, Vec3.zero) > world.stormRadius) {
        bot.health = math.max(0, bot.health - dt * 10);
        if (!bot.alive) _eliminate(bot, false);
      }
    }
    if (killFeed.length > 4) killFeed.removeRange(4, killFeed.length);
    if (player.alive) _collectLoot();
    if (!player.alive) {
      phase = MatchPhase.eliminated;
      player.fsm.transition(PlayerState.eliminated);
    } else if (world.aliveBots == 0) {
      phase = MatchPhase.victory;
    }
    _hudElapsed += dt;
    if (_hudElapsed >= .1 || phase != MatchPhase.playing) {
      _hudElapsed = 0;
      hud.value++;
    }
    notifyListeners();
  }

  void _animate(Actor actor, double dt,
      {bool aiming = false, bool shooting = false}) {
    actor.fsm.update(
        PlayerSignals(
            alive: actor.alive,
            grounded: actor.grounded,
            verticalSpeed: actor.verticalSpeed,
            speed: actor.speed,
            aiming: aiming,
            shooting: shooting,
            building: actor == world.player && building,
            reloading: actor == world.player && reloadRemaining > 0),
        dt);
    actor.pose.update(
        dt: dt,
        time: world.elapsed,
        speed: actor.speed,
        grounded: actor.grounded,
        turn: actor == world.player ? movement.dx * .15 : 0,
        state: actor.fsm.state);
  }

  void _gravity(Actor actor, double dt) {
    final floor = world.floorAt(actor.position, actor.position.y);
    if (actor.position.y <= floor + .12 && actor.verticalSpeed <= 0) {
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
    if (slot == WeaponSlot.heal) {
      useMedkit();
      _shotCooldown = .5;
      return;
    }
    final melee = slot == WeaponSlot.pickaxe;
    if (!melee && magazine == 0) {
      reload();
      return;
    }
    if (!melee) magazine--;
    _shotCooldown = melee ? .5 : WeaponStats.cooldown(slot, rarity);
    world.player.pose.shot();
    cameraRig.kick(slot == WeaponSlot.shotgun ? .7 : .25);
    audio?.play(
        melee
            ? GameSound.pickaxe
            : slot == WeaponSlot.shotgun
                ? GameSound.shotgun
                : GameSound.rifle,
        pitch: 1 + rarity.index * .06);
    for (final bot in world.bots) {
      if (bot.alive &&
          horizontalDistance(bot.position, world.player.position) < 42) {
        bot.heardRemaining = 5;
        bot.heardPosition = world.player.position;
      }
    }
    if (melee) {
      Bot? nearest;
      for (final b in world.bots) {
        final d = b.position - world.player.position;
        if (b.alive &&
            d.length < 3 &&
            d.normalized.dot(const Vec3(0, 0, 1).rotateY(world.player.yaw)) >
                .4) {
          nearest = b;
        }
      }
      if (nearest != null) _hitBot(nearest, 35, false);
      if (nearest == null) gather();
      return;
    }
    final cam = camera;
    var distance = world.raycastObstacles(cam.position, cam.forward, 100);
    for (final bot in world.bots) {
      if (!bot.alive) continue;
      final hit = raySphere(
          cam.position, cam.forward, bot.position + const Vec3(0, 1.1, 0), .85);
      if (hit != null && hit < distance) distance = hit;
    }
    final target = cam.position + cam.forward * distance;
    final muzzle = world.player.position +
        const Vec3(.4, 1.38, .8).rotateY(world.player.yaw);
    final centerDirection = (target - muzzle).normalized;
    final pellets = WeaponStats.pellets(slot);
    final damage = <Bot, int>{};
    final criticalHits = <Bot, bool>{};
    for (var pellet = 0; pellet < pellets; pellet++) {
      // Evenly distributed concentric cone; center pellet follows the reticle.
      final angle = pellet * 2.399963;
      final spread =
          pellets == 1 ? 0.0 : .085 * math.sqrt(pellet / (pellets - 1));
      final right = const Vec3(1, 0, 0).rotateY(world.player.yaw);
      final direction = (centerDirection +
              right * (math.cos(angle) * spread) +
              Vec3(0, math.sin(angle) * spread, 0))
          .normalized;
      var bulletDistance = world.raycastObstacles(
          muzzle, direction, slot == WeaponSlot.shotgun ? 36 : 100);
      Bot? victim;
      bool critical = false;
      for (final bot in world.bots) {
        if (!bot.alive) continue;
        final head = raySphere(
            muzzle, direction, bot.position + const Vec3(0, 1.82, 0), .3);
        final body = raySphere(
            muzzle, direction, bot.position + const Vec3(0, .95, 0), .65);
        final hit = head == null
            ? body
            : body == null
                ? head
                : math.min(head, body);
        if (hit != null && hit < bulletDistance) {
          bulletDistance = hit;
          victim = bot;
          critical = head != null && (body == null || head < body);
        }
      }
      final end = muzzle + direction * bulletDistance;
      world.tracers.add(Tracer(muzzle, end));
      effects.burst(end, const Color(0xFFFFCF7A), count: pellets == 1 ? 6 : 2);
      if (victim != null) {
        final falloff = pellets == 1
            ? 1.0
            : (1 - bulletDistance / 40).clamp(.2, 1.0).toDouble();
        final amount =
            (WeaponStats.damage(slot, rarity) * falloff * (critical ? 1.6 : 1))
                .round();
        damage[victim] = (damage[victim] ?? 0) + amount;
        criticalHits[victim] = (criticalHits[victim] ?? false) || critical;
      }
    }
    for (final entry in damage.entries) {
      _hitBot(entry.key, entry.value, criticalHits[entry.key]!);
    }
    hud.value++;
  }

  /// One finite resource deposit per prop; only the nearest facing surface is hit.
  void gather() {
    final forward = const Vec3(0, 0, 1).rotateY(world.player.yaw);
    final origin = world.player.position + const Vec3(0, 1.1, 0);
    Obstacle? target;
    var nearest = 3.2;
    for (final o in world.obstacles) {
      final hit = world.obstacleHit(origin, forward, o);
      if (hit != null && hit < nearest) {
        nearest = hit;
        target = o;
      }
    }
    if (target == null) return;
    final resource = target.kind == ObstacleKind.tree
        ? MaterialKind.wood
        : target.kind == ObstacleKind.rock || target.stone
            ? MaterialKind.stone
            : MaterialKind.metal;
    switch (resource) {
      case MaterialKind.wood:
        wood += 12;
      case MaterialKind.stone:
        stone += 10;
      case MaterialKind.metal:
        metal += 8;
    }
    effects.burst(
        origin + forward * nearest,
        resource == MaterialKind.wood
            ? const Color(0xFFCD9D65)
            : const Color(0xFF8BECFF),
        count: 12,
        force: 3);
    final hits = (_resourceHits[target] ?? 0) + 1;
    if (hits >= (target.kind == ObstacleKind.tree ? 6 : 8)) {
      world.obstacles.remove(target);
      _resourceHits.remove(target);
    } else {
      _resourceHits[target] = hits;
    }
    announce(
        '+${resource == MaterialKind.wood ? 12 : resource == MaterialKind.stone ? 10 : 8} ${const [
      'MADEIRA',
      'PEDRA',
      'VOLT-METAL'
    ][resource.index]}');
  }

  void _hitBot(Bot bot, int amount, bool critical) {
    damageDealt += math.min(amount.toDouble(), bot.health + bot.shield);
    headshotMarker = critical;
    final shield = bot.shield > 0;
    final absorbed = math.min(bot.shield, amount.toDouble());
    bot.shield -= absorbed;
    bot.health = math.max(0, bot.health - (amount - absorbed));
    bot.hurtRemaining = .55;
    bot.heardRemaining = 5;
    bot.heardPosition = world.player.position;
    effects.damage(bot.position + const Vec3(0, 2.2, 0), amount,
        shield: shield, critical: critical);
    hitMarker = .18;
    if (shield && bot.shield == 0) audio?.play(GameSound.shieldBreak);
    if (!bot.alive) _eliminate(bot, true);
  }

  void _eliminate(Bot bot, bool credited, {String killer = 'TEMPESTADE'}) {
    killFeed.insert(
        0,
        KillEvent(
            credited ? 'VOCÊ' : killer, 'ECO-${bot.id + 1}', world.elapsed));
    if (killFeed.length > 4) killFeed.removeLast();
    bot.fsm.transition(PlayerState.eliminated);
    bot.brain.transition(BotState.eliminated);
    effects.burst(bot.position + const Vec3(0, 1, 0), const Color(0xFF8AEBFF),
        count: 22, force: 4);
    if (credited) {
      eliminations++;
      world.loot.add(Loot(bot.position, LootKind.ammo));
      world.loot.add(Loot(bot.position + const Vec3(1, 0, 0), LootKind.wood));
      announce('ELIMINAÇÃO  +25 XP');
    }
  }

  void _updateBot(Bot bot, double dt) {
    final player = world.player;
    final old = bot.position;
    final delta = player.position - bot.position;
    final distance = horizontalDistance(bot.position, player.position);
    final eye = bot.position + const Vec3(0, 1.4, 0);
    final line = player.position + const Vec3(0, 1.1, 0) - eye;
    final visible = distance < 32 &&
        world.raycastObstacles(eye, line.normalized, line.length) >=
            line.length - .5;
    bot.heardRemaining -= dt;
    bot.hurtRemaining -= dt;
    bot.brain.update(
        BotSignals(
            health: bot.health,
            distance: distance,
            visible: visible,
            heardShot: bot.heardRemaining > 0,
            recentlyHurt: bot.hurtRemaining > 0,
            safeToHeal:
                !visible && bot.hurtRemaining <= -1.8 && bot.healBudget > 0),
        dt);
    if (bot.hurtRemaining > 0 &&
        !bot.builtCover &&
        world.obstacles.where((o) => o.built).length < 48) {
      final threat = (bot.heardPosition ?? player.position) - bot.position;
      final toward = Vec3(threat.x, 0, threat.z).normalized;
      final p = bot.position + toward * 2.8;
      if (!world.blocked(p) && horizontalDistance(p, player.position) > 3) {
        world.obstacles.add(Obstacle(
            position: Vec3(p.x, GameWorld.terrainHeight(p.x, p.z), p.z),
            size: const Vec3(3, 2.8, .35),
            kind: ObstacleKind.wall,
            yaw: math.atan2(delta.x, delta.z),
            built: true));
        bot.builtCover = true;
      }
    }
    var target = bot.patrolTarget;
    var moveSpeed = 3.1;
    switch (bot.brain.state) {
      case BotState.patrol:
        Loot? closestLoot;
        var lootDistance = 45.0;
        for (final item in world.loot) {
          final d = horizontalDistance(bot.position, item.position);
          if (!item.collected && d < lootDistance) {
            closestLoot = item;
            lootDistance = d;
          }
        }
        if (closestLoot != null) {
          target = closestLoot.position;
          if (lootDistance < 2.1) {
            closestLoot.collected = true;
            if (closestLoot.kind == LootKind.chest) {
              closestLoot.openedAt = world.elapsed;
            }
            bot.lootCollected++;
            if (closestLoot.rarity.index > bot.rarity.index) {
              bot.rarity = closestLoot.rarity;
            }
            bot.shield = math.min(100, bot.shield + 15);
            bot.healBudget = math.min(60, bot.healBudget + 10);
          }
        }
        if (horizontalDistance(bot.position, target) < 2) {
          bot.patrolTarget = Vec3(
              (bot.position.x + _random.nextDouble() * 18 - 9)
                  .clamp(-48.0, 48.0)
                  .toDouble(),
              0,
              (bot.position.z + _random.nextDouble() * 18 - 9)
                  .clamp(-48.0, 48.0)
                  .toDouble());
        }
      case BotState.investigate:
        target = bot.heardPosition ?? target;
        moveSpeed = 4;
      case BotState.engage:
        target = distance > 13 ? player.position : bot.position;
      case BotState.strafe:
        target = bot.position +
            Vec3(delta.z, 0, -delta.x).normalized * (bot.id.isEven ? 4 : -4);
        moveSpeed = 3.8;
      case BotState.takeCover:
        bot.cover ??= _coverFor(bot);
        target = bot.cover!;
        moveSpeed = 5;
        if (!bot.builtCover &&
            bot.brain.elapsed < .1 &&
            world.obstacles.where((o) => o.built).length < 48) {
          final toward = Vec3(delta.x, 0, delta.z).normalized;
          final p = bot.position + toward * 3;
          if (!world.blocked(p) && horizontalDistance(p, player.position) > 3) {
            world.obstacles.add(Obstacle(
                position: Vec3(p.x, GameWorld.terrainHeight(p.x, p.z), p.z),
                size: const Vec3(3, 2.8, .35),
                kind: ObstacleKind.wall,
                yaw: math.atan2(delta.x, delta.z),
                built: true));
            bot.builtCover = true;
          }
        }
      case BotState.flee:
        target = bot.position + Vec3(-delta.x, 0, -delta.z).normalized * 8;
        moveSpeed = 5;
        bot.cover ??= _coverFor(bot);
        if (bot.cover != null && bot.position.distanceTo(bot.cover!) > 1) {
          target = bot.cover!;
        }
      case BotState.heal:
        target = bot.position;
        final heal = math.min(bot.healBudget, dt * 14);
        bot.health += heal;
        bot.healBudget -= heal;
      case BotState.eliminated:
        return;
    }
    if (horizontalDistance(bot.position, Vec3.zero) > world.stormRadius - 3) {
      target = Vec3.zero;
    }
    final direction = target - bot.position;
    bot.yaw = visible
        ? math.atan2(delta.x, delta.z)
        : math.atan2(direction.x, direction.z);
    if (horizontalDistance(target, bot.position) > .3) {
      world.move(
          bot, Vec3(direction.x, 0, direction.z).normalized * (dt * moveSpeed));
      if (horizontalDistance(old, bot.position) < dt * .5) {
        bot.stuckTime += dt;
        world.move(
            bot,
            Vec3(math.cos(bot.yaw), 0, -math.sin(bot.yaw)) *
                (dt * 3.5 * (bot.id.isEven ? 1 : -1)));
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
    bot.speed = dt > 0 ? horizontalDistance(old, bot.position) / dt : 0;
    bot.shotCooldown -= dt;
    final firingState = bot.brain.state == BotState.engage ||
        bot.brain.state == BotState.strafe;
    if (player.alive &&
        visible &&
        distance < 29 &&
        firingState &&
        bot.shotCooldown <= 0) {
      bot.shotCooldown = 1.5 + _random.nextDouble() * 1.3;
      final accurate = _random.nextDouble() < .52;
      final end = accurate
          ? player.position + const Vec3(0, 1.1, 0)
          : player.position + const Vec3(3, 2, 0);
      world.tracers.add(Tracer(eye, end, enemy: true));
      bot.pose.shot();
      audio?.play(GameSound.rifle,
          volume: (.25 * (1 - distance / 35)).clamp(0.0, .25).toDouble());
      if (accurate) {
        _damage(player, 7, source: bot.position);
        if (!player.alive) {
          killFeed.insert(
              0, KillEvent('ECO-${bot.id + 1}', 'VOCÊ', world.elapsed));
        }
      }
    }
    if (!visible && bot.shotCooldown <= 0) {
      for (final other in world.bots) {
        if (other == bot || !other.alive) continue;
        final aim = other.position + const Vec3(0, 1.1, 0) - eye;
        if (aim.length > 25 ||
            world.raycastObstacles(eye, aim.normalized, aim.length) <
                aim.length - .5) {
          continue;
        }
        bot.yaw = math.atan2(aim.x, aim.z);
        world.tracers.add(
            Tracer(eye, other.position + const Vec3(0, 1.1, 0), enemy: true));
        bot.pose.shot();
        bot.shotCooldown =
            1.3 - _random.nextDouble() * .3 - bot.rarity.index * .08;
        final amount = 14.0 + bot.rarity.index * 3;
        final absorbed = math.min(other.shield, amount);
        other.shield -= absorbed;
        other.health = math.max(0, other.health - (amount - absorbed));
        other.hurtRemaining = .55;
        other.heardPosition = bot.position;
        other.heardRemaining = 4;
        if (!other.alive) _eliminate(other, false, killer: 'ECO-${bot.id + 1}');
        break;
      }
    }
    _animate(bot, dt, aiming: visible, shooting: bot.shotCooldown > 1.0);
  }

  Vec3 _coverFor(Bot bot) {
    Obstacle? best;
    var distance = 22.0;
    for (final o in world.obstacles) {
      final d = horizontalDistance(bot.position, o.position);
      if (o.kind != ObstacleKind.tree && o.size.y > 2 && d < distance) {
        best = o;
        distance = d;
      }
    }
    if (best == null) {
      return bot.position +
          (bot.position - world.player.position).normalized * 7;
    }
    final away = (best.position - world.player.position).normalized;
    return best.position +
        Vec3(away.x, 0, away.z).normalized *
            (math.max(best.size.x, best.size.z) / 2 + 1.4);
  }

  void _damage(Actor actor, double amount, {Vec3? source}) {
    final shield = actor.shield;
    final absorbed = math.min(actor.shield, amount);
    actor.shield -= absorbed;
    actor.health = math.max(0, actor.health - (amount - absorbed));
    damageFlash = .65;
    if (source != null) {
      directionalHit = .65;
      damageDirection =
          math.atan2(source.x - actor.position.x, source.z - actor.position.z);
      cameraRig.kick(.35);
    }
    if (shield > 0 && actor.shield == 0) audio?.play(GameSound.shieldBreak);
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
        case LootKind.weapon:
          if (loot.rarity.index <= rarity.index) continue;
          rarity = loot.rarity;
          announce('RIFLE ${rarity.name.toUpperCase()}  •  dano ampliado');
        case LootKind.chest:
          loot.openedAt = world.elapsed;
          reserve += 30;
          wood += 40;
          medkits++;
          if (loot.rarity.index > rarity.index) rarity = loot.rarity;
          audio?.play(GameSound.chest);
          effects.burst(
              loot.position + const Vec3(0, 1, 0), const Color(0xFFFFDB71),
              count: 20);
          announce('BAÚ ABERTO  •  arma, munição e núcleo');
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
