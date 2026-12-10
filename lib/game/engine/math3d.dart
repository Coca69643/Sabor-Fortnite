import 'dart:math' as math;

/// World coordinates: X/Z horizontal, Y up. Forward at yaw zero is +Z.
class Vec3 {
  const Vec3(this.x, this.y, this.z);
  static const zero = Vec3(0, 0, 0);
  final double x;
  final double y;
  final double z;

  Vec3 operator +(Vec3 other) => Vec3(x + other.x, y + other.y, z + other.z);
  Vec3 operator -(Vec3 other) => Vec3(x - other.x, y - other.y, z - other.z);
  Vec3 operator *(double scale) => Vec3(x * scale, y * scale, z * scale);
  double dot(Vec3 other) => x * other.x + y * other.y + z * other.z;
  double get length => math.sqrt(dot(this));
  Vec3 get normalized => length < 0.00001 ? zero : this * (1 / length);
  double distanceTo(Vec3 other) => (this - other).length;
  Vec3 cross(Vec3 b) =>
      Vec3(y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x);
  Vec3 rotateX(double a) => Vec3(
      x, y * math.cos(a) - z * math.sin(a), y * math.sin(a) + z * math.cos(a));
  Vec3 rotateZ(double a) => Vec3(
      x * math.cos(a) - y * math.sin(a), x * math.sin(a) + y * math.cos(a), z);
  Vec3 rotateY(double yaw) => Vec3(
        x * math.cos(yaw) + z * math.sin(yaw),
        y,
        -x * math.sin(yaw) + z * math.cos(yaw),
      );
}

double horizontalDistance(Vec3 a, Vec3 b) =>
    math.sqrt((a.x - b.x) * (a.x - b.x) + (a.z - b.z) * (a.z - b.z));

double wrapAngle(double angle) => (angle + math.pi) % (math.pi * 2) - math.pi;

/// Distance to first positive sphere intersection, or null on a miss.
double? raySphere(Vec3 origin, Vec3 direction, Vec3 center, double radius) {
  return raySphereAt(origin, direction, center.x, center.y, center.z, radius);
}

double? raySphereAt(Vec3 origin, Vec3 direction, double cx, double cy,
    double cz, double radius) {
  final x = origin.x - cx, y = origin.y - cy, z = origin.z - cz;
  final b = x * direction.x + y * direction.y + z * direction.z;
  final c = x * x + y * y + z * z - radius * radius;
  final discriminant = b * b - c;
  if (discriminant < 0) return null;
  final root = math.sqrt(discriminant);
  final near = -b - root;
  final far = -b + root;
  return near >= 0 ? near : (far >= 0 ? far : null);
}

/// Slab intersection in a box's local coordinates. Rays are normalized.
double? rayBox(
  Vec3 origin,
  Vec3 direction,
  Vec3 center,
  Vec3 size,
  double yaw,
) {
  return rayBoxAt(origin, direction, center.x, center.y, center.z, size.x,
      size.y, size.z, yaw);
}

double? rayBoxAt(Vec3 origin, Vec3 direction, double cx, double cyy, double cz,
    double sx, double syy, double sz, double yaw) {
  final cy = yaw == 0 ? 1.0 : math.cos(yaw),
      sy = yaw == 0 ? 0.0 : math.sin(yaw);
  final xx = origin.x - cx, zz = origin.z - cz;
  final ox = xx * cy - zz * sy, oy = origin.y - cyy, oz = xx * sy + zz * cy;
  final dx = direction.x * cy - direction.z * sy,
      dy = direction.y,
      dz = direction.x * sy + direction.z * cy;
  var near = 0.0, far = double.infinity;
  for (var i = 0; i < 3; i++) {
    final o = i == 0
            ? ox
            : i == 1
                ? oy
                : oz,
        d = i == 0
            ? dx
            : i == 1
                ? dy
                : dz,
        h = (i == 0
                ? sx
                : i == 1
                    ? syy
                    : sz) /
            2;
    if (d.abs() < 1e-6) {
      if (o.abs() > h) return null;
      continue;
    }
    final a = (-h - o) / d, b = (h - o) / d;
    near = math.max(near, math.min(a, b));
    far = math.min(far, math.max(a, b));
    if (near > far) return null;
  }
  return far < 0 ? null : near;
}

/// Only pooled simulation slots use mutable coordinates. Public immutable Vec3
/// values remain compatible with existing level recipes and const geometry.
class PooledVec3 extends Vec3 {
  PooledVec3() : super(0, 0, 0);
  double _x = 0, _y = 0, _z = 0;
  @override
  double get x => _x;
  @override
  double get y => _y;
  @override
  double get z => _z;
  void set(double x, double y, double z) {
    _x = x;
    _y = y;
    _z = z;
  }

  void copy(Vec3 v) {
    set(v.x, v.y, v.z);
  }
}
