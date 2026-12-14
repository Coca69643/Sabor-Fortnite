import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sabor_royale/core/app.dart';
import 'package:sabor_royale/core/navigation_fsm.dart';
import 'package:sabor_royale/core/profile/cosmetics.dart';
import 'package:sabor_royale/core/profile/player_profile.dart';
import 'package:sabor_royale/game/audio/audio_manager.dart';
import 'package:sabor_royale/game/controllers/game_controller.dart';
import 'package:sabor_royale/game/engine/camera.dart';
import 'package:sabor_royale/game/engine/math3d.dart';
import 'package:sabor_royale/game/engine/quality_scaler.dart';
import 'package:sabor_royale/game/engine/terrain.dart';
import 'package:sabor_royale/game/engine/world.dart';
import 'package:sabor_royale/game/entities/entities.dart';
import 'package:sabor_royale/game/ui/hud.dart';
import 'package:sabor_royale/game/ui/lobby_character.dart';
import 'package:sabor_royale/game/ui/touch_controls.dart';

({Map<String, dynamic> json, ByteData bytes, int binOffset}) _readGlb(
    String name) {
  final raw = File('assets/models/$name.glb').readAsBytesSync();
  final data = ByteData.sublistView(raw);
  final jsonLen = data.getUint32(12, Endian.little);
  final parsed = jsonDecode(utf8.decode(raw.sublist(20, 20 + jsonLen)))
      as Map<String, dynamic>;
  return (json: parsed, bytes: data, binOffset: 28 + jsonLen);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Etapa 1: AppNavigationFsm enforces valid 5-page + match transitions',
      () {
    final nav = AppNavigationFsm();
    addTearDown(nav.dispose);
    expect(nav.current, AppPage.lobby);
    expect(nav.rendersLobby3D, isTrue);
    expect(nav.isOpaqueSubpage, isFalse);
    expect(nav.canGoBack, isFalse);
    expect(nav.back(), isFalse);

    for (final sub in [
      AppPage.locker,
      AppPage.pass,
      AppPage.modes,
      AppPage.career,
    ]) {
      expect(nav.goTo(sub), isTrue);
      expect(nav.current, sub);
      expect(nav.isOpaqueSubpage, isTrue);
      expect(nav.canGoBack, isTrue);
      expect(nav.rendersLobby3D, sub == AppPage.locker);
      // Self-transition is rejected cleanly.
      expect(nav.goTo(sub), isFalse);
    }

    expect(nav.back(), isTrue);
    expect(nav.current, AppPage.lobby);
    expect(nav.startMatch(), isTrue);
    expect(nav.current, AppPage.inMatch);
    expect(nav.rendersLobby3D, isFalse);
    // Cannot jump directly from active match to Locker without exiting match.
    expect(nav.canTransitionTo(AppPage.locker), isFalse);
    expect(nav.goTo(AppPage.locker), isFalse);
    expect(nav.exitMatch(), isTrue);
    expect(nav.current, AppPage.lobby);
  });

  testWidgets(
      'Etapa 1: full-screen opaque pages, 3D pause policy, zero truncation on 16:9, 20:9 and 4:3',
      (tester) async {
    for (final size in const [
      Size(1280, 720), // 16:9
      Size(1600, 720), // 20:9
      Size(1024, 768), // 4:3
    ]) {
      SharedPreferences.setMockInitialValues({'zerivolt.profile.v3': ''});
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(const TimberfallApp());
      await tester.pump();

      // Edge-to-edge 3D Lobby fills 100% of screen width/height with zero letterbox.
      final lobbyRect = tester.getRect(find.byType(LobbyCharacter));
      expect(lobbyRect.left, 0);
      expect(lobbyRect.top, 0);
      expect(lobbyRect.width, size.width);
      expect(lobbyRect.height, size.height);
      expect(
          tester.widget<LobbyCharacter>(find.byType(LobbyCharacter)).paused,
          isFalse);

      // Locker: 40% left live 3D + right opaque surface + non-truncated Envelopamentos.
      await tester.tap(find.text('VESTIÁRIO'));
      await tester.pump();
      expect(find.byKey(const ValueKey('nav-back')), findsOneWidget);
      expect(find.byKey(const ValueKey('opaque-page-locker')), findsOneWidget);
      final locker3d = tester.getRect(find.byType(LobbyCharacter));
      expect(locker3d.width, closeTo(size.width * 0.40, 1.0));
      expect(
          tester.widget<LobbyCharacter>(find.byType(LobbyCharacter)).paused,
          isFalse);
      expect(find.text('Envelopamentos'), findsOneWidget);
      expect(find.textContaining('Envelop…'), findsNothing);

      // Pass: 100% opaque full-screen surface, 3D paused, Elite & Free track intact.
      await tester.tap(find.text('PASSE DE CAMPO'));
      await tester.pump();
      final passBg = tester.widget<ColoredBox>(
          find.byKey(const ValueKey('opaque-page-pass')));
      expect(passBg.color.a, 1.0);
      expect(
          tester.widget<LobbyCharacter>(find.byType(LobbyCharacter)).paused,
          isTrue);
      expect(find.text('PASSE ELITE • 500 CR'), findsOneWidget);
      expect(find.text('ATUAL'), findsOneWidget);

      // Modes: 100% opaque full-screen surface, 3D paused, single-line SELECIONAR.
      await tester.tap(find.text('MODOS DE JOGO'));
      await tester.pump();
      expect(
          tester.widget<LobbyCharacter>(find.byType(LobbyCharacter)).paused,
          isTrue);
      expect(find.text('SELECIONAR'), findsNWidgets(3));

      // Career: 100% opaque full-screen surface, 3D paused, coherent 0-match empty state.
      await tester.tap(find.text('CARREIRA'));
      await tester.pump();
      expect(
          tester.widget<LobbyCharacter>(find.byType(LobbyCharacter)).paused,
          isTrue);
      expect(find.text('0 XP TOTAL'), findsOneWidget);
      expect(find.text('TREINAR MIRA'), findsOneWidget);
      expect(find.text('INICIAR SOLO'), findsOneWidget);

      // VOLTAR returns cleanly to Lobby.
      await tester.tap(find.byKey(const ValueKey('nav-back')));
      await tester.pump();
      expect(find.text('PRONTO!'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  test(
      'Etapa 2: environment_props pivots normalized to y=0 and world ground contact within tolerance across POIs',
      () {
    final props = _readGlb('environment_props');
    final nodes = props.json['nodes'] as List<dynamic>;
    final meshes = props.json['meshes'] as List<dynamic>;
    final accessors = props.json['accessors'] as List<dynamic>;

    const groundedProps = [
      'BarnWood',
      'BarnFrames',
      'RiftMetal',
      'HayBale',
      'Silo',
      'Fence',
      'Stairs',
      'PlasterWall',
      'RoofRed',
      'RoofBlue',
      'HouseFrames',
      'CityFrames',
      'Bridge',
      'JumpPad',
      'Rock',
      'ShadowDisc',
    ];
    for (final propName in groundedProps) {
      final node = nodes.firstWhere((dynamic n) => n['name'] == propName)
          as Map<String, dynamic>;
      final mesh = meshes[node['mesh'] as int] as Map<String, dynamic>;
      final prim0 =
          (mesh['primitives'] as List<dynamic>)[0] as Map<String, dynamic>;
      final attrs = prim0['attributes'] as Map<String, dynamic>;
      final posIdx = attrs['POSITION'] as int;
      final minList =
          (accessors[posIdx] as Map<String, dynamic>)['min'] as List<dynamic>;
      final minY = (minList[1] as num).toDouble();
      final transY = node.containsKey('translation')
          ? ((node['translation'] as List<dynamic>)[1] as num).toDouble()
          : 0.0;
      expect(minY + transY, closeTo(0.0, 0.04),
          reason: '$propName base pivot must sit at y = 0');
    }

    // Verify world obstacle ground contact & structural support:
    // Every non-built piece must either embed/contact terrain within +5cm across its
    // footprint OR rest on an adjacent/underlying supporting structure (sill, deck, ramp).
    final world = GameWorld();
    final staticPieces = world.obstacles.where((o) => !o.built).toList();
    var directGroundPieces = 0;
    var supportedUpperPieces = 0;
    for (final o in staticPieces) {
      var maxFootprintTerrain = Terrain.height(o.position.x, o.position.z);
      var minFootprintTerrain = maxFootprintTerrain;
      for (final dx in [-o.size.x / 2, 0.0, o.size.x / 2]) {
        for (final dz in [-o.size.z / 2, 0.0, o.size.z / 2]) {
          final corner = Vec3(dx, 0, dz).rotateY(o.yaw) + o.position;
          final th = Terrain.height(corner.x, corner.z);
          if (th > maxFootprintTerrain) maxFootprintTerrain = th;
          if (th < minFootprintTerrain) minFootprintTerrain = th;
        }
      }
      final submergeAnchored =
          maxFootprintTerrain < 0.38 && o.position.y <= 0.38;
      final touchesGround =
          o.position.y <= maxFootprintTerrain + 0.05 || submergeAnchored;
      if (touchesGround) {
        // Tower piers / foundations embed intentionally; verify bounded foundation depth.
        expect(o.position.y, greaterThanOrEqualTo(minFootprintTerrain - 6.0),
            reason: '${o.kind} at ${o.position} buried excessively below terrain');
        directGroundPieces++;
        continue;
      }
      final rO = math.sqrt(o.size.x * o.size.x + o.size.z * o.size.z) * 0.5;
      final hasSupport = staticPieces.any((s) {
        if (identical(s, o)) return false;
        final rS = math.sqrt(s.size.x * s.size.x + s.size.z * s.size.z) * 0.5;
        final dx = o.position.x - s.position.x;
        final dz = o.position.z - s.position.z;
        if (dx * dx + dz * dz > (rO + rS + 0.35) * (rO + rS + 0.35)) {
          return false;
        }
        final sTop = s.position.y + s.size.y;
        return s.position.y < o.position.y + 0.05 && sTop >= o.position.y - 0.25;
      });
      expect(hasSupport, isTrue,
          reason:
              '${o.kind} at ${o.position} floats >5cm above terrain ($maxFootprintTerrain) with no structural support');
      supportedUpperPieces++;
    }
    expect(directGroundPieces, greaterThan(120));
    expect(supportedUpperPieces, greaterThan(20));

    // Verify expected structural piece counts per named POI.
    int countNear(double cx, double cz, double radius) => world.obstacles
        .where((o) =>
            !o.built &&
            (o.position.x - cx) * (o.position.x - cx) +
                    (o.position.z - cz) * (o.position.z - cz) <=
                radius * radius)
        .length;

    expect(countNear(-26, 14, 24), greaterThanOrEqualTo(12),
        reason: 'Vila da Serraria complete buildings');
    expect(countNear(-58, -58, 22), greaterThanOrEqualTo(6),
        reason: 'Celeiro Alto complete barn + hay + fences');
    expect(countNear(0, 22, 20), greaterThanOrEqualTo(8),
        reason: 'Torre da Fenda complete multi-deck tower');
    expect(countNear(52, 52, 24), greaterThanOrEqualTo(8),
        reason: 'Colina do Vigia / outpost structures');
  });

  test(
      'Etapa 3: 14 rig animations, immediate hit/headshot/kill feedback & zero silent damage',
      () {
    final rig = _readGlb('character_rig').json;
    final clipNames = (rig['animations'] as List<dynamic>)
        .map((dynamic a) => (a as Map<String, dynamic>)['name'] as String)
        .toList();
    final creditItem =
        cosmeticCatalog.firstWhere((c) => c.creditPrice > 0 && c.variant >= 1);
    final profile = PlayerProfile()..coins = creditItem.creditPrice;
    addTearDown(profile.dispose);
    expect(profile.buyCosmetic(creditItem), isTrue);
    expect(profile.owns(creditItem), isTrue);
    expect(
        clipNames,
        containsAll([
          'Run',
          'Jump',
          'Glide',
          'Idle',
          'Walk',
          'Aim',
          'Shoot',
          'Reload',
          'Hurt',
          'Death',
          'Crouch',
          'Harvest',
          'Build',
          'Heal',
        ]));

    final game = GameController(aerialDrop: false);
    addTearDown(game.dispose);
    final bot = game.world.bots.first;
    game.world.obstacles.clear();
    game.world.player.position = const Vec3(0, 0, 0);
    game.world.player.yaw = 0;
    game.pitch = 0;
    game.cameraRig.reset();

    // Place bot 22m down the camera sightline (14m ahead of player muzzle).
    final cam = game.camera;
    bot.position = cam.position + cam.forward * 22.0 - const Vec3(0, 1.2, 0);
    bot.velocity = Vec3.zero;
    bot.shotCooldown = 100;
    bot.health = 20;
    bot.shield = 0;
    game.selectSlot(WeaponSlot.sniper);
    game.aiming = true;
    game.firing = true;
    game.update(1 / 60);
    game.firing = false;
    expect(game.hitMarker, greaterThan(0));
    expect(game.killMarker, greaterThan(0));
    expect(bot.alive, isFalse);
    expect(bot.deathTimer, greaterThan(0));

    // Storm damage must trigger screen damage flash (never silent HP loss).
    game.damageFlash = 0;
    game.directionalHit = 0;
    game.world.player.position = const Vec3(450, 0, 450);
    game.update(0.25);
    expect(game.damageFlash, greaterThan(0));
    expect(game.directionalHit, greaterThan(0));
  });

  testWidgets(
      'Etapa 4: camera wall hysteresis, 3 aim modes, crouch/auto-run/doorway & non-overlapping 44pt HUD',
      (tester) async {
    // 1. Camera wall shortening without bouncing.
    final world = GameWorld();
    world.obstacles
      ..clear()
      ..add(const Obstacle(
        position: Vec3(0, 0, -3.2),
        size: Vec3(6, 5, 0.5),
        kind: ObstacleKind.wall,
      ));
    world.player.position = Vec3.zero;
    world.player.yaw = 0;
    final rig = CameraRig();
    for (var i = 0; i < 20; i++) {
      rig.update(world, 0, false, false, 1 / 60);
    }
    final shortened =
        (rig.get(world, 0, false).position - const Vec3(0, 1.8, 0)).length;
    expect(shortened, lessThan(4.2));

    // 2. Assisted target friction slows look delta vs manual mode.
    final manual = GameController(
      aerialDrop: false,
      settings: GameSettings()..aimMode = AimMode.manual,
    );
    final assisted = GameController(
      aerialDrop: false,
      settings: GameSettings()..aimMode = AimMode.assisted,
    );
    addTearDown(manual.dispose);
    addTearDown(assisted.dispose);
    for (final g in [manual, assisted]) {
      g.world.obstacles.clear();
      g.world.player.position = Vec3.zero;
      g.world.player.yaw = 0;
      g.pitch = 0;
      g.cameraRig.reset();
      final c = g.camera;
      g.world.bots.first.position =
          c.position + c.forward * 12 - const Vec3(0, 1.2, 0);
      g.look(const Offset(20, 0));
    }
    expect(assisted.world.player.yaw.abs(),
        lessThan(manual.world.player.yaw.abs()));

    // 3. Crouch, auto-run, build rotate & doorway edit.
    manual.toggleCrouch();
    expect(manual.crouching, isTrue);
    manual.toggleAutoRun();
    expect(manual.autoRun, isTrue);
    manual.toggleMode();
    final rot0 = manual.buildRotationQuarterTurns;
    manual.rotateBuild();
    expect(manual.buildRotationQuarterTurns, isNot(rot0));
    manual.editFacingWall();
    expect(manual.buildDoorway, isTrue);

    // 4. HUD at 560x280 keeps >=44px non-overlapping TouchActions including AGACHAR.
    tester.view.physicalSize = const Size(560, 280);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final hudGame = GameController(
      aerialDrop: false,
      settings: GameSettings()..autoPickup = false,
    );
    addTearDown(hudGame.dispose);
    hudGame.world.loot.add(Loot(
      hudGame.world.player.position + const Vec3(1.0, 0, 0),
      LootKind.weapon,
      rarity: WeaponRarity.rare,
    ));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: GameHud(game: hudGame, onPause: () {}))));
    await tester.pump();
    expect(find.text('COLETAR'), findsOneWidget);

    final actionLabels = [
      'ATIRAR',
      'PULAR',
      'AGACHAR',
      'MIRAR',
      'CONSTRUIR',
      'RECARREGAR',
    ];
    final rects = <Rect>[];
    for (final label in actionLabels) {
      final finder =
          find.byWidgetPredicate((w) => w is TouchAction && w.label == label);
      expect(finder, findsOneWidget, reason: 'Missing $label');
      final rect = tester.getRect(finder);
      expect(rect.width, greaterThanOrEqualTo(43.9));
      expect(rect.height, greaterThanOrEqualTo(43.9));
      for (final prev in rects) {
        expect(rect.overlaps(prev), isFalse,
            reason: '$label overlaps another TouchAction');
      }
      rects.add(rect);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
      'Etapa 5 & 6: power-of-two detail PNGs, 8 GLB textures, presets, thermal & p95/p99 telemetry',
      () {
    for (final tex in const [
      'grass',
      'dirt',
      'fabric',
      'skin',
      'wood',
      'stone',
      'metal',
      'terrain',
    ]) {
      final png = File('assets/textures/$tex.png').readAsBytesSync();
      final bd = ByteData.sublistView(png);
      expect(png.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
      final w = bd.getUint32(16);
      final h = bd.getUint32(20);
      expect(w & (w - 1), 0, reason: '$tex.png width $w must be power-of-two');
      expect(h & (h - 1), 0, reason: '$tex.png height $h must be power-of-two');
      expect(w, greaterThanOrEqualTo(512));
    }
    final manifest =
        jsonDecode(File('assets/game-assets.json').readAsStringSync())
            as Map<String, dynamic>;
    expect(
        manifest.keys.where((k) => k.startsWith('assets/textures/')).length, 8);
    expect(
        manifest.keys.where((k) => k.startsWith('assets/audio/')).length, 15);
    final island = _readGlb('island_world').json;
    expect((island['images'] as List<dynamic>), isNotEmpty);
    expect(
        (island['nodes'] as List<dynamic>)
            .map((dynamic n) => (n as Map<String, dynamic>)['name'] as String),
        containsAll(['VegNear', 'VegFar', 'VegFlowers']));

    final scaler = QualityScaler();
    expect(scaler.presetRenderScale(GraphicsQuality.low), closeTo(0.60, .02));
    expect(
        scaler.presetRenderScale(GraphicsQuality.medium), closeTo(0.80, .02));
    expect(scaler.presetRenderScale(GraphicsQuality.high), closeTo(1.00, .02));

    for (var i = 0; i < 60; i++) {
      scaler.sample(i < 54 ? 14.0 : 28.0);
    }
    expect(scaler.meanMs, greaterThan(13.0));
    expect(scaler.p95Ms, greaterThanOrEqualTo(scaler.meanMs));
    expect(scaler.p99Ms, greaterThanOrEqualTo(scaler.p95Ms));

    scaler.applyThermal(headroom: 0.92, status: 3);
    expect(scaler.thermalPenalty, greaterThanOrEqualTo(1));
    expect(QualityScaler.tierFromBenchmarkMs(13.5, 16.0), 2);
    expect(QualityScaler.tierFromBenchmarkMs(20.0, 24.0), 1);
    expect(QualityScaler.tierFromBenchmarkMs(31.0, 38.0), 0);
  });

  test(
      'Etapa 7: humanized bot LOS/reaction delay/10s memory & spatial/varied 15-cue audio',
      () {
    final game = GameController(aerialDrop: false);
    addTearDown(game.dispose);
    game.world.obstacles.clear();
    game.world.loot.clear();
    for (final b in game.world.bots) {
      b.position = const Vec3(200, 0, 200);
    }

    final bot = game.world.bots.first;
    bot.position = const Vec3(0, 0, 16);
    bot.yaw = math.pi; // Facing toward player at origin.
    bot.targetMemoryRemaining = 0;
    bot.hadLineOfSight = false;
    bot.reactionRemaining = 0;
    bot.shotCooldown = 0;

    // Solid opaque wall blocks LOS between bot (0,0,16) and silent player (0,0,0).
    game.world.obstacles.add(const Obstacle(
      position: Vec3(0, 0, 8),
      size: Vec3(14, 5, 1.0),
      kind: ObstacleKind.wall,
    ));
    game.world.player.position = Vec3.zero;
    game.world.player.velocity = Vec3.zero;
    final shotsBefore = bot.burstShots;
    for (var i = 0; i < 30; i++) {
      game.update(1 / 60);
    }
    expect(bot.targetMemoryRemaining, 0,
        reason: 'Bot must not X-ray detect silent player through solid wall');
    expect(bot.burstShots, shotsBefore);

    // Remove wall: bot spots player via LOS, enforces ~250ms reaction delay before firing.
    game.world.obstacles.clear();
    game.update(1 / 60);
    game.update(1 / 60);
    expect(bot.targetMemoryRemaining, greaterThan(9.0));
    expect(bot.reactionRemaining, greaterThan(0.05),
        reason: 'Bot must wait ~250ms human reaction window before shooting');
    expect(bot.burstShots, shotsBefore);

    // Advance past 250ms reaction window -> bot fires.
    for (var i = 0; i < 40; i++) {
      game.update(1 / 60);
    }
    expect(bot.burstShots, greaterThan(shotsBefore));

    // Hide behind wall for > 10.5s -> bot target memory expires.
    game.world.obstacles.add(const Obstacle(
      position: Vec3(0, 0, 8),
      size: Vec3(40, 8, 1.5),
      kind: ObstacleKind.wall,
    ));
    for (var i = 0; i < 660; i++) {
      game.update(1 / 60);
    }
    expect(bot.targetMemoryRemaining, 0);

    // Verify AudioManager spatialization + pitch variations + all 15 WAV files.
    final audio = AudioManager();
    final pitches = {
      audio.nextVariation(1.0),
      audio.nextVariation(1.0),
      audio.nextVariation(1.0),
    };
    expect(pitches.length, 3);
    final rightEar = audio.spatialize(
      listener: Vec3.zero,
      listenerYaw: 0,
      source: const Vec3(-10, 0, 0),
    );
    expect(rightEar.right, greaterThan(rightEar.left));
    final farAway = audio.spatialize(
      listener: Vec3.zero,
      listenerYaw: 0,
      source: const Vec3(120, 0, 0),
    );
    expect(farAway.gain, 0.0);
    for (final s in GameSound.values) {
      expect(File('assets/audio/${s.name}.wav').existsSync(), isTrue,
          reason: 'Missing audio asset ${s.name}.wav');
    }
  });
}
