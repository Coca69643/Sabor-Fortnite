import 'dart:math' as math;
import 'mesh_buffer.dart';
import 'render_resources.dart';
import 'terrain.dart';

class TerrainChunk {
  TerrainChunk(this.x, this.z)
      : levels = List<MeshBuffer>.generate(
            3, (lod) => _mesh(x, z, Terrain.cell * (1 << lod)),
            growable: false);
  final double x, z;
  final List<MeshBuffer> levels;
  double get centerX => x + 24;
  double get centerZ => z + 24;
  static MeshBuffer _mesh(double x, double z, double step) {
    final cells = (48 / step).round();
    final mesh = MeshBuffer(cells * cells * 2 + cells * 8);
    void triangle(
        double ax, double az, double bx, double bz, double cx, double cz,
        {double dropA = 0, double dropB = 0, double dropC = 0}) {
      final t = mesh.count++;
      for (var k = 0; k < 3; k++) {
        final xx = k == 0
                ? ax
                : k == 1
                    ? bx
                    : cx,
            zz = k == 0
                ? az
                : k == 1
                    ? bz
                    : cz;
        final drop = k == 0
            ? dropA
            : k == 1
                ? dropB
                : dropC;
        final a = t * 9 + k * 3, b = t * 6 + k * 2;
        mesh.xyz[a] = xx;
        mesh.xyz[a + 1] = Terrain.height(xx, zz) - drop;
        mesh.xyz[a + 2] = zz;
        mesh.uv[b] = (xx + 192) / 384 * 1024;
        mesh.uv[b + 1] = (zz + 192) / 384 * 1024;
      }
      mesh.materials[t] = SurfaceMaterial.terrain.index;
      mesh.computeNormal(t);
      // Shared finite-difference vertex normals: adjacent cells/LODs use the
      // same baked light at the same world point, never flat per-quad tint.
      for (var k = 0; k < 3; k++) {
        final vertex = t * 9 + k * 3,
            xx = mesh.xyz[vertex],
            zz = mesh.xyz[vertex + 2];
        final nx =
            (Terrain.height(xx + 3, zz) - Terrain.height(xx - 3, zz)) / 6;
        final nz =
            (Terrain.height(xx, zz + 3) - Terrain.height(xx, zz - 3)) / 6;
        final length = math.sqrt(nx * nx + 1 + nz * nz);
        final sun = math.max(0, (nx * .4 + .85 + nz * .3) / length);
        final sky = .7 + .07 / length;
        final lighting = sky + sun * .23;
        mesh.colors[t * 3 + k] = MeshBuffer.tint(0xffffffff, lighting);
      }
    }

    for (var i = 0; i < cells; i++) {
      for (var j = 0; j < cells; j++) {
        final a = x + i * step, b = z + j * step;
        triangle(a, b, a + step, b, a, b + step);
        triangle(a + step, b + step, a, b + step, a + step, b);
      }
    }
    // Overlapping skirts close mixed-LOD seams, not white wireframe edges.
    for (var i = 0; i < cells; i++) {
      for (var side = 0; side < 4; side++) {
        final ax = side < 2 ? x + i * step : x + (side == 2 ? 0 : 48);
        final az = side < 2 ? z + (side == 0 ? 0 : 48) : z + i * step;
        final bx = ax + (side < 2 ? step : 0), bz = az + (side >= 2 ? step : 0);
        triangle(ax, az, bx, bz, ax, az, dropC: 1.2);
        mesh.twoSided[mesh.count - 1] = 1;
        triangle(bx, bz, bx, bz, ax, az, dropB: 1.2, dropC: 1.2);
        mesh.twoSided[mesh.count - 1] = 1;
      }
    }
    mesh.cx = x + 24;
    mesh.cz = z + 24;
    mesh.cy = Terrain.height(mesh.cx, mesh.cz);
    mesh.radius = 44;
    return mesh;
  }
}

class TerrainChunks {
  final List<TerrainChunk> chunks = List<TerrainChunk>.generate(
      64, (i) => TerrainChunk(-192 + (i % 8) * 48.0, -192 + (i ~/ 8) * 48.0),
      growable: false);
}
