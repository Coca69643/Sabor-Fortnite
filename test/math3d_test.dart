import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:sabor_royale/game/engine/math3d.dart';

void main() {
  test('yaw rotation preserves length and uses +Z forward', () {
    final v = const Vec3(0, 0, 1).rotateY(math.pi / 2);
    expect(v.x, closeTo(1, 0.00001));
    expect(v.z, closeTo(0, 0.00001));
    expect(v.length, closeTo(1, 0.00001));
    expect(Vec3.zero.normalized.length, 0);
  });

  test('sphere raycast hits nearest positive intersection', () {
    expect(
      raySphere(Vec3.zero, const Vec3(0, 0, 1), const Vec3(0, 0, 10), 1),
      9,
    );
    expect(
      raySphere(Vec3.zero, const Vec3(0, 0, -1), const Vec3(0, 0, 10), 1),
      isNull,
    );
  });

  test('oriented box raycast blocks walls and handles parallel rays', () {
    expect(
      rayBox(
        Vec3.zero,
        const Vec3(0, 0, 1),
        const Vec3(0, 0, 5),
        const Vec3(4, 4, 2),
        0,
      ),
      4,
    );
    expect(
      rayBox(
        const Vec3(10, 0, 0),
        const Vec3(0, 0, 1),
        const Vec3(0, 0, 5),
        const Vec3(4, 4, 2),
        0,
      ),
      isNull,
    );
    expect(
      rayBox(
        Vec3.zero,
        const Vec3(0, 0, 1),
        const Vec3(0, 0, 5),
        const Vec3(4, 4, 2),
        math.pi / 2,
      ),
      closeTo(3, 0.00001),
    );
  });
}
