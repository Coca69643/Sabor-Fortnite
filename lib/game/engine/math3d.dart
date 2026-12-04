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
    math.sqrt(math.pow(a.x - b.x, 2) + math.pow(a.z - b.z, 2));

double wrapAngle(double angle) => (angle + math.pi) % (math.pi * 2) - math.pi;

/// Distance to first positive sphere intersection, or null on a miss.
double? raySphere(Vec3 origin, Vec3 direction, Vec3 center, double radius) {
  final offset = origin - center;
  final b = offset.dot(direction);
  final c = offset.dot(offset) - radius * radius;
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
  final o = (origin - center).rotateY(-yaw);
  final d = direction.rotateY(-yaw);
  var near = 0.0;
  var far = double.infinity;
  final origins = [o.x, o.y, o.z];
  final directions = [d.x, d.y, d.z];
  final halves = [size.x / 2, size.y / 2, size.z / 2];
  for (var i = 0; i < 3; i++) {
    if (directions[i].abs() < 0.000001) {
      if (origins[i].abs() > halves[i]) return null;
      continue;
    }
    final a = (-halves[i] - origins[i]) / directions[i];
    final b = (halves[i] - origins[i]) / directions[i];
    near = math.max(near, math.min(a, b));
    far = math.min(far, math.max(a, b));
    if (near > far) return null;
  }
  return far < 0 ? null : near;
}
