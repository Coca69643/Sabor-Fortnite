import 'dart:math' as math;
import 'camera.dart';

/// Frustum planes in view space, conservative sphere tests (straddling near
/// plane must survive). No points, vectors, closures or collections created.
class CullPipeline {
  static const near = .18;
  double x = 0,
      y = 0,
      z = 0,
      cy = 1,
      sy = 0,
      cp = 1,
      sp = 0,
      tanX = 1,
      tanY = 1,
      sideX = 1,
      sideY = 1;
  int tested = 0,
      frustumRejected = 0,
      distanceRejected = 0,
      backfaces = 0,
      projected = 0;
  void prepare(GameCamera camera, double width, double height) {
    x = camera.position.x;
    y = camera.position.y;
    z = camera.position.z;
    cy = math.cos(camera.yaw);
    sy = math.sin(camera.yaw);
    cp = math.cos(camera.pitch);
    sp = math.sin(camera.pitch);
    tanY = .5 / camera.focalScale;
    tanX = tanY * width / height;
    sideX = math.sqrt(1 + tanX * tanX);
    sideY = math.sqrt(1 + tanY * tanY);
    tested = 0;
    frustumRejected = 0;
    distanceRejected = 0;
    backfaces = 0;
    projected = 0;
  }

  double depth(double px, double py, double pz) =>
      (py - y) * sp + ((px - x) * sy + (pz - z) * cy) * cp;
  bool sphere(double px, double py, double pz, double radius, double far) {
    tested++;
    final dx = px - x, dy = py - y, dz = pz - z;
    final vx = dx * cy - dz * sy, vz = dx * sy + dz * cy;
    final vy = dy * cp - vz * sp, zz = dy * sp + vz * cp;
    if (zz + radius <= near ||
        vx.abs() > zz * tanX + radius * sideX ||
        vy.abs() > zz * tanY + radius * sideY) {
      frustumRejected++;
      return false;
    }
    if (dx * dx + dy * dy + dz * dz > (far + radius) * (far + radius)) {
      distanceRejected++;
      return false;
    }
    return true;
  }

  bool facing(
      double px, double py, double pz, double nx, double ny, double nz) {
    // Inward winding in procedural Meshes. Double-sided terrain/water bypass.
    if (nx * (px - x) + ny * (py - y) + nz * (pz - z) < 0) {
      backfaces++;
      return false;
    }
    return true;
  }
}
