import '../engine/math3d.dart';
import '../engine/mesh.dart';

/// Hierarchical rigid skinning: each mesh belongs to a pivot/bone; child
/// vertices inherit parent transforms. No independently floating limb boxes.
class RigNode {
  RigNode(
      {this.offset = Vec3.zero,
      this.rotation = Vec3.zero,
      List<Face3>? mesh,
      List<RigNode>? children})
      : mesh = mesh ?? [],
        children = children ?? [];
  final Vec3 offset, rotation;
  final List<Face3> mesh;
  final List<RigNode> children;
  Vec3 _rotate(Vec3 p) =>
      p.rotateX(rotation.x).rotateZ(rotation.z).rotateY(rotation.y);
  late final Vec3 _x = _rotate(const Vec3(1, 0, 0)),
      _y = _rotate(const Vec3(0, 1, 0)),
      _z = _rotate(const Vec3(0, 0, 1));
  Vec3 transform(Vec3 p) => Vec3(
      offset.x + p.x * _x.x + p.y * _y.x + p.z * _z.x,
      offset.y + p.x * _x.y + p.y * _y.y + p.z * _z.y,
      offset.z + p.x * _x.z + p.y * _y.z + p.z * _z.z);

  List<Face3> bake() {
    final faces = <Face3>[
      ...mesh,
      for (final child in children) ...child.bake()
    ];
    return faces
        .map((f) => Face3(
            f.vertices.map(transform).toList(growable: false), f.color,
            uv: f.textureUV, material: f.material))
        .toList(growable: false);
  }
}
