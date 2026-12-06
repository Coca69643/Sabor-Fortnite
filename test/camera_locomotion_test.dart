import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:sabor_royale/game/controllers/game_controller.dart';
import 'package:sabor_royale/game/engine/mesh.dart';
import 'package:sabor_royale/game/engine/math3d.dart';

void main() {
  late GameController game;
  setUp(() {
    game = GameController(aerialDrop: false);
    game.world.obstacles.clear();
    game.world.loot.clear();
    for (final bot in game.world.bots) {
      bot.position = Vec3(65.0 + bot.id, 0, 65);
    }
  });
  tearDown(() => game.dispose());
  test(
      'entire body stays in lower-left third, outside center reticle and inventory',
      () {
    for (final ads in [false, true]) {
      game.aiming = ads;
      game.cameraRig.reset();
      for (final aspect in [16 / 9, 844 / 390, 2.0]) {
        final camera = game.camera;
        final center = camera.toView(game.world.player.position);
        final x = .5 + center.x * camera.focalScale / center.z / aspect;
        expect(x, inInclusiveRange(.25, .38));
        for (final vertex
            in Meshes.actor(game.world.player).expand((f) => f.vertices)) {
          final p = camera.toView(vertex);
          final sx = .5 + p.x * camera.focalScale / p.z / aspect;
          final sy = .5 - p.y * camera.focalScale / p.z;
          expect(sx, inInclusiveRange(.10, .47));
          expect(sy, inInclusiveRange(.25, .84));
        }
      }
    }
  });
  test('strafe smoothly turns legs while torso and camera keep their aim', () {
    game.movement = const Offset(1, 0);
    game.update(1 / 60);
    expect(game.world.player.legsYaw, greaterThan(0));
    expect(game.world.player.legsYaw, lessThan(.4));
    for (var i = 0; i < 60; i++) {
      game.update(1 / 60);
    }
    expect(game.world.player.yaw, 0);
    expect(game.camera.yaw, closeTo(0, .01));
    expect(game.world.player.legsYaw, closeTo(math.pi / 2, .01));
  });
  test('looking while idle does not hard-snap feet to the camera', () {
    game.world.player.legsYaw = 0;
    game.look(const Offset(100, 0));
    expect(game.world.player.yaw, closeTo(.5, .001));
    expect(game.world.player.legsYaw, 0);
    game.update(1 / 60);
    expect(game.world.player.legsYaw, greaterThan(0));
    expect(game.world.player.legsYaw, lessThan(.1));
  });
}
