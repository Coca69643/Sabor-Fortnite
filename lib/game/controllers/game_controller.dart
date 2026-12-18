import 'character_controller.dart';
import 'bot_navigation.dart';
import '../engine/quality_scaler.dart';
import '../telemetry/perf_diagnostics.dart';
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

enum SoundCueKind { shot, step, chest }

class SoundCue {
  SoundCue(this.position, this.kind, this.remaining);
  Vec3 position;
  SoundCueKind kind;
  double remaining;
}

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
  final profiler = FrameProfiler();
  final hud = ValueNotifier<int>(0);
  MatchPhase phase = MatchPhase.playing;
  Offset movement = Offset.zero;
  double pitch = -.09;
  double get sensitivity => settings.cameraSensitivity;
  set sensitivity(double value) => settings.cameraSensitivity = value;
  bool firing = false, building = false, paused = false, aiming = false;
  bool sprint = false, autoRun = false, buildDoorway = false;
  int buildRotationQuarterTurns = 0;
  bool get crouching => world.player.crouching;
  double killMarker = 0;
  bool lastHitWasShield = false;
  double _autoFireLock = 0;
  final List<SoundCue> soundCues = [];

  void _emitSoundCue(Vec3 pos, SoundCueKind kind, [double duration = 0.75]) {
    for (final c in soundCues) {
      if (c.kind == kind && horizontalDistance(c.position, pos) < 4.5) {
        c.position = pos;
        c.remaining = math.max(c.remaining, duration);
        return;
      }
    }
    if (soundCues.length >= 12) {
      soundCues.removeAt(0);
    }
    soundCues.add(SoundCue(pos, kind, duration));
  }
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
      return;
    }
    final signalRift = world.signalRiftAnchor;
    if (signalRift != null &&
        horizontalDistance(p.position, signalRift) < 1.55 &&
        (p.position.y - signalRift.y).abs() < 1.35) {
      p.position = Vec3(
        signalRift.x - 6,
        signalRift.y + 42,
        signalRift.z - 6,
      );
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
    var sens = !aiming
        ? settings.cameraSensitivity
        : slot == WeaponSlot.sniper
            ? settings.scopeSensitivity
            : settings.aimSensitivity;
    // Predictable target friction slowdown (never snaps or locks through walls).
    if (settings.aimMode != AimMode.manual &&
        slot != WeaponSlot.pickaxe &&
        slot != WeaponSlot.heal) {
      final cam = camera;
      for (final bot in world.bots) {
        if (!bot.alive) continue;
        final toBot = bot.position + const Vec3(0, 1.15, 0) - cam.position;
        final dist = toBot.length;
        if (dist < 2.5 || dist > 95) continue;
        final dot = toBot.normalized.dot(cam.forward);
        if (dot > math.cos(.075) &&
            world.raycastObstacles(cam.position, toBot.normalized, dist) >=
                dist - .6) {
          sens *= 0.58;
          break;
        }
      }
    }
    world.player.yaw =
        wrapAngle(world.player.yaw + delta.dx * .005 * sens);
    pitch =
        (pitch + delta.dy * .004 * sens * (settings.invertY ? 1 : -1))
            .clamp(-.75, .65)
            .toDouble();
  }

  void jump() {
    if (!world.player.gliding && !paused && phase == MatchPhase.playing) {
      world.player.crouching = false;
      characterController.requestJump();
      effects.burst(world.player.position, const Color(0xBBD9D7AB),
          count: 4, force: 1);
      audio?.play(GameSound.jump);
    }
  }

  void toggleCrouch() {
    if (paused || phase != MatchPhase.playing || world.player.gliding) return;
    world.player.crouching = !world.player.crouching;
    if (world.player.crouching) {
      sprint = false;
      autoRun = false;
    }
    hud.value++;
  }

  void toggleAutoRun() {
    if (paused || phase != MatchPhase.playing) return;
    autoRun = !autoRun;
    if (autoRun) {
      world.player.crouching = false;
      sprint = true;
      announce('Corrida automática ativada');
    }
    hud.value++;
  }

  void rotateBuild() {
    buildRotationQuarterTurns = (buildRotationQuarterTurns + 1) % 4;
    hud.value++;
  }

  void editFacingWall() {
    if (paused || phase != MatchPhase.playing) return;
    final origin = world.player.position + const Vec3(0, 1.15, 0);
    final forward = const Vec3(0, 0, 1).rotateY(world.player.yaw);
    var bestDist = 5.8;
    var bestIndex = -1;
    for (var i = 0; i < world.obstacles.length; i++) {
      final o = world.obstacles[i];
      if (!o.built || o.kind != ObstacleKind.wall) continue;
      final d = horizontalDistance(o.position, world.player.position);
      if (d < bestDist) {
        final toWall = (o.center - origin).normalized;
        if (toWall.dot(forward) > 0.35) {
          bestDist = d;
          bestIndex = i;
        }
      }
    }
    if (bestIndex >= 0) {
      final target = world.obstacles[bestIndex];
      final nextDoor = !target.doorway;
      world.obstacles[bestIndex] = target.copyWith(
        doorway: nextDoor,
        visual: nextDoor ? 10 : 0,
      );
      audio?.play(GameSound.build);
      announce(nextDoor ? 'Porta aberta na parede' : 'Parede restaurada');
      hud.value++;
      return;
    }
    if (building && buildKind == BuildKind.wall) {
      buildDoorway = !buildDoorway;
      announce(buildDoorway ? 'Molde: parede com porta' : 'Molde: parede cheia');
      hud.value++;
    }
  }

  Loot? get nearbyInteractableLoot {
    Loot? best;
    var bestDist = 2.6;
    for (final l in world.loot) {
      if (l.collected) continue;
      final d = l.position.distanceTo(world.player.position);
      if (d < bestDist) {
        bestDist = d;
        best = l;
      }
    }
    return best;
  }

  void interact() {
    if (paused || phase != MatchPhase.playing || !world.player.alive) return;
    final item = nearbyInteractableLoot;
    if (item != null) {
      _collectSingleLoot(item);
      hud.value++;
    }
  }

  void toggleAim() {
    aiming = !aiming;
    if (aiming) {
      sprint = false;
      autoRun = false;
    }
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
    if (value != BuildKind.wall) {
      buildDoorway = false;
    }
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
    final snappedYaw =
        (world.player.yaw / (math.pi / 2)).round() * (math.pi / 2) +
            buildRotationQuarterTurns * (math.pi / 2);
    final isDoor = buildKind == BuildKind.wall && buildDoorway;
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
        yaw: snappedYaw,
        built: true,
        doorway: isDoor,
        visual: isDoor ? 10 : 0,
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
    for (var i = soundCues.length - 1; i >= 0; i--) {
      soundCues[i].remaining -= dt;
      if (soundCues[i].remaining <= 0) {
        soundCues.removeAt(i);
      }
    }
    effects.update(dt);
    directionalHit = math.max(0, directionalHit - dt);
    killMarker = math.max(0, killMarker - dt);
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
    world.spatial.rebuildActors(player, world.bots);
    final previous = player.position;
    if (autoRun && (movement.dy > 0.35 || firing || aiming || building)) {
      autoRun = false;
    }
    final rawMove = autoRun && movement.distance < 0.15
        ? const Offset(0, -1)
        : movement;
    final length = rawMove.distance;
    final input = length > 1 ? rawMove / length : rawMove;
    final speed = player.gliding
        ? 14.0
        : player.crouching
            ? 5.0
            : aiming
                ? 4.4
                : (sprint || autoRun) && !building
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
      _footstep = player.crouching
          ? .42
          : (sprint || autoRun)
              ? .22
              : .34;
      audio?.playFootstep(
        surface: world.surfaceMaterialAt(player.position),
        volume: player.crouching ? .11 : .24,
      );
    }
    if (simulationSteps % 15 == 0) {
      for (final l in world.loot) {
        if (!l.collected &&
            l.kind == LootKind.chest &&
            horizontalDistance(l.position, player.position) < 18) {
          _emitSoundCue(l.position, SoundCueKind.chest, 0.32);
        }
      }
    }
    if (healRemaining > 0) {
      if (rawMove.distance > .08 || firing || !player.alive) {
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
    cameraRig.update(
        world, pitch, aiming, (sprint || autoRun) && player.speed > 7.6, dt,
        zoom: adsZoom);
    var autoTriggered = false;
    if (!firing &&
        !building &&
        settings.aimMode == AimMode.autoFire &&
        slot != WeaponSlot.pickaxe &&
        slot != WeaponSlot.heal &&
        !player.gliding &&
        reloadRemaining <= 0 &&
        healRemaining <= 0) {
      if (_reticleOnVisibleEnemy()) {
        _autoFireLock += dt;
        if (_autoFireLock >= 0.09) {
          autoTriggered = true;
          _shoot();
        }
      } else {
        _autoFireLock = 0;
      }
    } else {
      _autoFireLock = 0;
    }
    if (firing) {
      if (building) {
        build();
      } else {
        _shoot();
      }
    }
    _animate(player, dt,
        aiming: aiming,
        shooting: (firing || autoTriggered) && _shotCooldown > 0,
        strafeInput: input.dx);
    for (var i = 0; i < world.bots.length; i++) {
      final bot = world.bots[i];
      if (bot.alive) {
        if (training) {
          _gravity(bot, dt);
          _animate(bot, dt);
        } else {
          _updateBot(bot, dt);
        }
      } else {
        bot.deathTimer = math.max(0, bot.deathTimer - dt);
        bot.dissolve = math.min(1, bot.dissolve + dt * 1.4);
        bot.pose.update(
          dt: dt,
          time: world.elapsed,
          speed: 0,
          grounded: true,
          turn: 0,
          state: PlayerState.eliminated,
          alive: false,
          hfsm: bot.fsm.hfsm,
        );
      }
    }
    world.separateActors(dt);
    if (outsideStorm) {
      final wasAlive = player.alive;
      _damage(player, dt * 8, silentTick: simulationSteps % 45 != 0);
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

  bool _reticleOnVisibleEnemy() {
    final cam = camera;
    final maxDist = slot == WeaponSlot.shotgun ? 24.0 : 75.0;
    final wallDist = world.raycastObstacles(cam.position, cam.forward, maxDist);
    for (final bot in world.bots) {
      if (!bot.alive) continue;
      final hit = raySphere(
          cam.position, cam.forward, bot.position + const Vec3(0, 1.15, 0), .78);
      if (hit != null && hit < wallDist) {
        return true;
      }
    }
    return false;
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
      {bool aiming = false, bool shooting = false, double strafeInput = 0}) {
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
        crouching: actor.crouching,
        alive: actor.alive,
        strafeInput: strafeInput,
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
    if (melee) {
      cameraRig.kick(.18);
    } else if (slot == WeaponSlot.sniper) {
      cameraRig.kick(.76, verticalKick: .036);
    } else if (slot == WeaponSlot.shotgun) {
      cameraRig.kick(.58, verticalKick: .024);
    } else {
      cameraRig.kick(.22, verticalKick: .008);
    }
    audio?.play(
        melee
            ? GameSound.pickaxe
            : slot == WeaponSlot.shotgun
                ? GameSound.shotgun
                : GameSound.rifle,
        pitch: (slot == WeaponSlot.sniper ? 0.84 : 1.0) + rarity.index * .05);
    // Distance-noised gunshot perception: bots hear approximate origin, never exact GPS.
    _broadcastGunshot(world.player.position,
        shooter: world.player, maxRange: melee ? 16 : 52);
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
    final crouchFactor = world.player.crouching ? 0.68 : 1.0;
    final pellets = WeaponStats.pellets(slot);
    for (var pellet = 0; pellet < pellets; pellet++) {
      shotsFired++;
      final angle =
          pellets == 1 ? _random.nextDouble() * math.pi * 2 : pellet * 2.399963;
      final spread = (slot == WeaponSlot.sniper
              ? (aiming ? 0.0 : .022)
              : pellets == 1
                  ? (bloom - .006) *
                      (aiming ? .45 : 1) *
                      math.sqrt(_random.nextDouble())
                  : .085 * math.sqrt(pellet / (pellets - 1))) *
          crouchFactor;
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
      effects.burst(end,
          critical ? const Color(0xFFFF9838) : const Color(0xFFFFCF7A),
          count: pellets == 1 ? (critical ? 7 : 4) : 2);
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

  /// Small touch cone, limited correction; disabled in manual mode; LOS verified.
  Vec3 assistedDirection(Vec3 origin, Vec3 direction) {
    if (settings.aimMode == AimMode.manual) {
      return direction;
    }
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
    return (direction * .76 + toward * .24).normalized;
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

  void _broadcastGunshot(Vec3 origin,
      {required Actor shooter, required double maxRange}) {
    for (var i = 0; i < world.bots.length; i++) {
      final listener = world.bots[i];
      if (!listener.alive || listener.gliding || identical(listener, shooter)) {
        continue;
      }
      final dist = horizontalDistance(listener.position, origin);
      if (dist >= maxRange) {
        continue;
      }
      final currentHeardDist =
          listener.heardPosition != null && listener.heardRemaining > 0
              ? horizontalDistance(listener.position, listener.heardPosition!)
              : double.infinity;
      if (dist <= currentHeardDist + 4.0) {
        final noiseAmp = (dist * 0.13).clamp(0.4, 6.5);
        final jitterAngle = _random.nextDouble() * math.pi * 2;
        listener.heardRemaining = 10.0;
        listener.heardPosition = Vec3(
          origin.x + math.cos(jitterAngle) * noiseAmp,
          origin.y,
          origin.z + math.sin(jitterAngle) * noiseAmp,
        );
      }
    }
  }

  void _applyBotDamageReaction(Bot victim, Actor attacker, Vec3 source,
      {bool forceHurt = false}) {
    victim.lastAttacker = attacker;
    victim.combatTarget = attacker;
    victim.lastKnownTargetPos = source;
    victim.targetMemoryRemaining = 10.0;
    victim.heardRemaining = math.max(victim.heardRemaining, 10.0);
    victim.heardPosition = source;
    final dx = source.x - victim.position.x,
        dz = source.z - victim.position.z;
    if (dx * dx + dz * dz > 0.0025) {
      victim.yaw = math.atan2(dx, dz);
    }
    if (forceHurt || victim.health < 32 || victim.coverCooldown <= 0) {
      victim.hurtRemaining = .65;
      victim.cover = null;
      victim.coverCooldown = 3.2;
    } else {
      victim.hurtRemaining = math.max(victim.hurtRemaining, .18);
    }
  }

  int _builtObstacleCount() {
    var count = 0;
    for (var i = 0; i < world.obstacles.length; i++) {
      if (world.obstacles[i].built) {
        count++;
      }
    }
    return count;
  }

  double _canBotSee(Bot bot, Vec3 eye, double forwardX, double forwardZ,
      Actor candidate, double maxDist) {
    if (!candidate.alive || candidate.gliding || identical(candidate, bot)) {
      return -1;
    }
    final dist = horizontalDistance(bot.position, candidate.position);
    if (dist >= maxDist) {
      return -1;
    }
    final tx = candidate.position.x - eye.x,
        ty = candidate.position.y + 1.1 - eye.y,
        tz = candidate.position.z - eye.z;
    final len = math.sqrt(tx * tx + ty * ty + tz * tz);
    if (len >= 0.05) {
      final inv = 1.0 / len;
      if (world.raycastObstacles(eye, Vec3(tx * inv, ty * inv, tz * inv), len) <
          len - .5) {
        return -1;
      }
    }
    final facingDot =
        len < 0.05 ? 1.0 : (tx * forwardX + tz * forwardZ) / len;
    final isRecentAttacker = identical(candidate, bot.lastAttacker) &&
        bot.targetMemoryRemaining > 7.5;
    if (dist < 26 ||
        bot.hurtRemaining > 0 ||
        isRecentAttacker ||
        facingDot > -0.25) {
      return dist;
    }
    return -1;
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
    bot.pose.triggerHurt(critical ? 1.0 : 0.8);
    if (!training && bot.alive) {
      _applyBotDamageReaction(bot, world.player, world.player.position,
          forceHurt: true);
      final jitter = (_random.nextDouble() - 0.5) * 3.0;
      bot.heardPosition = world.player.position + Vec3(jitter, 0, -jitter);
    } else {
      bot.hurtRemaining = .65;
      bot.heardRemaining = 10.0;
      final jitter = (_random.nextDouble() - 0.5) * 3.0;
      bot.heardPosition = world.player.position + Vec3(jitter, 0, -jitter);
    }
    effects.damage(bot.position + const Vec3(0, 2.2, 0), amount,
        shield: shield, critical: critical);
    effects.burst(
        bot.position + Vec3(0, critical ? 1.8 : 1.15, 0),
        critical
            ? const Color(0xFFFF8830)
            : shield
                ? const Color(0xFF5AD8FF)
                : const Color(0xFFFFDF7A),
        count: critical ? 8 : 5,
        force: critical ? 2.2 : 1.4);
    hitMarker = critical ? .26 : .18;
    audio?.play(critical ? GameSound.headshot : GameSound.hitmarker,
        volume: critical ? .48 : .36);
    if (shield && bot.shield == 0) {
      audio?.play(GameSound.shieldBreak);
    }
    if (!bot.alive) {
      _eliminate(bot, true);
    }
  }

  void _eliminate(Bot bot, bool credited, {String killer = 'TEMPESTADE'}) {
    bot.deathTimer = 1.15;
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
        count: 7, force: 1.8);
    if (credited) {
      eliminations++;
      killMarker = .42;
      audio?.play(GameSound.kill, volume: .52);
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
    final playerDistance = horizontalDistance(bot.position, player.position);
    final eye = bot.position + const Vec3(0, 1.4, 0);
    bot.coverCooldown = math.max(0, bot.coverCooldown - dt);

    if (bot.combatTarget != null &&
        (!bot.combatTarget!.alive || bot.combatTarget!.gliding)) {
      bot.combatTarget = null;
      bot.lastKnownTargetPos = null;
      bot.targetMemoryRemaining = 0;
      bot.hadLineOfSight = false;
    }
    if (bot.lastAttacker != null && !bot.lastAttacker!.alive) {
      bot.lastAttacker = null;
    }

    // Choose nearest visible target (player or another alive bot).
    final forwardX = math.sin(bot.yaw), forwardZ = math.cos(bot.yaw);
    Actor? bestVisible;
    var bestVisibleDist = 58.0;
    final playerVisDist =
        _canBotSee(bot, eye, forwardX, forwardZ, player, bestVisibleDist);
    if (playerVisDist >= 0) {
      bestVisible = player;
      bestVisibleDist = playerVisDist;
    }
    for (var i = 0; i < world.bots.length; i++) {
      final other = world.bots[i];
      final d =
          _canBotSee(bot, eye, forwardX, forwardZ, other, bestVisibleDist);
      if (d >= 0) {
        bestVisible = other;
        bestVisibleDist = d;
      }
    }

    final visible = bestVisible != null;
    final switchedTarget =
        visible && !identical(bestVisible, bot.combatTarget);
    // ~240ms human reaction delay on unseen -> seen transition at medium/long range.
    if (visible &&
        (!bot.hadLineOfSight || switchedTarget) &&
        bestVisibleDist >= 6.5) {
      bot.reactionRemaining = math.max(bot.reactionRemaining, 0.24);
    }
    bot.hadLineOfSight = visible;
    bot.reactionRemaining = math.max(0, bot.reactionRemaining - dt);

    if (bestVisible != null) {
      bot.combatTarget = bestVisible;
      bot.lastKnownTargetPos = bestVisible.position;
      bot.targetMemoryRemaining = 10.0;
      bot.focusTime =
          switchedTarget ? dt : math.min(3.5, bot.focusTime + dt);
    } else {
      bot.targetMemoryRemaining = math.max(0, bot.targetMemoryRemaining - dt);
      bot.focusTime = math.max(0, bot.focusTime - dt * 1.8);
      if (bot.targetMemoryRemaining <= 0) {
        bot.lastKnownTargetPos = null;
        bot.combatTarget = null;
      }
    }

    // Bots hear non-crouching sprints within 18m (player or nearby bots).
    if (!visible) {
      Actor? loudRunner;
      var loudDist = 18.0;
      if (player.alive &&
          !player.gliding &&
          !player.crouching &&
          player.speed > 7.5 &&
          playerDistance < loudDist) {
        loudRunner = player;
        loudDist = playerDistance;
      }
      for (var i = 0; i < world.bots.length; i++) {
        final other = world.bots[i];
        if (identical(other, bot) ||
            !other.alive ||
            other.gliding ||
            other.crouching ||
            other.speed <= 7.5) {
          continue;
        }
        final d = horizontalDistance(bot.position, other.position);
        if (d < loudDist) {
          loudRunner = other;
          loudDist = d;
        }
      }
      if (loudRunner != null) {
        bot.heardRemaining = math.max(bot.heardRemaining, 3.5);
        bot.heardPosition ??= loudRunner.position +
            Vec3((_random.nextDouble() - .5) * 4, 0,
                (_random.nextDouble() - .5) * 4);
      }
    }

    bot.heardRemaining = math.max(0, bot.heardRemaining - dt);
    if (bot.heardRemaining <= 0) {
      bot.heardPosition = null;
    }
    bot.hurtRemaining -= dt;

    final Vec3? threatPos = bestVisible != null
        ? bestVisible.position
        : (bot.lastKnownTargetPos ??
            (bot.heardRemaining > 0 ? bot.heardPosition : null));
    final delta = threatPos != null
        ? threatPos - bot.position
        : Vec3(forwardX, 0, forwardZ);
    final distance = visible
        ? bestVisibleDist
        : (threatPos != null
            ? horizontalDistance(bot.position, threatPos)
            : 999.0);

    // Half-bot staggered tick for O(N) loot scan to halve perception CPU cost.
    Loot? nearestLoot = bot.lootTarget;
    if (nearestLoot != null && nearestLoot.collected) {
      nearestLoot = null;
      bot.lootTarget = null;
    }
    if ((simulationSteps + bot.id).isEven || nearestLoot == null) {
      Loot? scanned;
      var lootScore = 45.0;
      for (var i = 0; i < world.loot.length; i++) {
        final item = world.loot[i];
        if (item.collected ||
            horizontalDistance(item.position, Vec3.zero) >
                world.stormRadius - 3) {
          continue;
        }
        final dLoot = horizontalDistance(bot.position, item.position);
        final score = dLoot * (item.kind == LootKind.chest ? .65 : 1);
        if (dLoot < 45 && score < lootScore) {
          scanned = item;
          lootScore = score;
        }
      }
      if (bot.lootTarget != scanned) {
        bot.chestProgress = 0;
        bot.lootTarget = scanned;
      }
      nearestLoot = scanned;
    }

    final lootDistance = nearestLoot == null
        ? double.infinity
        : horizontalDistance(bot.position, nearestLoot.position);
    final hasMemoryOrSound =
        bot.heardRemaining > 0 || bot.targetMemoryRemaining > 0;
    bot.brain.step(
        target: visible ? bestVisible : bot.combatTarget,
        lootAvailable: nearestLoot != null,
        atChest: nearestLoot?.kind == LootKind.chest && lootDistance < 2.1,
        stormThreat:
            horizontalDistance(bot.position, Vec3.zero) > world.stormRadius - 5,
        health: bot.health,
        distance: distance,
        visible: visible,
        heardShot: hasMemoryOrSound,
        recentlyHurt: bot.hurtRemaining > 0,
        safeToHeal: !visible && bot.hurtRemaining <= -1.8 && bot.healBudget > 0,
        dt: dt);
    final wallOrigin = threatPos ?? player.position;
    if (bot.hurtRemaining > 0 &&
        !bot.builtCover &&
        _builtObstacleCount() < 48) {
      final threat = wallOrigin - bot.position;
      final toward = Vec3(threat.x, 0, threat.z).normalized;
      final p = bot.position + toward * 2.8;
      if (!world.blocked(p) &&
          horizontalDistance(p, wallOrigin) > 3 &&
          horizontalDistance(p, player.position) > 3) {
        world.obstacles.add(Obstacle(
            position: Vec3(p.x, GameWorld.terrainHeight(p.x, p.z), p.z),
            size: const Vec3(3, 2.8, .35),
            kind: ObstacleKind.wall,
            yaw: math.atan2(threat.x, threat.z),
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
                audio?.playSpatial(
                  GameSound.chest,
                  listener: player.position,
                  listenerYaw: player.yaw,
                  source: bot.position,
                  maxDistance: 36,
                  volume: .32,
                );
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
              (bot.position.x * 0.78 + _random.nextDouble() * 20 - 10)
                  .clamp(-145.0, 145.0)
                  .toDouble(),
              0,
              (bot.position.z * 0.78 + _random.nextDouble() * 20 - 10)
                  .clamp(-145.0, 145.0)
                  .toDouble());
        }
      case BotState.investigate:
        final mem = bot.lastKnownTargetPos ?? bot.heardPosition;
        if (mem != null) {
          if (bot.lastKnownTargetPos == null &&
              bot.heardPosition != null &&
              horizontalDistance(bot.position, bot.heardPosition!) < 2.2) {
            bot.heardRemaining = 0;
            bot.heardPosition = null;
          } else {
            // Approach via slight flank rather than straight-line wall-hack.
            final toMem = mem - bot.position;
            final perp = Vec3(toMem.z, 0, -toMem.x).normalized *
                (bot.id.isEven ? 3.2 : -3.2);
            target = toMem.length > 7 ? mem + perp : mem;
          }
        }
        moveSpeed = 4.1;
      case BotState.engage:
        if (bestVisible != null) {
          final flank = Vec3(delta.z, 0, -delta.x).normalized *
              (bot.id.isEven ? 2.5 : -2.5);
          target = distance > 14 ? bestVisible.position + flank : bot.position;
        } else {
          target =
              bot.lastKnownTargetPos ?? bot.heardPosition ?? bot.patrolTarget;
        }
        moveSpeed = 3.6;
      case BotState.strafe:
        final strafeUnit = Vec3(delta.z, 0, -delta.x).normalized;
        var side = bot.id.isEven ? 4.5 : -4.5;
        if (!world.traversable(
            bot, bot.position + strafeUnit * (side > 0 ? 1.2 : -1.2))) {
          side = -side;
        }
        target = bot.position + strafeUnit * side;
        moveSpeed = 4.0;
      case BotState.takeCover:
        if ((simulationSteps + bot.id).isEven || bot.cover == null) {
          bot.cover ??= _coverFor(bot, wallOrigin);
        }
        target = bot.cover!;
        moveSpeed = 5;
        if (!bot.builtCover &&
            bot.brain.elapsed < .1 &&
            _builtObstacleCount() < 48) {
          final toward = Vec3(delta.x, 0, delta.z).normalized;
          final p = bot.position + toward * 3;
          if (!world.blocked(p) &&
              horizontalDistance(p, wallOrigin) > 3 &&
              horizontalDistance(p, player.position) > 3) {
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
        bot.cover ??= _coverFor(bot, wallOrigin);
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
    final aimRef = visible
        ? delta
        : (bot.lastKnownTargetPos != null
            ? bot.lastKnownTargetPos! - bot.position
            : (bot.heardRemaining > 0 && bot.heardPosition != null
                ? bot.heardPosition! - bot.position
                : direction));
    if (aimRef.x * aimRef.x + aimRef.z * aimRef.z > 1e-6) {
      bot.yaw = math.atan2(aimRef.x, aimRef.z);
    }
    if (horizontalDistance(target, bot.position) > .3) {
      final steering = botNavigation.steer(world, bot, target, dt);
      world.move(bot, steering * (dt * moveSpeed));
    } else {
      botNavigation.rest(bot);
    }
    _gravity(bot, dt);
    bot.speed = dt > 0 ? horizontalDistance(old, bot.position) / dt : 0;
    if (bot.speed > 1.5 &&
        bot.grounded &&
        playerDistance < 25 &&
        (simulationSteps + bot.id * 5) % 20 == 0) {
      _emitSoundCue(bot.position, SoundCueKind.step, 0.45);
      audio?.playFootstep(
        surface: world.surfaceMaterialAt(bot.position),
        volume: 0.22,
        listener: player.position,
        listenerYaw: player.yaw,
        source: bot.position,
      );
    }
    bot.shotCooldown -= dt;
    final firingState = bot.brain.state == BotState.engage ||
        bot.brain.state == BotState.strafe ||
        (bot.brain.state == BotState.takeCover && bot.brain.elapsed > 0.35);
    if (bestVisible != null &&
        bestVisible.alive &&
        bot.reactionRemaining <= 0 &&
        distance < 55 &&
        firingState &&
        bot.shotCooldown <= 0) {
      bot.burstShots++;
      bot.shotCooldown =
          bot.burstShots % 3 == 0 ? 1.05 + _random.nextDouble() * .25 : .18;
      // Guaranteed hit at point-blank (<6.5m); distance dispersion beyond that.
      final hitChance = distance < 6.5
          ? 1.0
          : (0.62 -
                  distance * 0.0065 +
                  math.min(0.18, bot.focusTime * 0.07) -
                  (bestVisible.speed > 7.5 ? 0.14 : 0.0) -
                  (!bestVisible.grounded ? 0.16 : 0.0) -
                  (bot.speed > 2.5 ? 0.08 : 0.0))
              .clamp(0.18, 0.72);
      final accurate = _random.nextDouble() < hitChance;
      final missSpread =
          (1.1 + distance * 0.035) * (_random.nextBool() ? 1 : -1);
      final end = accurate
          ? bestVisible.position + const Vec3(0, 1.1, 0)
          : bestVisible.position +
              Vec3(missSpread, 0.8 + _random.nextDouble() * 0.9,
                  -missSpread * .6);
      world.trace(eye, end, enemy: true);
      bot.pose.shot();
      _broadcastGunshot(bot.position, shooter: bot, maxRange: 52);
      if (playerDistance < 65) {
        _emitSoundCue(bot.position, SoundCueKind.shot, 0.85);
      }
      audio?.playSpatial(
        bot.weapon == WeaponSlot.shotgun ? GameSound.shotgun : GameSound.rifle,
        listener: player.position,
        listenerYaw: player.yaw,
        source: bot.position,
        maxDistance: 58,
        volume: .42,
      );
      if (accurate) {
        if (identical(bestVisible, player)) {
          final amount = bot.weapon == WeaponSlot.shotgun
              ? (24 * (1 - distance / 40).clamp(.2, 1)).toDouble()
              : 3.5 + bot.rarity.index;
          _damage(player, amount, source: bot.position);
          if (!player.alive) {
            killFeed.insert(
                0, KillEvent('ECO-${bot.id + 1}', 'VOCÊ', world.elapsed));
          }
        } else if (bestVisible is Bot) {
          final amount = bot.weapon == WeaponSlot.shotgun
              ? (24 * (1 - distance / 40).clamp(.2, 1)).toDouble()
              : 11.0 + bot.rarity.index * 2.5;
          final absorbed = math.min(bestVisible.shield, amount);
          bestVisible.shield -= absorbed;
          bestVisible.health =
              math.max(0, bestVisible.health - (amount - absorbed));
          bestVisible.pose.triggerHurt(0.8);
          if (bestVisible.alive) {
            _applyBotDamageReaction(bestVisible, bot, bot.position);
          } else {
            _eliminate(bestVisible, false, killer: 'ECO-${bot.id + 1}');
          }
        }
      }
    }
    _orientLegs(bot, bot.position - old, dt);
    _animate(bot, dt, aiming: visible, shooting: bot.shotCooldown > 0.95);
  }

  Vec3 _coverFor(Bot bot, Vec3 threatOrigin) {
    Obstacle? best;
    var distance = 22.0;
    for (var i = 0; i < world.obstacles.length; i++) {
      final o = world.obstacles[i];
      final d = horizontalDistance(bot.position, o.position);
      if (o.kind != ObstacleKind.tree && o.size.y > 2 && d < distance) {
        best = o;
        distance = d;
      }
    }
    if (best == null) {
      final retreat = bot.position - threatOrigin;
      final dir = horizontalDistance(bot.position, threatOrigin) > 0.05
          ? Vec3(retreat.x, 0, retreat.z).normalized
          : const Vec3(0, 0, -1);
      return bot.position + dir * 7;
    }
    final away = best.position - threatOrigin;
    final dir = horizontalDistance(best.position, threatOrigin) > 0.05
        ? Vec3(away.x, 0, away.z).normalized
        : const Vec3(0, 0, -1);
    return best.position +
        dir * (math.max(best.size.x, best.size.z) / 2 + 1.4);
  }

  void _damage(Actor actor, double amount,
      {Vec3? source, bool silentTick = false}) {
    if (actor == world.player && amount > 0) {
      _cancelHeal();
    }
    final prevShield = actor.shield;
    final absorbed = math.min(actor.shield, amount);
    actor.shield -= absorbed;
    actor.health = math.max(0, actor.health - (amount - absorbed));
    actor.pose.triggerHurt(source != null ? 0.9 : 0.45);
    if (actor == world.player && amount > 0) {
      lastHitWasShield = absorbed > 0 && actor.health > 0;
      damageFlash = .65;
      directionalHit = math.max(directionalHit, source != null ? .72 : .42);
      if (source != null) {
        damageDirection = math.atan2(
            source.x - actor.position.x, source.z - actor.position.z);
        cameraRig.kick(.32);
      }
      if (!silentTick) {
        audio?.play(GameSound.damage, volume: .42);
      }
    }
    if (prevShield > 0 && actor.shield == 0) {
      audio?.play(GameSound.shieldBreak);
    }
  }

  bool _collectSingleLoot(Loot loot) {
    if (loot.collected) return false;
    switch (loot.kind) {
      case LootKind.health:
        if (world.player.health >= 100) {
          return false;
        }
        world.player.health = math.min(100, world.player.health + 40);
        announce('+40 de vida');
      case LootKind.shield:
        if (world.player.shield >= 100) {
          return false;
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
          return false;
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
    return true;
  }

  void _collectLoot() {
    if (!settings.autoPickup) {
      return;
    }
    for (final loot in world.loot) {
      if (loot.collected ||
          loot.position.distanceTo(world.player.position) > 2.1) {
        continue;
      }
      _collectSingleLoot(loot);
    }
  }

  @override
  void dispose() {
    profiler.dispose();
    hud.dispose();
    super.dispose();
  }
}
