import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sabor_royale/game/fsm/actor_hfsm.dart';
import 'package:sabor_royale/game/controllers/game_controller.dart';
import 'package:sabor_royale/game/engine/spatial_index.dart';
import 'package:sabor_royale/game/engine/math3d.dart';
import 'package:sabor_royale/game/engine/terrain.dart';
import 'package:sabor_royale/game/entities/entities.dart';

Map<String, dynamic> glb(String name) {
  final b = File('assets/models/$name.glb').readAsBytesSync();
  final length = b[12] | b[13] << 8 | b[14] << 16 | b[15] << 24;
  return jsonDecode(utf8.decode(b.sublist(20, 20 + length)))
      as Map<String, dynamic>;
}

void main() {
  test('hierarchy exits and enters only the least-common-ancestor path', () {
    final exited = <Motion>[], entered = <Motion>[];
    final region = HfsmRegion(Motion.values,
        const [-1, 0, 1, 1, 3, 2, 2, 3, 4, 4, 4, 2, 2, 3, 0], Motion.walk,
        onExit: exited.add, onEnter: entered.add);
    region.enter(Motion.run);
    expect(exited, [Motion.walk]);
    expect(entered, [Motion.run]);
    expect(region.isIn(Motion.moving), isTrue);
    expect(region.isIn(Motion.grounded), isTrue);
    region.enter(Motion.gliding);
    expect(exited, [Motion.walk, Motion.run, Motion.moving, Motion.grounded]);
    expect(entered, [Motion.run, Motion.airborne, Motion.gliding]);
    expect(region.isIn(Motion.alive), isTrue);
    expect(region.isIn(Motion.grounded), isFalse);
  });
  test(
      'orthogonal combat survives jumps, healing and harvesting drive independent actions',
      () {
    final h = ActorHfsm();
    h.step(
        alive: true,
        grounded: false,
        speed: 8,
        verticalSpeed: 4,
        reloading: true,
        dt: 1 / 60);
    expect(h.motion.state, Motion.jump);
    expect(h.action.state, Action.reloading);
    h.step(
        alive: true,
        grounded: true,
        speed: 0,
        verticalSpeed: 0,
        healing: true,
        dt: 1 / 60);
    expect(h.motion.state, Motion.landing);
    expect(h.action.state, Action.healing);
    for (var i = 0; i < 12; i++) {
      h.step(
          alive: true,
          grounded: true,
          speed: 0,
          verticalSpeed: 0,
          harvesting: true,
          dt: 1 / 60);
    }
    expect(h.motion.state, Motion.idle);
    expect(h.action.state, Action.harvesting);
    h.step(
        alive: false, grounded: true, speed: 0, verticalSpeed: 0, dt: 1 / 60);
    h.step(
        alive: true,
        grounded: true,
        speed: 8,
        verticalSpeed: 0,
        firing: true,
        dt: 1 / 60);
    expect(h.motion.state, Motion.eliminated);
    expect(h.action.state, Action.disabled);
  });
  test(
      'all motion and action leaves are reachable without flattening parent states',
      () {
    final h = ActorHfsm();
    for (final speed in [0.0, 2.0, 7.0, 11.0]) {
      h.step(
          alive: true, grounded: true, speed: speed, verticalSpeed: 0, dt: .2);
      expect(h.motion.isIn(Motion.grounded), isTrue);
    }
    expect(h.motion.state, Motion.sprint);
    h.step(
        alive: true,
        grounded: false,
        speed: 0,
        verticalSpeed: -18,
        gliding: true,
        skydiving: true,
        dt: .1);
    expect(h.motion.state, Motion.skydiving);
    h.step(
        alive: true,
        grounded: false,
        speed: 0,
        verticalSpeed: -4.8,
        gliding: true,
        dt: .1);
    expect(h.motion.state, Motion.gliding);
    h.step(alive: true, grounded: false, speed: 0, verticalSpeed: -6, dt: .1);
    expect(h.motion.state, Motion.fall);
    final transitions = h.motion.transitions;
    h.step(
        alive: true,
        grounded: true,
        speed: 0,
        verticalSpeed: 0,
        dt: double.nan);
    expect(h.motion.transitions, transitions);
  });
  test(
      'all seven production bots spawn airborne and pass through glide and landing',
      () {
    final game = GameController();
    addTearDown(game.dispose);
    final glided = List<bool>.filled(7, false),
        landed = List<bool>.filled(7, false);
    final colors = <int>{};
    game.world.player.health = 100000;
    for (final bot in game.world.bots) {
      expect(bot.skydiving, isTrue);
      expect(bot.grounded, isFalse);
      expect(bot.position.y - Terrain.height(bot.position.x, bot.position.z),
          greaterThan(30));
      expect(bot.brain.hfsm.tactical.state, Tactic.airDrop);
      expect(bot.dropTarget, isNotNull);
      colors.add(bot.outfit);
      bot.shotCooldown = 100;
      bot.health = 100000;
    }
    expect(colors.length, 7);
    for (var frame = 0; frame < 720; frame++) {
      game.update(1 / 60);
      for (final bot in game.world.bots) {
        if (bot.fsm.hfsm.motion.state == Motion.gliding) glided[bot.id] = true;
        if (bot.fsm.hfsm.motion.state == Motion.landing) landed[bot.id] = true;
      }
    }
    expect(glided.every((v) => v), isTrue);
    expect(landed.every((v) => v), isTrue);
    expect(game.world.bots.every((b) => !b.gliding && b.grounded), isTrue);
  });
  test(
      'spatial hash reuses storage and invalidates after same-length replacement',
      () {
    final obstacles = ObstacleList();
    for (var i = 0; i < 500; i++) {
      obstacles.add(Obstacle(
          position: Vec3((i % 25) * 10.0 - 120, 0, (i ~/ 25) * 10.0 - 100),
          size: const Vec3(2, 3, 2),
          kind: ObstacleKind.wall));
    }
    final spatial = SpatialIndex();
    for (var i = 0; i < 1000; i++) {
      expect(spatial.query(obstacles, 0, 0), lessThan(10));
    }
    expect(spatial.rebuilds, 1);
    obstacles[0] = const Obstacle(
        position: Vec3.zero, size: Vec3(2, 3, 2), kind: ObstacleKind.wall);
    final count = spatial.query(obstacles, 0, 0);
    expect(spatial.rebuilds, 2);
    expect(
        List.generate(count, (i) => spatial[i]).contains(obstacles[0]), isTrue);
    obstacles.removeAt(0);
    obstacles.add(const Obstacle(
        position: Vec3(1, 0, 1), size: Vec3(2, 3, 2), kind: ObstacleKind.rock));
    spatial.query(obstacles, 0, 0);
    expect(spatial.rebuilds, 3);
  });
  test(
      'GLBs contain actual clothing, city frames, lattice and metal weapon parts',
      () {
    final character = glb('character_rig');
    final nodes =
        (character['nodes'] as List<dynamic>).map((dynamic n) => n['name']);
    expect(
        nodes,
        containsAll([
          'vest',
          'shirt_collar',
          'tactical_webbing',
          'vest_pouches',
          'pack_pockets',
          'helmet',
          'visor_mesh',
          'left_kneepad',
          'right_kneepad'
        ]));
    final materials =
        (character['materials'] as List<dynamic>).map((dynamic n) => n['name']);
    expect(materials,
        containsAll(['cargo_fabric', 'reinforced_gloves', 'undershirt']));
    final props = glb('environment_props');
    expect((props['nodes'] as List<dynamic>).map((dynamic n) => n['name']),
        containsAll(['CityFrames', 'RiftBraces']));
    final weapons = glb('weapons_and_builds');
    expect(
        (weapons['nodes'] as List<dynamic>).map((dynamic n) => n['name']),
        containsAll([
          'Rifle_steel_detail',
          'Shotgun_steel_detail',
          'Sniper_steel_detail'
        ]));
  });
}
