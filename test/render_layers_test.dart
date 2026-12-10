import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:sabor_royale/game/controllers/game_controller.dart';
import 'package:sabor_royale/game/engine/camera.dart';
import 'package:sabor_royale/game/engine/math3d.dart';
import 'package:sabor_royale/game/engine/mesh.dart';
import 'package:sabor_royale/game/engine/render_layers.dart';
import 'package:sabor_royale/game/engine/renderer.dart';
import 'package:sabor_royale/game/engine/world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('ground is always first even if a terrain face is nearest to camera',
      () {
    final layers = RenderLayers();
    final ground = Face3(
        const [Vec3(-10, 0, .1), Vec3(10, 0, .1), Vec3(0, 0, 90)],
        const ui.Color(0xFF00FF00));
    final near = Meshes.box(
        const Vec3(0, 0, 3), const Vec3(1, 2, 1), const ui.Color(0xFFFF0000));
    final far = Meshes.box(
        const Vec3(0, 0, 30), const Vec3(1, 2, 1), const ui.Color(0xFF0000FF));
    layers.ground.add(ground);
    layers.entities.addAll([
      SceneEntity(const Vec3(0, 0, 3), near),
      SceneEntity(const Vec3(0, 0, 30), far)
    ]);
    final passes = layers.paintPasses(GameCamera(Vec3.zero, 0, 0)).toList();
    expect(passes.first, same(layers.ground));
    expect(passes[1], same(far));
    expect(passes[2], same(near));
    expect(layers.entities.length, 2);
  });
  test(
      'collision heights match the rendered triangle plane at arbitrary points',
      () {
    final random = math.Random(813);
    for (var i = 0; i < 300; i++) {
      final x = random.nextDouble() * 150 - 75,
          z = random.nextDouble() * 150 - 75;
      const s = GameWorld.terrainCell;
      final x0 = (x / s).floor() * s, z0 = (z / s).floor() * s;
      final u = (x - x0) / s, v = (z - z0) / s;
      final vertices = u + v <= 1
          ? [
              Vec3(x0, GameWorld.terrainHeight(x0, z0), z0),
              Vec3(x0 + s, GameWorld.terrainHeight(x0 + s, z0), z0),
              Vec3(x0, GameWorld.terrainHeight(x0, z0 + s), z0 + s)
            ]
          : [
              Vec3(x0 + s, GameWorld.terrainHeight(x0 + s, z0 + s), z0 + s),
              Vec3(x0, GameWorld.terrainHeight(x0, z0 + s), z0 + s),
              Vec3(x0 + s, GameWorld.terrainHeight(x0 + s, z0), z0)
            ];
      final normal =
          (vertices[1] - vertices[0]).cross(vertices[2] - vertices[0]);
      final height = vertices[0].y -
          (normal.x * (x - vertices[0].x) + normal.z * (z - vertices[0].z)) /
              normal.y;
      expect(GameWorld.terrainHeight(x, z), closeTo(height, 1e-9));
    }
  });
  test('grounded mesh lowest vertex rests exactly on its physical base', () {
    final game = GameController(aerialDrop: false);
    addTearDown(game.dispose);
    for (final p in [
      const Vec3(0, 0, -5),
      Vec3(47, GameWorld.terrainHeight(47, 39), 39)
    ]) {
      game.world.player.position = p;
      game.world.player.pose.crouch = .3;
      final faces = Meshes.actor(game.world.player);
      final minY =
          faces.expand((f) => f.vertices).map((v) => v.y).reduce(math.min);
      expect(minY, closeTo(p.y, 1e-9));
    }
  });
  testWidgets(
      'pixel regression: ground never paints over either calf on flat ground or hills',
      (tester) async {
    await tester.runAsync(() async {
      for (final position in [
        const Vec3(0, 0, -5),
        Vec3(47, GameWorld.terrainHeight(47, 39), 39)
      ]) {
        final game = GameController(aerialDrop: false);
        game.world.obstacles.clear();
        game.world.loot.clear();
        for (final bot in game.world.bots) {
          bot.health = 0;
          bot.dissolve = 1;
        }
        game.world.player.position = position;
        const size = ui.Size(844, 390);
        Future<ui.Image> draw() async {
          final recorder = ui.PictureRecorder();
          WorldRenderer(game).paint(ui.Canvas(recorder), size);
          final picture = recorder.endRecording();
          final image =
              await picture.toImage(size.width.toInt(), size.height.toInt());
          picture.dispose();
          return image;
        }

        final visible = await draw();
        final bytes =
            await visible.toByteData(format: ui.ImageByteFormat.rawRgba);
        game.world.player.health = 0;
        game.world.player.dissolve = 1;
        final hidden = await draw();
        final baseline =
            await hidden.toByteData(format: ui.ImageByteFormat.rawRgba);
        for (final side in [-.23, .23]) {
          final view = game.camera.toView(position + Vec3(side, .3, 0));
          final x = (size.width / 2 +
                  view.x * size.height * game.camera.focalScale / view.z)
              .round();
          final y = (size.height / 2 -
                  view.y * size.height * game.camera.focalScale / view.z)
              .round();
          final index = (y * size.width.toInt() + x) * 4;
          expect(bytes!.getUint32(index), isNot(baseline!.getUint32(index)),
              reason:
                  'Calf must be visible, not repainted by terrain at $position side $side');
        }
        visible.dispose();
        hidden.dispose();
        game.dispose();
      }
    });
  });
}
