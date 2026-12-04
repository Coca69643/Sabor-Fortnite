import 'dart:math' as math;
import 'dart:ui';
import '../engine/math3d.dart';

class Particle {
  Particle(this.position, this.velocity, this.color, this.life, this.size);
  Vec3 position, velocity;
  final Color color;
  double life;
  final double size;
}

class DamageNumber {
  DamageNumber(this.position, this.amount, this.color);
  Vec3 position;
  final int amount;
  final Color color;
  double life = .85;
}

class Effects {
  final List<Particle> particles = [];
  final List<DamageNumber> numbers = [];
  final math.Random _random = math.Random(7);
  void burst(Vec3 origin, Color color, {int count = 10, double force = 3}) {
    for (var i = 0; i < count && particles.length < 160; i++) {
      particles.add(Particle(
          origin,
          Vec3(
              (_random.nextDouble() - .5) * force,
              _random.nextDouble() * force,
              (_random.nextDouble() - .5) * force),
          color,
          .3 + _random.nextDouble() * .5,
          .035 + _random.nextDouble() * .07));
    }
  }

  void damage(Vec3 p, int amount,
      {bool shield = false, bool critical = false}) {
    if (numbers.length >= 20) numbers.removeAt(0);
    numbers.add(DamageNumber(
        p,
        amount,
        critical
            ? const Color(0xFFFFDF6B)
            : shield
                ? const Color(0xFF77DFFF)
                : const Color(0xFFFFFFFF)));
  }

  void update(double dt) {
    for (final p in particles) {
      p.life -= dt;
      p.velocity = p.velocity + Vec3(0, -5 * dt, 0);
      p.position = p.position + p.velocity * dt;
    }
    particles.removeWhere((p) => p.life <= 0);
    for (final n in numbers) {
      n.life -= dt;
      n.position = n.position + Vec3(0, dt * 1.2, 0);
    }
    numbers.removeWhere((n) => n.life <= 0);
  }
}
