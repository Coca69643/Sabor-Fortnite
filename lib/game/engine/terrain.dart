import 'dart:math' as math;
import 'dart:typed_data';
import 'math3d.dart';

/// Canonical continuous, piecewise-linear collision surface. Sampling the same
/// lattice in every chunk guarantees shared edges and deterministic physics.
abstract final class Terrain {
  static const cell = 6.0, extent = 192.0, chunkSize = 48.0;
  static double smooth(double a, double b, double x) {
    final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  static double elevation(double x, double z) {
    final r = math.sqrt(x * x + z * z);
    var h = 3.5 +
        3.2 * math.sin(x * .045) * math.cos(z * .049) +
        1.8 * math.sin(x * .081 + z * .035);
    h += 5 * smooth(26, 44, x) * (1 - smooth(8, 32, z));
    // Broad river valley and winding footpath; no per-cell random colors.
    final river = z + 7 + 7 * math.sin(x * .045);
    h -= 3.5 * math.exp(-river * river / 55);
    h *= smooth(10, 22, r); // Safe central landing pad.
    // Smooth plateau, not a discontinuous pad at a village boundary.
    final village = math.max((x + 27).abs(), (z - 12).abs());
    h = h * (smooth(17, 24, village)) + 4 * (1 - smooth(17, 24, village));
    final lake = math.max(((x - 32) / 13).abs(), ((z + 24) / 18).abs());
    h *= smooth(1, 1.45, lake);
    // Coast drops through a sand belt to seabed; island surrounded by ocean.
    for (final center in const [
      [0.0, -55.0],
      [85.0, 35.0],
      [65.0, 100.0],
      [-85.0, -65.0]
    ]) {
      final d = math.max((x - center[0]).abs(), (z - center[1]).abs());
      final blend = smooth(29, 39, d);
      h = h * blend + 3 * (1 - blend);
    }
    // Preserve the legacy lagoon without carving under the new eastern houses.
    h *= 1 - (1 - smooth(1, 1.45, lake)) * smooth(18, 22, x);
    final channel = z + 40;
    h -= 4 *
        math.exp(-channel * channel / 15) *
        (1 - smooth(24, 34, (x + 85).abs()));
    final coast = smooth(138, 174, r);
    return h * (1 - coast) - 3.5 * coast;
  }

  static final Float64List _grid = _bake();
  static Float64List _bake() {
    final data = Float64List(65 * 65);
    for (var z = 0; z < 65; z++) {
      for (var x = 0; x < 65; x++) {
        data[z * 65 + x] = elevation(x * cell - extent, z * cell - extent);
      }
    }
    return data;
  }

  static Vec3 normal(double x, double z) {
    final xx = (x + extent) / cell, zz = (z + extent) / cell;
    final ix = xx.floor(), iz = zz.floor();
    final a = _sample(ix, iz),
        b = _sample(ix + 1, iz),
        c = _sample(ix, iz + 1),
        d = _sample(ix + 1, iz + 1);
    return (xx - ix + zz - iz <= 1
            ? Vec3((a - b) / cell, 1, (a - c) / cell)
            : Vec3((c - d) / cell, 1, (b - d) / cell))
        .normalized;
  }

  static double _sample(int x, int z) => x >= 0 && x < 65 && z >= 0 && z < 65
      ? _grid[z * 65 + x]
      : elevation(x * cell - extent, z * cell - extent);
  static double height(double x, double z) {
    final xx = (x + extent) / cell, zz = (z + extent) / cell;
    final ix = xx.floor(), iz = zz.floor();
    final u = xx - ix, v = zz - iz;
    final a = _sample(ix, iz),
        b = _sample(ix + 1, iz),
        c = _sample(ix, iz + 1),
        d = _sample(ix + 1, iz + 1);
    return u + v <= 1
        ? a + (b - a) * u + (c - a) * v
        : d + (c - d) * (1 - u) + (b - d) * (1 - v);
  }
}
