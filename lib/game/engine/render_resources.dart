import 'dart:ui' as ui;
import 'dart:typed_data';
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
  storm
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
      for (final material in SurfaceMaterial.values.take(7)) {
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
      final values = [size.width, size.height, time, camera.yaw, camera.pitch];
      for (var i = 0; i < values.length; i++) {
        sky.setFloat(i, values[i]);
      }
    }
    for (final name in ['water', 'storm']) {
      final shader = effects[name];
      if (shader == null) continue;
      final values = [
        size.width,
        size.height,
        time,
        camera.position.x,
        camera.position.y,
        camera.position.z,
        camera.yaw,
        camera.pitch,
        camera.focalScale,
        if (name == 'storm') radius
      ];
      for (var i = 0; i < values.length; i++) {
        shader.setFloat(i, values[i]);
      }
    }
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
