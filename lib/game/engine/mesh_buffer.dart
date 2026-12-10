import 'dart:math' as math;
import 'dart:typed_data';
import 'mesh.dart';

/// Unindexed triangles in fixed-capacity SoA storage. Built once or rewritten
/// numerically, never expanded in the projection loop.
class MeshBuffer {
  MeshBuffer(this.capacity)
      : xyz = Float32List(capacity * 9),
        uv = Float32List(capacity * 6),
        colors = Uint32List(capacity * 3),
        normals = Float32List(capacity * 3),
        materials = Uint8List(capacity),
        twoSided = Uint8List(capacity);
  final int capacity;
  int count = 0;
  final Float32List xyz, uv, normals;
  final Uint32List colors;
  final Uint8List materials, twoSided;
  double cx = 0, cy = 0, cz = 0, radius = 1;
  static MeshBuffer compile(List<Face3> faces, {bool doubleSided = false}) {
    var size = 0;
    for (var i = 0; i < faces.length; i++) {
      size += faces[i].vertices.length - 2;
    }
    final out = MeshBuffer(size);
    var minX = double.infinity,
        minY = double.infinity,
        minZ = double.infinity,
        maxX = -double.infinity,
        maxY = -double.infinity,
        maxZ = -double.infinity;
    for (var i = 0; i < faces.length; i++) {
      final face = faces[i], coords = face.textureUV;
      for (var j = 1; j < face.vertices.length - 1; j++) {
        final t = out.count++;
        out.materials[t] = face.material.index;
        out.twoSided[t] = doubleSided ? 1 : 0;
        for (var k = 0; k < 3; k++) {
          final index = k == 0
              ? 0
              : k == 1
                  ? j
                  : j + 1;
          final p = face.vertices[index];
          final a = t * 9 + k * 3, b = t * 6 + k * 2;
          out.xyz[a] = p.x;
          out.xyz[a + 1] = p.y;
          out.xyz[a + 2] = p.z;
          out.uv[b] = coords[index].dx * 128;
          out.uv[b + 1] = coords[index].dy * 128;
          minX = math.min(minX, p.x);
          maxX = math.max(maxX, p.x);
          minY = math.min(minY, p.y);
          maxY = math.max(maxY, p.y);
          minZ = math.min(minZ, p.z);
          maxZ = math.max(maxZ, p.z);
        }
        out.computeNormal(t);
        final n = t * 3;
        if (out.normals[n] == 0 &&
            out.normals[n + 1] == 0 &&
            out.normals[n + 2] == 0) {
          out.count--;
          continue;
        }
        // Mesh winding uses inward normals; negate for sun/sky illumination.
        final light = .69 +
            math.max(
                    0,
                    -out.normals[n] * -.4 -
                        out.normals[n + 1] * .85 -
                        out.normals[n + 2] * -.3) *
                .27;
        for (var k = 0; k < 3; k++) {
          final y = out.xyz[t * 9 + k * 3 + 1];
          final ao = .87 + .13 * ((y - minY) / 2).clamp(0.0, 1.0);
          out.colors[t * 3 + k] = tint(
              ((face.color.a * 255).round() << 24) |
                  ((face.color.r * 255).round() << 16) |
                  ((face.color.g * 255).round() << 8) |
                  (face.color.b * 255).round(),
              light * ao);
        }
      }
    }
    out.cx = (minX + maxX) / 2;
    out.cy = (minY + maxY) / 2;
    out.cz = (minZ + maxZ) / 2;
    out.radius = math.sqrt(math.pow(maxX - minX, 2) +
            math.pow(maxY - minY, 2) +
            math.pow(maxZ - minZ, 2)) /
        2;
    return out;
  }

  static int tint(int color, double light) =>
      (color & 0xff000000) |
      ((((color >> 16) & 255) * light).round().clamp(0, 255) << 16) |
      ((((color >> 8) & 255) * light).round().clamp(0, 255) << 8) |
      (((color & 255) * light).round().clamp(0, 255));
  void computeNormal(int t) {
    final a = t * 9;
    final ax = xyz[a + 3] - xyz[a],
        ay = xyz[a + 4] - xyz[a + 1],
        az = xyz[a + 5] - xyz[a + 2];
    final bx = xyz[a + 6] - xyz[a],
        by = xyz[a + 7] - xyz[a + 1],
        bz = xyz[a + 8] - xyz[a + 2];
    final nx = ay * bz - az * by,
        ny = az * bx - ax * bz,
        nz = ax * by - ay * bx;
    final length = math.sqrt(nx * nx + ny * ny + nz * nz);
    final i = t * 3;
    normals[i] = length > 1e-8 ? nx / length : 0;
    normals[i + 1] = length > 1e-8 ? ny / length : 0;
    normals[i + 2] = length > 1e-8 ? nz / length : 0;
  }
}
