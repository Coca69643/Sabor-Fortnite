import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:sabor_royale/game/controllers/game_controller.dart';
import 'package:sabor_royale/game/engine/math3d.dart';
import 'package:sabor_royale/game/engine/mesh.dart';
import 'package:sabor_royale/game/engine/render_resources.dart';
import 'package:sabor_royale/game/engine/renderer.dart';
import 'package:sabor_royale/game/entities/entities.dart';
import 'package:sabor_royale/game/animation/rig.dart';
import 'package:sabor_royale/game/fsm/bot_fsm.dart';

void tick(GameController game, double seconds) {
  for (var i = 0; i < (seconds * 60).ceil(); i++) {
    game.update(1 / 60);
  }
}

GameController arena({bool drop = false}) {
  final game = GameController(aerialDrop: drop);
  game.world.obstacles.clear();
  game.world.loot.clear();
  for (final bot in game.world.bots) {
    bot.position = Vec3(65.0 + bot.id, 0, 65);
    bot.shotCooldown = 100;
  }
  addTearDown(game.dispose);
  return game;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('normal match starts in steerable glider and lands without fall damage',
      () {
    final game = arena(drop: true), player = GameController();
    addTearDown(player.dispose);
    expect(player.world.player.gliding, isTrue);
    final p = game.world.player;
    final start = p.position;
    game.movement = const ui.Offset(0, -1);
    tick(game, 1);
    expect(p.position.z - start.z, inInclusiveRange(11.0, 14.0));
    expect(p.position.y, lessThan(start.y));
    game.movement = ui.Offset.zero;
    tick(game, 9);
    expect(p.gliding, isFalse);
    expect(p.grounded, isTrue);
    expect(p.health, 100);
    expect(p.position.y,
        closeTo(game.world.floorAt(p.position, p.position.y), .001));
  });
  test('shotgun inserts one shell at a time and firing interrupts reload', () {
    final game = arena();
    game.selectSlot(WeaponSlot.shotgun);
    game.magazine = 2;
    game.reserve = 4;
    game.reload();
    tick(game, .64);
    expect(game.magazine, 3);
    expect(game.reserve, 3);
    expect(game.reloadRemaining, greaterThan(0));
    game.firing = true;
    game.update(1 / 60);
    expect(game.magazine, 2);
    expect(game.reloadRemaining, 0);
    expect(game.projectiles.length, 6);
  });
  test('kit requires 2.5 seconds; movement cancels without spending inventory',
      () {
    final game = arena(), p = arena();
    game.world.player.health = 40;
    game.world.player.shield = 0;
    game.selectSlot(WeaponSlot.heal);
    tick(game, 2);
    expect(game.world.player.health, 40);
    expect(game.medkits, 2);
    expect(game.healProgress, greaterThan(.7));
    tick(game, .55);
    expect(game.world.player.health, 80);
    expect(game.world.player.shield, 25);
    expect(game.medkits, 1);
    p.world.player.health = 40;
    p.selectSlot(WeaponSlot.heal);
    tick(p, 1);
    p.movement = const ui.Offset(1, 0);
    p.update(1 / 60);
    expect(p.healRemaining, 0);
    expect(p.medkits, 2);
    expect(p.world.player.health, 40);
  });
  test('rifle bloom grows during sustained fire and recovers', () {
    final game = arena();
    game.firing = true;
    tick(game, .9);
    expect(game.magazine, lessThan(27));
    expect(game.bloom, greaterThan(.005));
    game.firing = false;
    tick(game, 2);
    expect(game.bloom, 0);
  });
  test('grid snaps position and orientation; built ramp changes actual Y', () {
    final game = arena();
    game.world.player.yaw = .21;
    game.toggleMode();
    game.selectBuild(BuildKind.ramp);
    final ramp = game.buildPreview;
    expect(ramp.position.x % 4, 0);
    expect(ramp.position.z % 4, 0);
    expect(ramp.yaw, 0);
    game.build();
    expect(game.world.obstacles.single.kind, ObstacleKind.ramp);
    game.world.player.position = ramp.position + const Vec3(0, 0, -2.55);
    game.world.player.yaw = 0;
    game.movement = const ui.Offset(0, -1);
    tick(game, .65);
    expect(game.world.player.position.y, greaterThan(2.3));
  });
  test('finite HP shared by bullets/extractor and material changes resilience',
      () {
    final game = arena();
    final wood = Obstacle(
        position: Vec3.zero,
        size: const Vec3(4, 3, .4),
        kind: ObstacleKind.wall,
        built: true);
    final metal = Obstacle(
        position: const Vec3(6, 0, 0),
        size: const Vec3(4, 3, .4),
        kind: ObstacleKind.wall,
        built: true,
        metal: true);
    game.world.obstacles.addAll([wood, metal]);
    game.damageStructure(wood, 35);
    expect(game.structureHealth(wood), 175);
    expect(game.structureShake(wood), greaterThan(0));
    game.damageStructure(wood, 175);
    expect(game.world.obstacles, isNot(contains(wood)));
    expect(game.structureHealth(metal), greaterThan(210));
  });
  test('six simultaneous cone pellets have distinct swept trajectories', () {
    final game = arena();
    game.selectSlot(WeaponSlot.shotgun);
    game.firing = true;
    game.update(1 / 60);
    game.firing = false;
    expect(game.projectiles.length, 6);
    expect(
        game.projectiles.first.direction.dot(game.projectiles.last.direction),
        lessThan(.999));
    final p = game.projectiles.first.position;
    final start = Vec3(p.x, p.y, p.z);
    game.update(1 / 60);
    expect(game.projectiles.first.position.distanceTo(start),
        closeTo(320 / 60, .001));
  });
  test('rig preserves UVs/materials through parent bone rotations', () {
    final face = Face3(const [
      Vec3(0, 0, 0),
      Vec3(1, 0, 0),
      Vec3(1, 1, 0)
    ], const ui.Color(0xFFFFFFFF), material: SurfaceMaterial.wood);
    final baked = RigNode(rotation: const Vec3(0, math.pi / 2, 0), mesh: [face])
        .bake()
        .single;
    expect(baked.textureUV, face.textureUV);
    expect(baked.material, SurfaceMaterial.wood);
    final actor = Actor(Vec3.zero)..gliding = true;
    final mesh = Meshes.actor(actor);
    expect(mesh.expand((f) => f.vertices).map((v) => v.y).reduce(math.max),
        greaterThan(3.5));
    expect(mesh.every((f) => f.textureUV.length == f.vertices.length), isTrue);
  });
  test('storm evacuation outranks chest seeking and combat in tactical FSM',
      () {
    final fsm = BotFsm();
    fsm.update(
        const BotSignals(
            health: 100,
            distance: 15,
            visible: true,
            stormThreat: true,
            atChest: true),
        .1);
    expect(fsm.state, BotState.evadeStorm);
    fsm.update(
        const BotSignals(
            health: 100, distance: 50, visible: false, lootAvailable: true),
        .1);
    expect(fsm.state, BotState.seekLoot);
    fsm.update(
        const BotSignals(
            health: 100, distance: 50, visible: false, atChest: true),
        .1);
    expect(fsm.state, BotState.openChest);
  });
  testWidgets(
      'all eight bundled PNGs and three compiled GLSL effects load and render',
      (tester) async {
    await tester.runAsync(() async {
      final resources = RenderResources();
      await resources.load();
      expect(resources.failure, isNull);
      expect(resources.ready, isTrue);
      expect(resources.images.length, 8);
      expect(resources.effects.length, 3);
      final game = GameController(aerialDrop: false);
      final recorder = ui.PictureRecorder();
      WorldRenderer(game, resources: resources)
          .paint(ui.Canvas(recorder), const ui.Size(844, 390));
      final picture = recorder.endRecording();
      final image = await picture.toImage(844, 390);
      expect(await image.toByteData(), isNotNull);
      image.dispose();
      picture.dispose();
      game.dispose();
      resources.dispose();
    });
  });
}
