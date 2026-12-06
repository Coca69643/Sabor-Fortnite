import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'camera.dart';

enum SurfaceMaterial {
  grass,
  dirt,
  wood,
  stone,
  metal,
  fabric,
  skin,
  water,
  storm,
  terrain
}

/// Shared, asynchronously warmed GPU resources; no asset IO inside paint().
class RenderResources extends ChangeNotifier {
  final Map<SurfaceMaterial, ui.Image> images = {};
  final Map<SurfaceMaterial, ui.ImageShader> textures = {};
  final Map<String, ui.FragmentShader> effects = {};
  bool ready = false, _disposed = false;
  Object? failure;

  Future<void> load() async {
    try {
      for (var i = 0; i < 8; i++) {
        final material =
            i == 7 ? SurfaceMaterial.terrain : SurfaceMaterial.values[i];
        final bytes =
            await rootBundle.load('assets/textures/${material.name}.png');
        final codec = await ui.instantiateImageCodec(
            bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes));
        final frame = await codec.getNextFrame();
        codec.dispose();
        if (_disposed) {
          frame.image.dispose();
          return;
        }
        images[material] = frame.image;
        textures[material] = ui.ImageShader(
            frame.image,
            ui.TileMode.repeated,
            ui.TileMode.repeated,
            Float64List.fromList(
                [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]));
      }
      for (final name in ['sky', 'water', 'storm']) {
        final program =
            await ui.FragmentProgram.fromAsset('shaders/$name.frag');
        if (_disposed) return;
        effects[name] = program.fragmentShader();
      }
      ready = true;
    } catch (error) {
      failure = error;
      // Typed/colored drawVertices remains playable if a driver cannot load a
      // runtime effect. The error is observable for tests/diagnostics, not hidden.
      debugPrint('TIMBERFALL GPU resource fallback: $error');
    }
    if (!_disposed) notifyListeners();
  }

  void prepare(ui.Size size, double time, GameCamera camera, double radius) {
    final sky = effects['sky'];
    if (sky != null) {
      sky.setFloat(0, size.width);
      sky.setFloat(1, size.height);
      sky.setFloat(2, time);
      sky.setFloat(3, camera.yaw);
      sky.setFloat(4, camera.pitch);
    }
    _surface(effects['water'], size, time, camera, radius, false);
    _surface(effects['storm'], size, time, camera, radius, true);
  }

  void _surface(ui.FragmentShader? shader, ui.Size size, double time,
      GameCamera camera, double radius, bool storm) {
    if (shader == null) return;
    shader.setFloat(0, size.width);
    shader.setFloat(1, size.height);
    shader.setFloat(2, time);
    shader.setFloat(3, camera.position.x);
    shader.setFloat(4, camera.position.y);
    shader.setFloat(5, camera.position.z);
    shader.setFloat(6, camera.yaw);
    shader.setFloat(7, camera.pitch);
    shader.setFloat(8, camera.focalScale);
    if (storm) shader.setFloat(9, radius);
  }

  ui.Shader? shader(SurfaceMaterial material) => switch (material) {
        SurfaceMaterial.water => effects['water'],
        SurfaceMaterial.storm => effects['storm'],
        _ => textures[material]
      };
  @override
  void dispose() {
    _disposed = true;
    for (final shader in effects.values) {
      shader.dispose();
    }
    for (final shader in textures.values) {
      shader.dispose();
    }
    for (final image in images.values) {
      image.dispose();
    }
    effects.clear();
    textures.clear();
    images.clear();
    super.dispose();
  }
}
