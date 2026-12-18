import 'fixed_pool.dart';
import 'spatial_index.dart';
import 'terrain.dart';
import 'dart:math' as math;
import 'dart:typed_data';

import '../entities/entities.dart';
import 'building_generator.dart';
import 'math3d.dart';
import 'island_pois.dart';
import 'world_regions.dart';

class GameWorld {
  GameWorld({this.seed = 42, this.quick = false, this.training = false}) {
    final random = math.Random(seed);
    // Natural cover boulders near central meadow; zero orphan walls or ramps.
    obstacles.addAll(const [
      Obstacle(
        position: Vec3(17, 0, -9),
        size: Vec3(3.6, 2.0, 3.0),
        kind: ObstacleKind.rock,
        stone: true,
      ),
      Obstacle(
        position: Vec3(-6, 0, -12),
        size: Vec3(2.8, 1.9, 2.8),
        kind: ObstacleKind.rock,
        stone: true,
      ),
    ]);
    for (var i = 0; i < 42; i++) {
      final angle = random.nextDouble() * math.pi * 2;
      final radius = 23 + random.nextDouble() * 48;
      final tree = i % 3 != 0;
      obstacles.add(
        Obstacle(
          position: Vec3(math.sin(angle) * radius, 0, math.cos(angle) * radius),
          size: tree
              ? Vec3(3.5, 6 + random.nextDouble() * 3, 3.5)
              : const Vec3(3, 2, 3),
          kind: tree ? ObstacleKind.tree : ObstacleKind.rock,
          stone: !tree,
          yaw: random.nextDouble() * math.pi,
        ),
      );
    }
    for (var i = 0; i < 7; i++) {
      final angle = (i / 7) * math.pi * 2;
      final radius = i == 0 ? 22.0 : 29.0 + random.nextDouble() * 18;
      final p = Vec3(math.sin(angle) * radius, 0, math.cos(angle) * radius);
      bots.add(Bot(p, id: i, patrolTarget: p + const Vec3(5, 0, 4)));
    }
    loot.addAll([
      Loot(const Vec3(-3, 0, 5), LootKind.shield),
      Loot(const Vec3(-2, 0, 9), LootKind.ammo),
      Loot(const Vec3(7, 0, 5), LootKind.wood),
      Loot(const Vec3(-7, 0, -4), LootKind.health),
      Loot(const Vec3(12, 0, 2), LootKind.stone),
    ]);
    for (var i = 0; i < 15; i++) {
      final angle = i * 2.4;
      final radius = 12.0 + (i % 4) * 8;
      loot.add(
        Loot(
          Vec3(math.sin(angle) * radius, 0, math.cos(angle) * radius),
          LootKind.values[i % LootKind.values.length],
        ),
      );
    }
    loot.addAll([
      Loot(const Vec3(2, 0, 4), LootKind.weapon, rarity: WeaponRarity.rare),
      Loot(
        const Vec3(-10, 0, 17),
        LootKind.weapon,
        rarity: WeaponRarity.legendary,
      ),
      Loot(const Vec3(8, 0, -2), LootKind.chest, rarity: WeaponRarity.rare),
    ]);

    // Ground natural scatter props and scatter loot to terrain first.
    for (var i = 0; i < obstacles.length; i++) {
      final o = obstacles[i];
      obstacles[i] = Obstacle(
        position: Vec3(
          o.position.x,
          terrainHeight(o.position.x, o.position.z) + o.position.y,
          o.position.z,
        ),
        size: o.size,
        kind: o.kind,
        yaw: o.yaw,
        built: o.built,
        doorway: o.doorway,
        visual: o.visual,
        stone: o.stone,
        metal: o.metal,
      );
    }
    for (var i = 0; i < loot.length; i++) {
      final l = loot[i];
      loot[i] = Loot(
        Vec3(
          l.position.x,
          terrainHeight(l.position.x, l.position.z) + l.position.y,
          l.position.z,
        ),
        l.kind,
        rarity: l.rarity,
      );
    }

    // Generate modular POI clusters, ruins, leveled foundations, and building loot.
    islandLayout = IslandPois.populate(obstacles, loot, seed: seed);
    final poiLootStart = loot.length - islandLayout.lootSpecs.length;

    // Ensure natural ground pickups never sit inside a tree, rock, or ramp base.
    for (var i = 0; i < loot.length; i++) {
      final l = loot[i];
      if (i >= poiLootStart) {
        final fy = floorAtXZ(l.position.x, l.position.z, l.position.y + 0.45);
        loot[i] = Loot(Vec3(l.position.x, fy, l.position.z), l.kind,
            rarity: l.rarity);
        continue;
      }
      var pos = Vec3(
        l.position.x,
        floorAtXZ(l.position.x, l.position.z, l.position.y + 0.5),
        l.position.z,
      );
      if (blocked(pos, radius: 0.75) ||
          terrainHeight(pos.x, pos.z) < BuildingGenerator.waterRejectLevel ||
          ((pos.x - 4.0).abs() < 2.2 && pos.z > -0.5 && pos.z < 20.5)) {
        for (var step = 1; step <= 32; step++) {
          final a = step * 1.15;
          final r = 1.6 + step * 0.45;
          final nx = l.position.x + math.cos(a) * r;
          final nz = l.position.z + math.sin(a) * r;
          final th = terrainHeight(nx, nz);
          if (th < BuildingGenerator.waterRejectLevel) continue;
          if ((nx - 4.0).abs() < 2.2 && nz > -0.5 && nz < 20.5) continue;
          if (islandLayout.allBuildings.any((b) =>
              horizontalDistance(Vec3(nx, 0, nz), b.center) <
              b.boundDepth * 0.5 + 2.0)) {
            continue;
          }
          final fy = floorAtXZ(nx, nz, th + 0.5);
          if ((fy - th).abs() > 0.25) continue;
          final candidate = Vec3(nx, fy, nz);
          if (!blocked(candidate, radius: 0.75)) {
            pos = candidate;
            break;
          }
        }
      }
      loot[i] = Loot(pos, l.kind, rarity: l.rarity);
    }

    for (var i = 3; i < bots.length; i++) {
      final region = const [
        WorldRegions.city,
        WorldRegions.farm,
        WorldRegions.rifts,
        WorldRegions.forest
      ][i - 3];
      bots[i].position = region + const Vec3(0, 0, -23);
      bots[i].patrolTarget = region;
    }
    for (final bot in bots) {
      final th = terrainHeight(bot.position.x, bot.position.z);
      bot.position = Vec3(
        bot.position.x,
        floorAtXZ(bot.position.x, bot.position.z, th + 0.5),
        bot.position.z,
      );
      if (blocked(bot.position)) {
        for (var attempt = 1;
            attempt <= 40 && blocked(bot.position);
            attempt++) {
          final a = attempt * 0.9;
          final r = 1.5 + attempt * 0.5;
          final x = bot.position.x + math.cos(a) * r;
          final z = bot.position.z + math.sin(a) * r;
          final gy = terrainHeight(x, z);
          if (gy < BuildingGenerator.waterRejectLevel) continue;
          bot.position = Vec3(x, floorAtXZ(x, z, gy + 0.5), z);
        }
      }
      bot.shield = 25;
    }
  }

  final int seed;
  final bool quick, training;
  late final IslandLayout islandLayout;
  Vec3? get signalRiftAnchor => islandLayout.signalRiftAnchor;
  static const ruinCenters = [
    Vec3(-58, 0, -58),
    Vec3(57, 0, 48),
    Vec3(21, 0, 35),
    Vec3(-50, 0, 24),
  ];
  String poiAt(Vec3 p) => IslandPois.nameAt(p);
  static const terrainCell = Terrain.cell;
  static double terrainHeight(double x, double z) => Terrain.height(x, z);

  final player = Actor(const Vec3(0, 0, -5))..shield = 50;
  final obstacles = ObstacleList();
  final spatial = SpatialIndex();
  final Float64List _sepPush = Float64List(SpatialIndex.actorCapacity * 2);
  final List<Bot> bots = [];
  final List<Loot> loot = [];
  final tracers = FixedPool<Tracer>(96, (_) => Tracer.pooled());
  void trace(Vec3 start, Vec3 end, {bool enemy = false}) {
    final tracer = tracers.acquire();
    if (tracer == null) {
      return;
    }
    tracer.start.copy(start);
    tracer.end.copy(end);
    tracer.enemy = enemy;
    tracer.remaining = .12;
  }

  double elapsed = 0;
  double get stormRadius => training
      ? 1000
      : quick
          ? 150 - 142 * ((elapsed - 10) / 90).clamp(0.0, 1.0).toDouble()
          : 150 - 142 * ((elapsed - 35) / 385).clamp(0.0, 1.0).toDouble();
  double get stormCountdown =>
      training ? 0 : math.max(0, (quick ? 100 : 420) - elapsed);
  int get aliveBots {
    var alive = 0;
    for (var i = 0; i < bots.length; i++) {
      if (bots[i].alive) {
        alive++;
      }
    }
    return alive;
  }

  /// Ramps rise from local -Z to +Z. Their actual triangular volume is used
  /// for bullets and their inclined plane is used for grounded movement.
  double floorAt(Vec3 point, double currentY) =>
      floorAtXZ(point.x, point.z, currentY);

  double floorAtXZ(double pointX, double pointZ, double currentY) {
    var floor = terrainHeight(pointX, pointZ);
    final candidates = spatial.query(obstacles, pointX, pointZ);
    for (var index = 0; index < candidates; index++) {
      final o = spatial[index];
      final extent = (o.size.x + o.size.z) * .5 + 1;
      if ((pointX - o.position.x).abs() > extent ||
          (pointZ - o.position.z).abs() > extent) {
        continue;
      }
      final cy = o.yaw == 0 ? 1.0 : math.cos(o.yaw),
          sy = o.yaw == 0 ? 0.0 : math.sin(o.yaw);
      final xx = pointX - o.position.x, zz = pointZ - o.position.z;
      final px = xx * cy - zz * sy, pz = xx * sy + zz * cy;
      if (o.kind != ObstacleKind.ramp) {
        final top = o.position.y + o.size.y;
        if (o.kind != ObstacleKind.tree &&
            px.abs() <= o.size.x / 2 &&
            pz.abs() <= o.size.z / 2 &&
            currentY >= top - 0.12) {
          floor = math.max(floor, top);
        }
        continue;
      }
      if (px.abs() <= o.size.x / 2 + 0.25 && pz.abs() <= o.size.z / 2) {
        final height = o.position.y + (pz / o.size.z + 0.5) * o.size.y;
        if (height <= currentY + 0.65) {
          floor = math.max(floor, height);
        }
      }
    }
    return floor;
  }

  bool blocked(Vec3 point, {double radius = 0.48}) =>
      blockedXYZ(point.x, point.y, point.z, radius: radius);

  bool blockedXYZ(double pointX, double pointY, double pointZ,
      {double radius = 0.48}) {
    if (pointX.abs() > 158 || pointZ.abs() > 158) {
      return true;
    }
    final candidates = spatial.query(obstacles, pointX, pointZ);
    for (var index = 0; index < candidates; index++) {
      final o = spatial[index];
      final extent = (o.size.x + o.size.z) * .5 + 1;
      if ((pointX - o.position.x).abs() > extent ||
          (pointZ - o.position.z).abs() > extent) {
        continue;
      }
      final cy = o.yaw == 0 ? 1.0 : math.cos(o.yaw),
          sy = o.yaw == 0 ? 0.0 : math.sin(o.yaw);
      final xx = pointX - o.position.x, zz = pointZ - o.position.z;
      final px = xx * cy - zz * sy, pz = xx * sy + zz * cy;
      // Walls/headers/decks above the head must not block the entire column.
      // Required for real doorways and entering houses beneath a walkable roof.
      if (pointY + 1.85 <= o.position.y) {
        continue;
      }
      if (o.kind == ObstacleKind.ramp) {
        if (px.abs() < o.size.x / 2 + radius &&
            pz.abs() < o.size.z / 2 + radius) {
          final surface = (pz / o.size.z + 0.5).clamp(0.0, 1.0) * o.size.y;
          if (surface + o.position.y > pointY + 0.65) {
            return true;
          }
        }
        continue;
      }
      if (pointY >= o.size.y + o.position.y) {
        continue;
      }
      // Thin roof/bridge lips are walkable steps, not full-height walls.
      if (o.kind == ObstacleKind.floor &&
          pointY >= o.position.y + o.size.y - .3) {
        continue;
      }
      // Player-edited doorway walls allow walking through the central opening.
      if (o.doorway &&
          px.abs() < o.size.x * .22 - radius * .25 &&
          pointY + 1.55 < o.position.y + o.size.y * .78) {
        continue;
      }
      final tree = o.kind == ObstacleKind.tree;
      final halfX = tree ? 0.38 : o.size.x / 2;
      final halfZ = tree ? 0.38 : o.size.z / 2;
      // Do not expand thin platform edges: a ramp joins the actual edge, not
      // the actor-radius-inflated side. Expanding it blocks feet prematurely.
      final padding = o.kind == ObstacleKind.floor ? 0.0 : radius;
      if (px.abs() < halfX + padding && pz.abs() < halfZ + padding) {
        return true;
      }
    }
    return false;
  }

  Vec3 groundNormal(Vec3 p) {
    final surface = floorAt(p, p.y);
    for (final o in obstacles) {
      if (o.kind != ObstacleKind.ramp) {
        continue;
      }
      final local = (p - o.position).rotateY(-o.yaw);
      final y = o.position.y + (local.z / o.size.z + .5) * o.size.y;
      if (local.x.abs() <= o.size.x / 2 + .25 &&
          local.z.abs() <= o.size.z / 2 &&
          (y - surface).abs() < .03) {
        return Vec3(0, 1, -o.size.y / o.size.z).normalized.rotateY(o.yaw);
      }
    }
    return (surface - terrainHeight(p.x, p.z)).abs() < .03
        ? Terrain.normal(p.x, p.z)
        : const Vec3(0, 1, 0);
  }

  double ceilingAt(Actor actor) {
    var ceiling = double.infinity;
    for (final o in obstacles) {
      if (o.kind == ObstacleKind.ramp ||
          o.position.y <= actor.position.y + .15) {
        continue;
      }
      final local = (actor.position - o.position).rotateY(-o.yaw);
      if (local.x.abs() < o.size.x / 2 + .3 &&
          local.z.abs() < o.size.z / 2 + .3) {
        ceiling = math.min(ceiling, o.position.y - 1.85);
      }
    }
    return ceiling;
  }

  int _slotOf(Actor actor) {
    if (identical(actor, player)) {
      return 0;
    }
    for (var i = 0; i < bots.length; i++) {
      if (identical(actor, bots[i])) {
        return i + 1;
      }
    }
    return -1;
  }

  Actor _actorAtSlot(int slot) => slot == 0 ? player : bots[slot - 1];

  double _groundNormalY(double px, double pz, double surface) {
    for (var i = 0; i < obstacles.length; i++) {
      final o = obstacles[i];
      if (o.kind != ObstacleKind.ramp) {
        continue;
      }
      final cy = o.yaw == 0 ? 1.0 : math.cos(o.yaw),
          sy = o.yaw == 0 ? 0.0 : math.sin(o.yaw);
      final xx = px - o.position.x, zz = pz - o.position.z;
      final lx = xx * cy - zz * sy, lz = xx * sy + zz * cy;
      final y = o.position.y + (lz / o.size.z + .5) * o.size.y;
      if (lx.abs() <= o.size.x / 2 + .25 &&
          lz.abs() <= o.size.z / 2 &&
          (y - surface).abs() < .03) {
        final slope = o.size.y / o.size.z;
        return 1.0 / math.sqrt(1.0 + slope * slope);
      }
    }
    return (surface - terrainHeight(px, pz)).abs() < .03
        ? Terrain.normal(px, pz).y
        : 1.0;
  }

  bool actorBlocked(Actor actor, double nx, double ny, double nz) {
    if (!actor.alive || actor.gliding) {
      return false;
    }
    final selfSlot = _slotOf(actor);
    final hits =
        spatial.queryActors(player, bots, nx, nz, actor.bodyRadius + 0.65);
    final cx = actor.position.x, cz = actor.position.z;
    for (var h = 0; h < hits; h++) {
      final slot = spatial.actorSlotAt(h);
      if (slot == selfSlot) {
        continue;
      }
      final other = _actorAtSlot(slot);
      if (!other.alive || other.gliding) {
        continue;
      }
      if ((ny - other.position.y).abs() >= 1.75) {
        continue;
      }
      final ox = other.position.x, oz = other.position.z;
      final minDist = (actor.bodyRadius + other.bodyRadius) * 0.90;
      final nextDx = nx - ox, nextDz = nz - oz;
      final nextDistSq = nextDx * nextDx + nextDz * nextDz;
      if (nextDistSq >= minDist * minDist) {
        continue;
      }
      final curDx = cx - ox, curDz = cz - oz;
      final curDistSq = curDx * curDx + curDz * curDz;
      if (nextDistSq < curDistSq - 1e-9) {
        return true;
      }
    }
    return false;
  }

  bool _traversableXZ(
      Actor actor, double destX, double destY, double destZ, bool checkActors) {
    final floor = floorAtXZ(destX, destZ, actor.position.y);
    final rise = floor - actor.position.y;
    if (rise > .6) {
      return false;
    }
    if (actor.grounded &&
        rise > .02 &&
        _groundNormalY(destX, destZ, floor) < .64) {
      return false;
    }
    final feetY = actor.grounded && rise >= 0 ? floor : destY;
    if (blockedXYZ(destX, feetY, destZ, radius: actor.bodyRadius)) {
      return false;
    }
    if (checkActors && actorBlocked(actor, destX, feetY, destZ)) {
      return false;
    }
    return true;
  }

  bool traversable(Actor actor, Vec3 destination) => _traversableXZ(
      actor, destination.x, destination.y, destination.z, true);

  void move(Actor actor, Vec3 delta) {
    // Swept substeps prevent tunnelling through thin walls or ramp risers.
    final steps = math.max(1, (delta.length / .2).ceil());
    final selfSlot = _slotOf(actor);
    for (var i = 0; i < steps; i++) {
      for (var axis = 0; axis < 2; axis++) {
        final stepDelta = (axis == 0 ? delta.x : delta.z) / steps;
        if (stepDelta.abs() < 1e-9) {
          continue;
        }
        final nextX = actor.position.x + (axis == 0 ? stepDelta : 0);
        final nextY = actor.position.y;
        final nextZ = actor.position.z + (axis == 1 ? stepDelta : 0);
        if (!_traversableXZ(actor, nextX, nextY, nextZ, true)) {
          continue;
        }
        final floor = floorAtXZ(nextX, nextZ, actor.position.y);
        final finalY =
            actor.grounded && (floor - actor.position.y).abs() <= .6
                ? floor
                : nextY;
        actor.position = Vec3(nextX, finalY, nextZ);
        if (selfSlot >= 0) {
          spatial.updateActorPosition(selfSlot, nextX, finalY, nextZ);
        }
      }
    }
  }

  /// Smooth spring separation between close actors using the preallocated
  /// SpatialIndex actor grid; allocates zero collections or temporaries.
  void separateActors(double dt) {
    if (!dt.isFinite || dt <= 0) {
      return;
    }
    final total = math.min(SpatialIndex.actorCapacity, 1 + bots.length);
    _sepPush.fillRange(0, total * 2, 0.0);
    spatial.rebuildActors(player, bots);
    final maxStep = 4.2 * dt;
    for (var slotA = 0; slotA < total; slotA++) {
      if (!spatial.actorActive(slotA)) {
        continue;
      }
      final ax = spatial.actorX(slotA),
          ay = spatial.actorY(slotA),
          az = spatial.actorZ(slotA),
          ar = spatial.actorRadius(slotA);
      final hits = spatial.queryActors(player, bots, ax, az, ar + 0.65);
      var pushX = 0.0, pushZ = 0.0;
      for (var h = 0; h < hits; h++) {
        final slotB = spatial.actorSlotAt(h);
        if (slotB == slotA || !spatial.actorActive(slotB)) {
          continue;
        }
        final by = spatial.actorY(slotB);
        if ((ay - by).abs() >= 1.75) {
          continue;
        }
        final bx = spatial.actorX(slotB),
            bz = spatial.actorZ(slotB),
            br = spatial.actorRadius(slotB);
        final sepDist = ar + br + 0.08;
        final dx = ax - bx, dz = az - bz;
        final distSq = dx * dx + dz * dz;
        if (distSq >= sepDist * sepDist) {
          continue;
        }
        double dirX, dirZ, dist;
        if (distSq < 1e-8) {
          final angle =
              slotA * 2.399963229728653 + slotB * 0.7548776662466927;
          dirX = math.cos(angle);
          dirZ = math.sin(angle);
          dist = 0.0;
        } else {
          dist = math.sqrt(distSq);
          dirX = dx / dist;
          dirZ = dz / dist;
        }
        final overlap = sepDist - dist;
        final speed = math.min(4.2, overlap * 6.5);
        pushX += dirX * speed * dt;
        pushZ += dirZ * speed * dt;
      }
      final pushMagSq = pushX * pushX + pushZ * pushZ;
      if (pushMagSq > maxStep * maxStep) {
        final scale = maxStep / math.sqrt(pushMagSq);
        pushX *= scale;
        pushZ *= scale;
      }
      _sepPush[slotA * 2] = pushX;
      _sepPush[slotA * 2 + 1] = pushZ;
    }

    for (var slot = 0; slot < total; slot++) {
      final px = _sepPush[slot * 2], pz = _sepPush[slot * 2 + 1];
      if (px * px + pz * pz < 1e-12) {
        continue;
      }
      final actor = _actorAtSlot(slot);
      var curX = actor.position.x,
          curY = actor.position.y,
          curZ = actor.position.z;
      var moved = false;
      if (px.abs() > 1e-9 && _traversableXZ(actor, curX + px, curY, curZ, false)) {
        curX += px;
        final floor = floorAtXZ(curX, curZ, curY);
        if (actor.grounded && (floor - curY).abs() <= .6) {
          curY = floor;
        }
        moved = true;
      }
      if (pz.abs() > 1e-9 && _traversableXZ(actor, curX, curY, curZ + pz, false)) {
        curZ += pz;
        final floor = floorAtXZ(curX, curZ, curY);
        if (actor.grounded && (floor - curY).abs() <= .6) {
          curY = floor;
        }
        moved = true;
      }
      if (moved) {
        actor.position = Vec3(curX, curY, curZ);
        spatial.updateActorPosition(slot, curX, curY, curZ);
      }
    }
  }

  double? obstacleHit(Vec3 origin, Vec3 direction, Obstacle obstacle) {
    final o = obstacle;
    if (o.kind == ObstacleKind.ramp) {
      // Clip a ray against five half-spaces of a triangular prism.
      final cy = math.cos(o.yaw), sy = math.sin(o.yaw);
      final x = origin.x - o.position.x, z = origin.z - o.position.z;
      final lx = x * cy - z * sy,
          ly = origin.y - o.position.y,
          lz = x * sy + z * cy;
      final dx = direction.x * cy - direction.z * sy,
          dy = direction.y,
          dz = direction.x * sy + direction.z * cy;
      var enter = 0.0, exit = double.infinity;
      final slope = o.size.y / o.size.z;
      for (var plane = 0; plane < 5; plane++) {
        final denominator = plane == 0
            ? dx
            : plane == 1
                ? -dx
                : plane == 2
                    ? -dy
                    : plane == 3
                        ? dz
                        : dy - slope * dz;
        final distance = plane == 0
            ? o.size.x / 2 - lx
            : plane == 1
                ? o.size.x / 2 + lx
                : plane == 2
                    ? ly
                    : plane == 3
                        ? o.size.z / 2 - lz
                        : o.size.y / 2 - ly + slope * lz;
        if (denominator.abs() < 1e-6) {
          if (distance < 0) {
            return null;
          }
        } else {
          final t = distance / denominator;
          if (denominator < 0) {
            enter = math.max(enter, t);
          } else {
            exit = math.min(exit, t);
          }
          if (enter > exit) {
            return null;
          }
        }
      }
      return exit < 0 ? null : enter;
    }
    final tree = o.kind == ObstacleKind.tree;
    final hit = rayBoxAt(
        origin,
        direction,
        o.position.x,
        o.position.y + o.size.y / 2,
        o.position.z,
        tree ? .8 : o.size.x,
        o.size.y,
        tree ? .8 : o.size.z,
        o.yaw);
    if (hit != null && o.doorway) {
      final p = origin + direction * hit;
      final local = (p - o.position).rotateY(-o.yaw);
      if (local.x.abs() < o.size.x * .22 &&
          local.y >= 0 &&
          local.y < o.size.y * .75) {
        return null;
      }
    }
    return hit;
  }

  bool hasClearLineOfSight(Vec3 eye, Vec3 targetEye) {
    final delta = targetEye - eye;
    final dist = delta.length;
    if (dist < .05) return true;
    final hit = raycastObstacles(eye, delta * (1 / dist), dist);
    return hit >= dist - .18;
  }

  /// Detects footstep surface under an actor: null = grass/earth, or wood/stone/metal.
  MaterialKind? surfaceMaterialAt(Vec3 point) {
    final candidates = spatial.query(obstacles, point.x, point.z);
    for (var i = 0; i < candidates; i++) {
      final o = spatial[i];
      if (o.kind == ObstacleKind.tree) continue;
      final local = (point - o.position).rotateY(-o.yaw);
      if (local.x.abs() <= o.size.x / 2 + .2 &&
          local.z.abs() <= o.size.z / 2 + .2) {
        final top = o.kind == ObstacleKind.ramp
            ? o.position.y + (local.z / o.size.z + .5) * o.size.y
            : o.position.y + o.size.y;
        if ((point.y - top).abs() < .35) {
          if (o.metal || o.visual == 5 || o.visual == 6) {
            return MaterialKind.metal;
          }
          if (o.stone || o.visual == 1) {
            return MaterialKind.stone;
          }
          return MaterialKind.wood;
        }
      }
    }
    if (horizontalDistance(point, WorldRegions.city) < 26) {
      return MaterialKind.stone;
    }
    if (horizontalDistance(point, WorldRegions.rifts) < 24) {
      return MaterialKind.metal;
    }
    return null;
  }

  Map<String, int> poiStructureCounts() {
    final counts = <String, int>{};
    for (var i = 0; i < IslandPois.centers.length; i++) {
      final center = IslandPois.centers[i];
      final radius = i >= 4 ? 38.0 : 24.0;
      var n = 0;
      for (final o in obstacles) {
        if (o.kind != ObstacleKind.tree &&
            o.kind != ObstacleKind.rock &&
            horizontalDistance(o.position, center) <= radius) {
          n++;
        }
      }
      counts[IslandPois.names[i]] = n;
    }
    return counts;
  }

  double raycastObstacles(Vec3 origin, Vec3 direction, double maxDistance) {
    var closest = maxDistance;
    for (final o in obstacles) {
      final hit = obstacleHit(origin, direction, o);
      if (hit != null && hit < closest) {
        closest = hit;
      }
    }
    if (direction.y < .1) {
      for (var t = .25; t < closest; t += .5) {
        if (origin.y + direction.y * t <=
            terrainHeight(
                origin.x + direction.x * t, origin.z + direction.z * t)) {
          var low = math.max(0.0, t - .5), high = t;
          for (var i = 0; i < 7; i++) {
            final mid = (low + high) / 2;
            if (origin.y + direction.y * mid <=
                terrainHeight(origin.x + direction.x * mid,
                    origin.z + direction.z * mid)) {
              high = mid;
            } else {
              low = mid;
            }
          }
          closest = high;
          break;
        }
      }
    }
    return closest;
  }
}
