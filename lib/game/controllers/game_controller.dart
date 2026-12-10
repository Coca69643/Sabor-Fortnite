import 'character_controller.dart';
import 'bot_navigation.dart';
import '../engine/quality_scaler.dart';
import '../engine/mesh_buffer.dart';
import '../engine/mesh.dart';
import '../engine/fixed_pool.dart';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import '../../core/profile/player_profile.dart';
import '../audio/audio_manager.dart';
import '../engine/camera.dart';
import '../engine/math3d.dart';
import '../engine/world.dart';
import '../engine/island_pois.dart';
import '../entities/entities.dart';
import '../fsm/player_fsm.dart';
import '../fsm/actor_hfsm.dart';
import '../engine/world_regions.dart';
import '../fsm/bot_fsm.dart';
import '../vfx/effects.dart';

class GameController extends ChangeNotifier {
  GameController(
      {int seed = 42,
      GameSettings? settings,
      Appearance? appearance,
      this.audio,
      bool aerialDrop = true,
      this.mode = ArenaMode.solo})
      : settings = settings ?? GameSettings(),
        world = GameWorld(
            seed: seed,
            quick: mode == ArenaMode.quick,
            training: mode == ArenaMode.training) {
    if (mode == ArenaMode.training) {
      message = 'TREINO • recursos e munição livres • alvos sem ataque';
      for (final bot in world.bots) {
        bot.position = Vec3(-9 + bot.id * 3.0, 0, 18);
        bot.position = Vec3(
            bot.position.x, world.floorAt(bot.position, 100), bot.position.z);
        bot.patrolTarget = bot.position;
      }
    }
    if (appearance != null) {
      world.player.appearance = appearance;
    }
    if (aerialDrop && mode != ArenaMode.training) {
      world.player.position += const Vec3(0, 42, 0);
      world.player.gliding = true;
      world.player.skydiving = true;
      for (final bot in world.bots) {
        final region = const [
          WorldRegions.city,
          WorldRegions.farm,
          WorldRegions.rifts,
          WorldRegions.forest
        ][bot.id % 4];
        Loot? best;
        var score = double.infinity;
        for (final item in world.loot) {
          if (item.kind != LootKind.chest) {
            continue;
          }
          final distance = horizontalDistance(item.position, region);
          if (distance < score) {
            score = distance;
            best = item;
          }
        }
        bot.dropTarget = best?.position ?? region;
        bot.position = bot.dropTarget! +
            Vec3(bot.id.isEven ? -12 : 12, 46 + bot.id * 2.0, -10);
        bot.gliding = true;
        bot.skydiving = true;
        bot.grounded = false;
        bot.outfit = bot.id % 8;
        bot.brain.step(
            health: bot.health,
            distance: 999,
            visible: false,
            airDrop: true,
            dt: 1 / 60);
        bot.fsm.step(
            alive: true,
            grounded: false,
            speed: 0,
            verticalSpeed: 0,
            gliding: true,
            skydiving: true,
            dt: 1 / 60);
      }
      world.player.grounded = false;
      message = 'Escolha seu pouso com o direcional';
    }
  }
  final ArenaMode mode;
  bool get training => mode == ArenaMode.training;
  int shotsFired = 0, shotsHit = 0;
  final GameWorld world;
  final characterController = CharacterController();
  final botNavigation = BotNavigation();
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
  int _rifleAmmo = 30, _shotgunAmmo = 8, _sniperAmmo = 5;
  int get magazine => slot == WeaponSlot.sniper
      ? _sniperAmmo
      : slot == WeaponSlot.shotgun
          ? _shotgunAmmo
          : _rifleAmmo;
  set magazine(int value) {
    if (slot == WeaponSlot.sniper) {
      _sniperAmmo = value;
    } else if (slot == WeaponSlot.shotgun) {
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
  final projectiles = FixedPool<Pellet>(48, (_) => Pellet.pooled());
  final quality = QualityScaler();
  double _accumulator = 0;
  int simulationSteps = 0, droppedSteps = 0;
  // Legacy test renderer only: the native gameplay path never requests meshes.
  MeshBuffer? get previewMesh => building
      ? MeshBuffer.compile(
          Meshes.obstacle(buildPreview, overrideColor: const Color(0x8875bfff)))
      : null;
  final fallingStructures =
      FixedPool<FallingStructure>(48, (_) => FallingStructure());
  final List<Obstacle> _supportScratch = [];
  double _traversalCooldown = 0;
  final Map<Obstacle, double> _structureHP = {}, _shakeUntil = {};
  double structureShake(Obstacle o) =>
      math.max(0, ((_shakeUntil[o] ?? 0) - world.elapsed) / .25);
  double structureMaxHealth(Obstacle o) => o.kind == ObstacleKind.tree
      ? 210
      : o.kind == ObstacleKind.rock
          ? 280
          : o.metal
              ? 350
              : o.stone
                  ? 280
                  : 210;
  double structureHealth(Obstacle o) =>
      _structureHP[o] ?? structureMaxHealth(o);
  void damageStructure(Obstacle o, double amount) {
    final hp = structureHealth(o) - amount;
    _shakeUntil[o] = world.elapsed + .25;
    if (hp <= 0) {
      world.obstacles.remove(o);
      _structureHP.remove(o);
      _shakeUntil.remove(o);
      effects.burst(o.center, const Color(0xFFC6B291), count: 10, force: 2);
      collapseUnsupported();
    } else {
      _structureHP[o] = hp;
    }
  }

  /// Seed support from terrain/static geometry, propagate upwards only. This
  /// prevents cycles of floating pieces supporting one another after base loss.
  void collapseUnsupported() {
    _supportScratch.clear();
    for (final o in world.obstacles) {
      if (!o.built ||
          o.position.y <=
              GameWorld.terrainHeight(o.position.x, o.position.z) + .25) {
        _supportScratch.add(o);
      }
    }
    for (var pass = 0; pass < 48; pass++) {
      var changed = false;
      for (final o in world.obstacles) {
        if (!o.built || _supportScratch.contains(o)) {
          continue;
        }
        for (var i = 0; i < _supportScratch.length; i++) {
          final base = _supportScratch[i];
          if (base.kind == ObstacleKind.tree) {
            continue;
          }
          final delta = (o.position - base.position).rotateY(-base.yaw);
          final top = base.position.y + base.size.y;
          if ((o.position.y - top).abs() < .3 &&
              delta.x.abs() < (o.size.x + base.size.x) * .5 - .05 &&
              delta.z.abs() < (o.size.z + base.size.z) * .5 - .05) {
            _supportScratch.add(o);
            changed = true;
            break;
          }
        }
      }
      if (!changed) {
        break;
      }
    }
    for (var i = world.obstacles.length - 1; i >= 0; i--) {
      final o = world.obstacles[i];
      if (!o.built || _supportScratch.contains(o)) {
        continue;
      }
      world.obstacles.removeAt(i);
      _structureHP.remove(o);
      _shakeUntil.remove(o);
      final falling = fallingStructures.acquire();
      if (falling != null) {
        falling.source = o;
        falling.y = o.position.y;
        falling.velocity = 0;
        falling.remaining = 1.5;
      }
    }
  }

  void _updateFalling(double dt) {
    for (var i = fallingStructures.length - 1; i >= 0; i--) {
      final f = fallingStructures[i];
      final o = f.source!;
      f.remaining -= dt;
      f.velocity -= 19 * dt;
      f.y += f.velocity * dt;
      if (f.remaining <= 0 ||
          f.y <= GameWorld.terrainHeight(o.position.x, o.position.z)) {
        effects.burst(
            Vec3(o.position.x, f.y, o.position.z), const Color(0xffbda77e),
            count: 4);
        f.source = null;
        fallingStructures.removeAt(i);
      }
    }
  }

  static const jumpPads = [Vec3(-12, 0, 4), Vec3(12, 0, -6)];
  void _traversal() {
    final p = world.player;
    if (_traversalCooldown > 0) {
      return;
    }
    for (final pad in jumpPads) {
      if (p.grounded &&
          horizontalDistance(p.position, pad) < 1.2 &&
          (p.position.y - GameWorld.terrainHeight(pad.x, pad.z)).abs() < .6) {
        p.verticalSpeed = 24;
        p.grounded = false;
        p.gliding = true;
        _traversalCooldown = 2;
        announce('Plataforma: escolha um novo pouso');
        audio?.play(GameSound.jump);
        return;
      }
    }
    final tower = IslandPois.tower;
    final roof = GameWorld.terrainHeight(tower.x, tower.z) + 8.9;
    if (horizontalDistance(p.position, tower) < 1.35 &&
        (p.position.y - roof).abs() < 1.3) {
      p.position = Vec3(-8, GameWorld.terrainHeight(-8, 0) + 42, 0);
      p.verticalSpeed = 0;
      p.gliding = true;
      p.grounded = false;
      cameraRig.reset();
      _traversalCooldown = 3;
      announce('Fenda: de volta ao céu');
    }
  }

  double bloom = 0, healRemaining = 0;
  double get healProgress => healRemaining > 0 ? 1 - healRemaining / 2.5 : 0;
  WeaponSlot? _reloadSlot;
  void _cancelHeal() {
    healRemaining = 0;
  }

  int get placement => phase == MatchPhase.victory ? 1 : world.aliveBots + 1;
  String get materialLabel =>
      const ['MADEIRA', 'PEDRA', 'FERRAGEM'][material.index];
  double reloadRemaining = 0,
      hitMarker = 0,
      damageFlash = 0,
      damageDirection = 0,
      directionalHit = 0;
  double _shotCooldown = 0,
      _hudElapsed = 0,
      _messageRemaining = 5,
      _footstep = 0,
      _stormAlarm = 0;
  String message = 'Explore as ruínas. Domine a tempestade.';
  final math.Random _random = math.Random(81);
  double get adsZoom => slot == WeaponSlot.sniper ? 3 * .94 / 1.04 : 1;
  GameCamera get camera => cameraRig.get(world, pitch, aiming, zoom: adsZoom);
  int get materials => switch (material) {
        MaterialKind.wood => wood,
        MaterialKind.stone => stone,
        MaterialKind.metal => metal
      };
  int get capacity => slot == WeaponSlot.sniper
      ? 5
      : slot == WeaponSlot.shotgun
          ? 8
          : 30;
  bool get outsideStorm =>
      !training &&
      horizontalDistance(world.player.position, Vec3.zero) > world.stormRadius;
  bool get canBuild =>
      !world.player.gliding &&
      building &&
      materials >= 20 &&
      world.obstacles.where((o) => o.built).length < 48;

  void look(Offset delta) {
    if (paused || phase != MatchPhase.playing) {
      return;
    }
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
    if (!world.player.gliding && !paused && phase == MatchPhase.playing) {
      characterController.requestJump();
      effects.burst(world.player.position, const Color(0xBBD9D7AB),
          count: 4, force: 1);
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
    if (value != slot) {
      reloadRemaining = 0;
      _reloadSlot = null;
      _cancelHeal();
      aiming = false;
    }
    slot = value;
    world.player.weapon = value;
    world.player.extracting = value == WeaponSlot.pickaxe;
    building = false;
    firing = false;
    if (value == WeaponSlot.heal) {
      useMedkit();
    }
    hud.value++;
  }

  void useMedkit() {
    final p = world.player;
    if (medkits <= 0 || !p.alive || (p.health >= 100 && p.shield >= 100)) {
      return;
    }
    if (healRemaining > 0 || paused || p.gliding) {
      return;
    }
    healRemaining = 2.5;
    firing = false;
    reloadRemaining = 0;
    _reloadSlot = null;
    hud.value++;
  }

  void _finishHeal() {
    medkits--;
    final p = world.player;
    p.health = math.min(100, p.health + 40);
    p.shield = math.min(100, p.shield + 25);
    audio?.play(GameSound.heal);
    effects.burst(p.position + const Vec3(0, 1, 0), const Color(0xFF9BAA78),
        count: 4);
    announce('Kit usado: +40 vida / +25 proteção');
  }

  void reload() {
    if (slot == WeaponSlot.pickaxe ||
        slot == WeaponSlot.heal ||
        world.player.gliding ||
        reloadRemaining > 0 ||
        magazine >= capacity ||
        reserve == 0 ||
        paused) {
      return;
    }
    _cancelHeal();
    _reloadSlot = slot;
    reloadRemaining = slot == WeaponSlot.shotgun ? .62 : 1.65;
    hud.value++;
  }

  void setPaused(bool value) {
    paused = value;
    movement = Offset.zero;
    firing = false;
    if (value) {
      audio?.pause();
    }
    hud.value++;
  }

  void announce(String text) {
    message = text;
    _messageRemaining = 2.8;
    hud.value++;
  }

  Obstacle get buildPreview {
    final ahead =
        world.player.position + const Vec3(0, 0, 5.5).rotateY(world.player.yaw);
    const grid = 4.0;
    final p = Vec3((ahead.x / grid).round() * grid, ahead.y,
        (ahead.z / grid).round() * grid);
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
        yaw: (world.player.yaw / (math.pi / 2)).round() * (math.pi / 2),
        built: true,
        stone: material == MaterialKind.stone,
        metal: material == MaterialKind.metal);
  }

  bool get validBuild {
    final p = buildPreview.position;
    if (p.x.abs() > 75 || p.z.abs() > 75) {
      return false;
    }
    final preview = buildPreview;
    for (final o in world.obstacles) {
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
    if (paused || phase != MatchPhase.playing || _shotCooldown > 0) {
      return;
    }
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
        buildPreview.position + const Vec3(0, 1, 0), const Color(0xFFB5A581),
        count: 4);
    hud.value++;
  }

  void update(double delta) {
    if (paused ||
        phase != MatchPhase.playing ||
        !delta.isFinite ||
        delta <= 0) {
      _accumulator = 0;
      return;
    }
    _accumulator += delta.clamp(0.0, .25);
    var steps = 0;
    while (_accumulator + 1e-10 >= 1 / 60 &&
        steps < 5 &&
        phase == MatchPhase.playing) {
      _step(1 / 60);
      _accumulator -= 1 / 60;
      steps++;
      simulationSteps++;
    }
    if (_accumulator >= 1 / 60) {
      droppedSteps += (_accumulator * 60).floor();
      _accumulator %= 1 / 60;
    }
    if (steps > 0) {
      notifyListeners();
    }
  }

  void _step(double dt) {
    world.elapsed += dt;
    if (training) {
      wood = 999;
      stone = 999;
      metal = 999;
      reserve = 999;
      if (magazine < 1) magazine = 30;
    }
    if (audio != null) {
      audio!.enabled = settings.sound;
      audio!.masterVolume = settings.volume;
    }
    killFeed.removeWhere((e) => world.elapsed - e.time > 6);
    effects.update(dt);
    directionalHit = math.max(0, directionalHit - dt);
    _shotCooldown = math.max(0, _shotCooldown - dt);
    bloom = math.max(0, bloom - dt * (firing ? .012 : .09));
    _shakeUntil.removeWhere((o, t) => t < world.elapsed);
    _structureHP.removeWhere((o, hp) => !world.obstacles.contains(o));
    _updateProjectiles(dt);
    hitMarker = math.max(0, hitMarker - dt);
    damageFlash = math.max(0, damageFlash - dt);
    _messageRemaining -= dt;
    if (_messageRemaining <= 0) {
      message = '';
    }
    for (var i = world.tracers.length - 1; i >= 0; i--) {
      final t = world.tracers[i];
      t.remaining -= dt;
      if (t.remaining <= 0) {
        world.tracers.removeAt(i);
      }
    }
    _updateFalling(dt);
    _traversalCooldown = math.max(0, _traversalCooldown - dt);
    final player = world.player;
    final previous = player.position;
    final length = movement.distance;
    final input = length > 1 ? movement / length : movement;
    final speed = player.gliding
        ? 14.0
        : aiming
            ? 4.4
            : sprint && !building
                ? 11.5
                : 8.2;
    characterController.move(
        world, Vec3(input.dx, 0, -input.dy).rotateY(player.yaw), speed, dt);
    player.speed =
        dt > 0 ? horizontalDistance(previous, player.position) / dt : 0;
    _orientLegs(player, player.position - previous, dt);
    _gravity(player, dt);
    _traversal();
    _footstep -= dt;
    if (player.speed > 1 && player.grounded && _footstep <= 0) {
      _footstep = sprint ? .22 : .34;
      audio?.play(GameSound.step, volume: .22);
    }
    if (healRemaining > 0) {
      if (movement.distance > .08 || firing || !player.alive) {
        _cancelHeal();
      } else {
        healRemaining = math.max(0, healRemaining - dt);
        if (healRemaining == 0) {
          _finishHeal();
        }
      }
    }
    if (reloadRemaining > 0) {
      if (firing && slot == WeaponSlot.shotgun && magazine > 0) {
        reloadRemaining = 0;
        _reloadSlot = null;
      } else {
        reloadRemaining = math.max(0, reloadRemaining - dt);
        if (reloadRemaining == 0 && _reloadSlot == slot) {
          final count = math.min(
              slot == WeaponSlot.shotgun ? 1 : math.max(0, capacity - magazine),
              reserve);
          magazine += count;
          reserve -= count;
          if (slot == WeaponSlot.shotgun &&
              magazine < capacity &&
              reserve > 0) {
            reloadRemaining = .62;
          } else {
            _reloadSlot = null;
          }
        }
      }
    }
    cameraRig.update(world, pitch, aiming, sprint && player.speed > 7.6, dt,
        zoom: adsZoom);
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
        if (training) {
          _gravity(bot, dt);
          _animate(bot, dt);
        } else {
          _updateBot(bot, dt);
        }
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
      if (!training &&
          bot.alive &&
          horizontalDistance(bot.position, Vec3.zero) > world.stormRadius) {
        bot.health = math.max(0, bot.health - dt * 10);
        if (!bot.alive) {
          _eliminate(bot, false);
        }
      }
    }
    if (killFeed.length > 4) {
      killFeed.removeRange(4, killFeed.length);
    }
    if (player.alive) {
      _collectLoot();
    }
    if (!player.alive) {
      phase = MatchPhase.eliminated;
      player.fsm.step(
          alive: false,
          grounded: player.grounded,
          verticalSpeed: 0,
          speed: 0,
          dt: dt);
      player.fsm.transition(PlayerState.eliminated);
    } else if (!training && world.aliveBots == 0) {
      phase = MatchPhase.victory;
    }
    _hudElapsed += dt;
    if (_hudElapsed >= .1 || phase != MatchPhase.playing) {
      _hudElapsed = 0;
      hud.value++;
    }
  }

  void _orientLegs(Actor actor, Vec3 velocity, double dt) {
    final moving = horizontalDistance(velocity, Vec3.zero) > .001;
    var target = moving ? math.atan2(velocity.x, velocity.z) : actor.yaw;
    // Backpedal reverses the gait instead of spinning the hips by 180 degrees.
    if (math.cos(target - actor.yaw) < -.15) {
      target = wrapAngle(target + math.pi);
    }
    actor.legsYaw = wrapAngle(actor.legsYaw +
        wrapAngle(target - actor.legsYaw) *
            (1 - math.exp(-(moving ? 10 : 4) * dt)));
  }

  void _animate(Actor actor, double dt,
      {bool aiming = false, bool shooting = false}) {
    final previousMotion = actor.fsm.hfsm.motion.state;
    actor.fsm.step(
        gliding: actor.gliding,
        skydiving: actor.skydiving,
        harvesting:
            actor == world.player && slot == WeaponSlot.pickaxe && firing,
        healing: actor == world.player
            ? healRemaining > 0
            : actor is Bot && actor.brain.hfsm.tactical.state == Tactic.healing,
        alive: actor.alive,
        grounded: actor.grounded,
        verticalSpeed: actor.verticalSpeed,
        speed: actor.speed,
        aiming: aiming,
        shooting: shooting,
        building: actor == world.player && building,
        reloading: actor == world.player && reloadRemaining > 0,
        dt: dt);
    if (actor == world.player &&
        previousMotion != Motion.landing &&
        actor.fsm.hfsm.motion.state == Motion.landing) {
      cameraRig.kick(.18);
      effects.burst(actor.position, const Color(0x99DDD6AD),
          count: 4, force: 1);
    }
    actor.pose.update(
        dt: dt,
        time: world.elapsed,
        speed: actor.speed,
        grounded: actor.grounded,
        turn: actor == world.player ? movement.dx * .15 : 0,
        state: actor.fsm.state,
        hfsm: actor.fsm.hfsm,
        backpedal:
            actor.velocity.dot(const Vec3(0, 0, 1).rotateY(actor.yaw)) < -.2);
  }

  void _gravity(Actor actor, double dt) {
    final gliding = actor.gliding;
    CharacterController.vertical(world, actor, dt);
    if (gliding && !actor.gliding && actor == world.player) {
      cameraRig.kick(.25);
      announce('Pouso concluído');
    }
  }

  void _shoot() {
    if (world.player.gliding ||
        healRemaining > 0 ||
        _shotCooldown > 0 ||
        reloadRemaining > 0) {
      return;
    }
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
    if (!melee) {
      magazine--;
    }
    if (slot == WeaponSlot.rifle) {
      bloom = math.min(.055, bloom + .006);
    }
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
      if (nearest != null) {
        _hitBot(nearest, 35, false, ranged: false);
      }
      if (nearest == null) {
        gather();
      }
      return;
    }
    final cam = camera;
    var distance = world.raycastObstacles(cam.position, cam.forward, 260);
    for (final bot in world.bots) {
      if (!bot.alive) {
        continue;
      }
      final hit = raySphere(
          cam.position, cam.forward, bot.position + const Vec3(0, 1.1, 0), .85);
      if (hit != null && hit < distance) {
        distance = hit;
      }
    }
    final target = cam.position + cam.forward * distance;
    final muzzle = world.player.position +
        const Vec3(.4, 1.38, .8).rotateY(world.player.yaw);
    final centerDirection =
        assistedDirection(muzzle, (target - muzzle).normalized);
    final pellets = WeaponStats.pellets(slot);
    for (var pellet = 0; pellet < pellets; pellet++) {
      shotsFired++;
      // Evenly distributed concentric cone; center pellet follows the reticle.
      final angle =
          pellets == 1 ? _random.nextDouble() * math.pi * 2 : pellet * 2.399963;
      final spread = slot == WeaponSlot.sniper
          ? (aiming ? 0.0 : .022)
          : pellets == 1
              ? (bloom - .006) *
                  (aiming ? .45 : 1) *
                  math.sqrt(_random.nextDouble())
              : .085 * math.sqrt(pellet / (pellets - 1));
      final right = const Vec3(1, 0, 0).rotateY(world.player.yaw);
      final direction = (centerDirection +
              right * (math.cos(angle) * spread) +
              Vec3(0, math.sin(angle) * spread, 0))
          .normalized;
      if (slot == WeaponSlot.shotgun) {
        final projectile = projectiles.acquire();
        if (projectile != null) {
          projectile.position.copy(muzzle);
          projectile.direction.copy(direction);
          projectile.damage = WeaponStats.damage(slot, rarity);
          projectile.traveled = 0;
        }
        world.trace(muzzle, muzzle + direction * .8);
        continue;
      }
      var bulletDistance = world.raycastObstacles(
          muzzle, direction, slot == WeaponSlot.sniper ? 300 : 190);
      final obstruction = _obstruction(muzzle, direction, bulletDistance);
      Bot? victim;
      bool critical = false;
      for (final bot in world.bots) {
        if (!bot.alive) {
          continue;
        }
        final head = raySphereAt(muzzle, direction, bot.position.x,
            bot.position.y + 1.82, bot.position.z, .3);
        final body = raySphereAt(muzzle, direction, bot.position.x,
            bot.position.y + .95, bot.position.z, .65);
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
      world.trace(muzzle, end);
      effects.burst(end, const Color(0xFFFFCF7A), count: pellets == 1 ? 3 : 1);
      if (victim == null && obstruction != null) {
        damageStructure(
            obstruction, WeaponStats.damage(slot, rarity).toDouble());
      }
      if (victim != null) {
        final falloff = pellets == 1
            ? 1.0
            : (1 - bulletDistance / 40).clamp(.2, 1.0).toDouble();
        final amount =
            (WeaponStats.damage(slot, rarity) * falloff * (critical ? 1.6 : 1))
                .round();
        _hitBot(victim, amount, critical);
      }
    }
    hud.value++;
  }

  /// Small touch cone, limited correction; LOS from muzzle prevents wall locks.
  Vec3 assistedDirection(Vec3 origin, Vec3 direction) {
    Bot? best;
    var alignment = math.cos(.035);
    for (final bot in world.bots) {
      if (!bot.alive) {
        continue;
      }
      final delta = bot.position + const Vec3(0, 1.15, 0) - origin;
      if (delta.length > 100 || delta.length < 3) {
        continue;
      }
      final dot = delta.normalized.dot(direction);
      if (dot > alignment &&
          world.raycastObstacles(origin, delta.normalized, delta.length) >=
              delta.length - .7) {
        best = bot;
        alignment = dot;
      }
    }
    if (best == null) {
      return direction;
    }
    final toward = (best.position + const Vec3(0, 1.15, 0) - origin).normalized;
    return (direction * .72 + toward * .28).normalized;
  }

  Obstacle? _obstruction(Vec3 origin, Vec3 direction, double distance) {
    Obstacle? nearest;
    var best = distance + .001;
    for (final o in world.obstacles) {
      final hit = world.obstacleHit(origin, direction, o);
      if (hit != null && hit < best) {
        nearest = o;
        best = hit;
      }
    }
    return nearest;
  }

  void _updateProjectiles(double dt) {
    for (var index = projectiles.length - 1; index >= 0; index--) {
      if (_advancePellet(projectiles[index], dt)) {
        projectiles.removeAt(index);
      }
    }
  }

  bool _advancePellet(Pellet pellet, double dt) {
    final step = math.min(320 * dt, 60 - pellet.traveled);
    if (step <= 0) {
      return true;
    }
    var distance =
        world.raycastObstacles(pellet.position, pellet.direction, step);
    final obstacle = _obstruction(pellet.position, pellet.direction, distance);
    Bot? victim;
    var critical = false;
    for (final bot in world.bots) {
      if (!bot.alive) {
        continue;
      }
      final head = raySphereAt(pellet.position, pellet.direction,
          bot.position.x, bot.position.y + 1.82, bot.position.z, .3);
      final body = raySphereAt(pellet.position, pellet.direction,
          bot.position.x, bot.position.y + .95, bot.position.z, .65);
      final hit = head == null
          ? body
          : body == null
              ? head
              : math.min(head, body);
      if (hit != null && hit < distance) {
        victim = bot;
        distance = hit;
        critical = head != null && (body == null || head < body);
      }
    }
    final end = pellet.position + pellet.direction * distance;
    world.trace(pellet.position, end);
    pellet.position.copy(end);
    pellet.traveled += distance;
    if (victim != null) {
      final falloff = (1 - pellet.traveled / 40).clamp(.2, 1.0);
      _hitBot(victim, (pellet.damage * falloff * (critical ? 1.6 : 1)).round(),
          critical);
      return true;
    }
    if (obstacle != null) {
      damageStructure(obstacle, pellet.damage.toDouble());
      effects.burst(end, const Color(0xFFE6C982), count: 2);
      return true;
    }
    return distance < step || pellet.traveled >= 60;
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
    if (target == null) {
      return;
    }
    if (target.built) {
      // Building then extracting must never mint more resources than it costs.
      damageStructure(target, 35);
      effects.burst(origin + forward * nearest, const Color(0xFFC6B291),
          count: 5, force: 1.5);
      return;
    }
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
            : const Color(0xFFADA891),
        count: 5,
        force: 1.5);
    damageStructure(target, 35);
    announce(
        '+${resource == MaterialKind.wood ? 12 : resource == MaterialKind.stone ? 10 : 8} ${const [
      'MADEIRA',
      'PEDRA',
      'FERRAGEM'
    ][resource.index]}');
  }

  void _hitBot(Bot bot, int amount, bool critical, {bool ranged = true}) {
    if (ranged) shotsHit++;
    if (training) {
      bot.health = 100000;
      bot.shield = 0;
    }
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
    audio?.play(GameSound.hitmarker, volume: .35);
    if (shield && bot.shield == 0) {
      audio?.play(GameSound.shieldBreak);
    }
    if (!bot.alive) {
      _eliminate(bot, true);
    }
  }

  void _eliminate(Bot bot, bool credited, {String killer = 'TEMPESTADE'}) {
    killFeed.insert(
        0,
        KillEvent(
            credited ? 'VOCÊ' : killer, 'ECO-${bot.id + 1}', world.elapsed));
    if (killFeed.length > 4) {
      killFeed.removeLast();
    }
    bot.fsm.step(
        alive: false,
        grounded: bot.grounded,
        verticalSpeed: 0,
        speed: 0,
        dt: 1 / 60);
    bot.brain.step(health: 0, distance: 0, visible: false, dt: 1 / 60);
    bot.fsm.transition(PlayerState.eliminated);
    bot.brain.transition(BotState.eliminated);
    effects.burst(bot.position + const Vec3(0, 1, 0), const Color(0xFFC6B794),
        count: 5, force: 1.5);
    if (credited) {
      eliminations++;
      world.loot.add(Loot(bot.position, LootKind.ammo));
      world.loot.add(Loot(bot.position + const Vec3(1, 0, 0), LootKind.wood));
      announce('ELIMINAÇÃO  +25 XP');
    }
  }

  void _updateBot(Bot bot, double dt) {
    if (bot.gliding) {
      final target = bot.dropTarget ?? bot.patrolTarget;
      final delta =
          Vec3(target.x - bot.position.x, 0, target.z - bot.position.z);
      final oldX = bot.position.x, oldZ = bot.position.z;
      if (delta.length > .6) {
        final velocity = delta.normalized * (bot.skydiving ? 9.0 : 7.0);
        world.move(bot, velocity * dt);
        bot.yaw = math.atan2(delta.x, delta.z);
        bot.legsYaw = bot.yaw;
      }
      _gravity(bot, dt);
      bot.speed = math.sqrt(math.pow(bot.position.x - oldX, 2) +
              math.pow(bot.position.z - oldZ, 2)) /
          dt;
      bot.brain.step(
          health: bot.health,
          distance: 999,
          visible: false,
          airDrop: true,
          dt: dt);
      _animate(bot, dt);
      return;
    }
    final player = world.player;
    final old = bot.position;
    final delta = player.position - bot.position;
    final distance = horizontalDistance(bot.position, player.position);
    final eye = bot.position + const Vec3(0, 1.4, 0);
    final line = player.position + const Vec3(0, 1.1, 0) - eye;
    final visible = distance < 58 &&
        world.raycastObstacles(eye, line.normalized, line.length) >=
            line.length - .5;
    bot.heardRemaining -= dt;
    bot.hurtRemaining -= dt;
    Loot? nearestLoot;
    var lootScore = 45.0;
    for (final item in world.loot) {
      if (item.collected ||
          horizontalDistance(item.position, Vec3.zero) >
              world.stormRadius - 3) {
        continue;
      }
      final distance = horizontalDistance(bot.position, item.position);
      final score = distance * (item.kind == LootKind.chest ? .65 : 1);
      if (distance < 45 && score < lootScore) {
        nearestLoot = item;
        lootScore = score;
      }
    }
    if (bot.lootTarget != nearestLoot) {
      bot.chestProgress = 0;
      bot.lootTarget = nearestLoot;
    }
    final lootDistance = nearestLoot == null
        ? double.infinity
        : horizontalDistance(bot.position, nearestLoot.position);
    bot.brain.step(
        lootAvailable: nearestLoot != null,
        atChest: nearestLoot?.kind == LootKind.chest && lootDistance < 2.1,
        stormThreat:
            horizontalDistance(bot.position, Vec3.zero) > world.stormRadius - 5,
        health: bot.health,
        distance: distance,
        visible: visible,
        heardShot: bot.heardRemaining > 0,
        recentlyHurt: bot.hurtRemaining > 0,
        safeToHeal: !visible && bot.hurtRemaining <= -1.8 && bot.healBudget > 0,
        dt: dt);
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
      case BotState.seekLoot:
      case BotState.openChest:
        if (nearestLoot != null) {
          target = nearestLoot.position;
          if (lootDistance < 2.1 &&
              (nearestLoot.position.y - bot.position.y).abs() < 2) {
            final chest = nearestLoot.kind == LootKind.chest;
            if (chest) {
              bot.chestProgress += dt;
            }
            if (!chest || bot.chestProgress >= .8) {
              nearestLoot.collected = true;
              if (chest) {
                nearestLoot.openedAt = world.elapsed;
                audio?.play(GameSound.chest, volume: .18);
              }
              bot.lootCollected++;
              if (nearestLoot.rarity.index > bot.rarity.index) {
                bot.rarity = nearestLoot.rarity;
              }
              bot.weapon = bot.rarity.index >= 2 && bot.id.isEven
                  ? WeaponSlot.shotgun
                  : WeaponSlot.rifle;
              bot.shield = math.min(100, bot.shield + 15);
              bot.healBudget = math.min(60, bot.healBudget + 10);
              bot.chestProgress = 0;
            }
          }
        }
        if (horizontalDistance(bot.position, target) < 2) {
          bot.patrolTarget = Vec3(
              (bot.position.x + _random.nextDouble() * 18 - 9)
                  .clamp(-145.0, 145.0)
                  .toDouble(),
              0,
              (bot.position.z + _random.nextDouble() * 18 - 9)
                  .clamp(-145.0, 145.0)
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
      case BotState.evadeStorm:
        target = bot.position * .4;
        moveSpeed = 6;
      case BotState.eliminated:
      case BotState.airDrop:
        return;
    }
    if (nearestLoot != null &&
        (bot.brain.state == BotState.seekLoot ||
            bot.brain.state == BotState.openChest ||
            bot.brain.state == BotState.patrol)) {
      target = botNavigation.lootWaypoint(world, bot, nearestLoot);
    }
    if (horizontalDistance(bot.position, Vec3.zero) > world.stormRadius - 3) {
      target = bot.position * .4;
      moveSpeed = 6;
    }
    final direction = target - bot.position;
    bot.yaw = visible
        ? math.atan2(delta.x, delta.z)
        : math.atan2(direction.x, direction.z);
    if (horizontalDistance(target, bot.position) > .3) {
      final steering = botNavigation.steer(world, bot, target, dt);
      world.move(bot, steering * (dt * moveSpeed));
    } else {
      botNavigation.rest(bot);
    }
    _gravity(bot, dt);
    bot.speed = dt > 0 ? horizontalDistance(old, bot.position) / dt : 0;
    bot.shotCooldown -= dt;
    final firingState = bot.brain.state == BotState.engage ||
        bot.brain.state == BotState.strafe;
    if (player.alive &&
        visible &&
        distance < 55 &&
        firingState &&
        bot.shotCooldown <= 0) {
      bot.burstShots++;
      bot.shotCooldown =
          bot.burstShots % 3 == 0 ? 1.2 + _random.nextDouble() * .5 : .18;
      final accurate = _random.nextDouble() < .52;
      final end = accurate
          ? player.position + const Vec3(0, 1.1, 0)
          : player.position + const Vec3(3, 2, 0);
      world.trace(eye, end, enemy: true);
      bot.pose.shot();
      audio?.play(GameSound.rifle,
          volume: (.25 * (1 - distance / 35)).clamp(0.0, .25).toDouble());
      if (accurate) {
        final amount = bot.weapon == WeaponSlot.shotgun
            ? (24 * (1 - distance / 40).clamp(.2, 1)).toDouble()
            : 3.5 + bot.rarity.index;
        _damage(player, amount, source: bot.position);
        if (!player.alive) {
          killFeed.insert(
              0, KillEvent('ECO-${bot.id + 1}', 'VOCÊ', world.elapsed));
        }
      }
    }
    if (!visible && bot.shotCooldown <= 0) {
      for (final other in world.bots) {
        if (other == bot || !other.alive) {
          continue;
        }
        final aim = other.position + const Vec3(0, 1.1, 0) - eye;
        if (aim.length > 25 ||
            world.raycastObstacles(eye, aim.normalized, aim.length) <
                aim.length - .5) {
          continue;
        }
        bot.yaw = math.atan2(aim.x, aim.z);
        world.trace(eye, other.position + const Vec3(0, 1.1, 0), enemy: true);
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
        if (!other.alive) {
          _eliminate(other, false, killer: 'ECO-${bot.id + 1}');
        }
        break;
      }
    }
    _orientLegs(bot, bot.position - old, dt);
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
    if (actor == world.player && amount > 0) {
      _cancelHeal();
    }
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
    if (shield > 0 && actor.shield == 0) {
      audio?.play(GameSound.shieldBreak);
    }
  }

  void _collectLoot() {
    for (final loot in world.loot) {
      if (loot.collected ||
          loot.position.distanceTo(world.player.position) > 2.1) {
        continue;
      }
      switch (loot.kind) {
        case LootKind.health:
          if (world.player.health >= 100) {
            continue;
          }
          world.player.health = math.min(100, world.player.health + 40);
          announce('+40 de vida');
        case LootKind.shield:
          if (world.player.shield >= 100) {
            continue;
          }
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
          if (loot.rarity.index <= rarity.index) {
            continue;
          }
          rarity = loot.rarity;
          announce('RIFLE ${rarity.name.toUpperCase()}  •  dano ampliado');
        case LootKind.chest:
          loot.openedAt = world.elapsed;
          reserve += 30;
          wood += 40;
          medkits++;
          if (loot.rarity.index > rarity.index) {
            rarity = loot.rarity;
          }
          audio?.play(GameSound.chest);
          effects.burst(
              loot.position + const Vec3(0, 1, 0), const Color(0xFFFFDB71),
              count: 5);
          announce('BAÚ ABERTO  •  arma, munição e kit');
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
