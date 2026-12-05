import 'camera.dart';
import 'math3d.dart';
import 'mesh.dart';

/// Terrain is an absolute base, NEVER a member of the entity depth sort.
/// Each object stays together, so a huge far terrain polygon cannot erase feet.
class SceneEntity {
  const SceneEntity(this.anchor, this.faces);
  final Vec3 anchor;
  final List<Face3> faces;
}

class RenderLayers {
  final List<Face3> ground = [];
  final List<SceneEntity> entities = [];

  Iterable<List<Face3>> paintPasses(GameCamera camera) sync* {
    yield ground;
    for (final entity in farToNear(camera)) {
      yield entity.faces;
    }
  }

  List<SceneEntity> farToNear(GameCamera camera) => [...entities]..sort(
      (a, b) => camera.toView(b.anchor).z.compareTo(camera.toView(a.anchor).z));
}
