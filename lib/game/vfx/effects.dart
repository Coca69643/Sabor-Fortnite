import 'dart:math' as math;
import 'dart:ui';
import '../engine/math3d.dart';
import '../engine/fixed_pool.dart';

class Particle {
  final PooledVec3 position = PooledVec3(), velocity = PooledVec3();
  Color color = const Color(0xffffffff);
  double life = 0, size = 0;
}

class DamageNumber {
  final PooledVec3 position = PooledVec3();
  int amount = 0;
  bool critical = false;
  Color color = const Color(0xffffffff);
  double life = 0;
}

class Effects {
  final particles = FixedPool<Particle>(64, (_) => Particle());
  final numbers = FixedPool<DamageNumber>(20, (_) => DamageNumber());
  final math.Random _random = math.Random(7);
  void burst(Vec3 origin, Color color, {int count = 10, double force = 3}) {
    for (var i = 0; i < count; i++) {
      final p = particles.acquire();
      if (p == null) return;
      p.position.copy(origin);
      p.velocity.set((_random.nextDouble() - .5) * force,
          _random.nextDouble() * force, (_random.nextDouble() - .5) * force);
      p.color = color;
      p.life = .3 + _random.nextDouble() * .5;
      p.size = .035 + _random.nextDouble() * .07;
    }
  }

  void damage(Vec3 position, int amount,
      {bool shield = false, bool critical = false}) {
    if (numbers.length == numbers.capacity) numbers.removeAt(0);
    final n = numbers.acquire()!;
    n.position.copy(position);
    n.amount = amount;
    n.critical = critical;
    n.life = .85;
    n.color = critical
        ? const Color(0xffffdf6b)
        : shield
            ? const Color(0xff6cbbef)
            : const Color(0xffffffff);
  }

  void update(double dt) {
    for (var i = particles.length - 1; i >= 0; i--) {
      final p = particles[i];
      p.life -= dt;
      if (p.life <= 0) {
        particles.removeAt(i);
        continue;
      }
      final v = p.velocity;
      v.set(v.x, v.y - 5 * dt, v.z);
      final x = p.position;
      x.set(x.x + v.x * dt, x.y + v.y * dt, x.z + v.z * dt);
    }
    for (var i = numbers.length - 1; i >= 0; i--) {
      final n = numbers[i];
      n.life -= dt;
      if (n.life <= 0) {
        numbers.removeAt(i);
        continue;
      }
      final p = n.position;
      p.set(p.x, p.y + dt * 1.2, p.z);
    }
  }
}
