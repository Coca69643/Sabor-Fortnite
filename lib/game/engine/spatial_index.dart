import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:vector_math/vector_math_64.dart' as vm;
import '../entities/entities.dart';

/// Every structural edit invalidates the broad phase, including remove+add
/// with an unchanged length. Runtime geometry edits are infrequent, not per tick.
class ObstacleList extends ListBase<Obstacle> {
  final List<Obstacle> _items = [];
  int revision = 0;
  @override
  int get length => _items.length;
  @override
  set length(int value) {
    _items.length = value;
    revision++;
  }

  @override
  Obstacle operator [](int index) => _items[index];
  @override
  void operator []=(int index, Obstacle value) {
    _items[index] = value;
    revision++;
  }

  @override
  void add(Obstacle element) {
    _items.add(element);
    revision++;
  }

  @override
  void addAll(Iterable<Obstacle> iterable) {
    _items.addAll(iterable);
    revision++;
  }

  @override
  Obstacle removeAt(int index) {
    revision++;
    return _items.removeAt(index);
  }

  @override
  void clear() {
    _items.clear();
    revision++;
  }
}

/// Uniform 16m spatial hash with preallocated links, result IDs and stamps.
/// vm.Aabb3 is reused for exact broad-phase filtering, not constructed per query.
class SpatialIndex {
  static const capacity = 1024,
      side = 32,
      links = 16384,
      actorCapacity = 64,
      actorLinks = 512;
  final Int32List _heads = Int32List(side * side),
      _next = Int32List(links),
      _owners = Int32List(links),
      _ids = Int32List(capacity),
      _seen = Int32List(capacity),
      _actorHeads = Int32List(side * side),
      _actorNext = Int32List(actorLinks),
      _actorOwners = Int32List(actorLinks),
      _actorIds = Int32List(actorCapacity),
      _actorSeen = Int32List(actorCapacity);
  final Float64List _bounds = Float64List(capacity * 4),
      _actorData = Float64List(actorCapacity * 5),
      _actorIndexed = Float64List(actorCapacity * 4);
  final vm.Aabb3 _box = vm.Aabb3.minMax(vm.Vector3.zero(), vm.Vector3.zero()),
      _query = vm.Aabb3.minMax(vm.Vector3.zero(), vm.Vector3.zero());
  int _revision = -1, _stamp = 0, _actorStamp = 0, _actorTotal = -1;
  bool _overflow = false, _actorOverflow = false, _actorsDirty = true;
  late ObstacleList _source;
  int rebuilds = 0, count = 0, actorRebuilds = 0, actorCount = 0;

  Int32List get actorIdsBuffer => _actorIds;
  Float64List get actorDataBuffer => _actorData;
  int actorSlotAt(int index) => _actorOverflow ? index : _actorIds[index];
  double actorX(int slot) => _actorData[slot * 5];
  double actorY(int slot) => _actorData[slot * 5 + 1];
  double actorZ(int slot) => _actorData[slot * 5 + 2];
  double actorRadius(int slot) => _actorData[slot * 5 + 3];
  bool actorActive(int slot) => _actorData[slot * 5 + 4] > 0.5;
  int _cell(double p) => ((p + 256) / 16).floor().clamp(0, side - 1).toInt();
  Obstacle operator [](int index) => _source[_overflow ? index : _ids[index]];
  void _ensure(ObstacleList source) {
    if (_revision == source.revision && identical(source, _source)) {
      return;
    }
    _source = source;
    _revision = source.revision;
    rebuilds++;
    _heads.fillRange(0, _heads.length, -1);
    _overflow = source.length > capacity;
    if (_overflow) {
      return;
    }
    var used = 0;
    for (var i = 0; i < source.length; i++) {
      final o = source[i], c = math.cos(o.yaw).abs(), s = math.sin(o.yaw).abs();
      final ex = (c * o.size.x + s * o.size.z) * .5 + 1,
          ez = (s * o.size.x + c * o.size.z) * .5 + 1;
      final b = i * 4;
      _bounds[b] = o.position.x - ex;
      _bounds[b + 1] = o.position.z - ez;
      _bounds[b + 2] = o.position.x + ex;
      _bounds[b + 3] = o.position.z + ez;
      for (var z = _cell(_bounds[b + 1]); z <= _cell(_bounds[b + 3]); z++) {
        for (var x = _cell(_bounds[b]); x <= _cell(_bounds[b + 2]); x++) {
          if (used == links) {
            _overflow = true;
            return;
          }
          final cell = z * side + x;
          _owners[used] = i;
          _next[used] = _heads[cell];
          _heads[cell] = used++;
        }
      }
    }
  }

  int query(ObstacleList source, double x, double z) {
    // Short-circuit late field access on the first query.
    if (_revision < 0) {
      _source = source;
    }
    _ensure(source);
    if (_overflow) {
      count = source.length;
      return count;
    }
    _stamp++;
    if (_stamp == 0x7fffffff) {
      _seen.fillRange(0, _seen.length, 0);
      _stamp = 1;
    }
    count = 0;
    _query.min.setValues(x - 1, -10000, z - 1);
    _query.max.setValues(x + 1, 10000, z + 1);
    for (var cz = _cell(z - 1); cz <= _cell(z + 1); cz++) {
      for (var cx = _cell(x - 1); cx <= _cell(x + 1); cx++) {
        for (var entry = _heads[cz * side + cx];
            entry >= 0;
            entry = _next[entry]) {
          final i = _owners[entry];
          if (_seen[i] == _stamp) {
            continue;
          }
          _seen[i] = _stamp;
          final b = i * 4;
          _box.min.setValues(_bounds[b], -10000, _bounds[b + 1]);
          _box.max.setValues(_bounds[b + 2], 10000, _bounds[b + 3]);
          if (_box.intersectsWithAabb3(_query)) {
            _ids[count++] = i;
          }
        }
      }
    }
    return count;
  }

  int _insertActorCells(int slot, Actor actor, int used) {
    final active = actor.alive && !actor.gliding ? 1.0 : 0.0;
    final d = slot * 5, idx = slot * 4;
    final ax = actor.position.x,
        ay = actor.position.y,
        az = actor.position.z,
        ar = actor.bodyRadius;
    _actorData[d] = ax;
    _actorData[d + 1] = ay;
    _actorData[d + 2] = az;
    _actorData[d + 3] = ar;
    _actorData[d + 4] = active;
    _actorIndexed[idx] = ax;
    _actorIndexed[idx + 1] = az;
    _actorIndexed[idx + 2] = ar;
    _actorIndexed[idx + 3] = active;
    if (active < 0.5) {
      return used;
    }
    final pad = ar + 1.6;
    final z0 = _cell(az - pad),
        z1 = _cell(az + pad),
        x0 = _cell(ax - pad),
        x1 = _cell(ax + pad);
    for (var z = z0; z <= z1; z++) {
      for (var x = x0; x <= x1; x++) {
        if (used == actorLinks) {
          _actorOverflow = true;
          return used;
        }
        final cell = z * side + x;
        _actorOwners[used] = slot;
        _actorNext[used] = _actorHeads[cell];
        _actorHeads[cell] = used++;
      }
    }
    return used;
  }

  void rebuildActors(Actor player, List<Bot> bots) {
    final total = 1 + bots.length;
    _actorTotal = total;
    _actorsDirty = false;
    actorRebuilds++;
    _actorHeads.fillRange(0, _actorHeads.length, -1);
    _actorOverflow = total > actorCapacity;
    if (_actorOverflow) {
      return;
    }
    var used = _insertActorCells(0, player, 0);
    for (var i = 0; i < bots.length && !_actorOverflow; i++) {
      used = _insertActorCells(i + 1, bots[i], used);
    }
  }

  void updateActorPosition(int slot, double x, double y, double z) {
    if (slot < 0 || slot >= actorCapacity || _actorOverflow) {
      return;
    }
    final d = slot * 5, idx = slot * 4;
    _actorData[d] = x;
    _actorData[d + 1] = y;
    _actorData[d + 2] = z;
    if ((x - _actorIndexed[idx]).abs() > 1.2 ||
        (z - _actorIndexed[idx + 1]).abs() > 1.2) {
      _actorsDirty = true;
    }
  }

  bool _slotNeedsRebuild(int slot, Actor actor) {
    final idx = slot * 4, d = slot * 5;
    final active = actor.alive && !actor.gliding ? 1.0 : 0.0;
    final ax = actor.position.x,
        ay = actor.position.y,
        az = actor.position.z,
        ar = actor.bodyRadius;
    if ((active - _actorIndexed[idx + 3]).abs() > 0.1 ||
        (ar - _actorIndexed[idx + 2]).abs() > 1e-6 ||
        (ax - _actorIndexed[idx]).abs() > 1.2 ||
        (az - _actorIndexed[idx + 1]).abs() > 1.2) {
      return true;
    }
    _actorData[d] = ax;
    _actorData[d + 1] = ay;
    _actorData[d + 2] = az;
    return false;
  }

  void ensureActors(Actor player, List<Bot> bots) {
    final total = 1 + bots.length;
    if (_actorsDirty || _actorTotal != total) {
      rebuildActors(player, bots);
      return;
    }
    if (_actorOverflow) {
      return;
    }
    if (_slotNeedsRebuild(0, player)) {
      rebuildActors(player, bots);
      return;
    }
    for (var i = 0; i < bots.length; i++) {
      if (_slotNeedsRebuild(i + 1, bots[i])) {
        rebuildActors(player, bots);
        return;
      }
    }
  }

  int queryActors(
      Actor player, List<Bot> bots, double x, double z, double range) {
    ensureActors(player, bots);
    if (_actorOverflow) {
      actorCount = 1 + bots.length;
      return actorCount;
    }
    _actorStamp++;
    if (_actorStamp == 0x7fffffff) {
      _actorSeen.fillRange(0, _actorSeen.length, 0);
      _actorStamp = 1;
    }
    actorCount = 0;
    final z0 = _cell(z - range),
        z1 = _cell(z + range),
        x0 = _cell(x - range),
        x1 = _cell(x + range);
    for (var cz = z0; cz <= z1; cz++) {
      for (var cx = x0; cx <= x1; cx++) {
        for (var entry = _actorHeads[cz * side + cx];
            entry >= 0;
            entry = _actorNext[entry]) {
          final slot = _actorOwners[entry];
          if (_actorSeen[slot] == _actorStamp) {
            continue;
          }
          _actorSeen[slot] = _actorStamp;
          final d = slot * 5;
          if (_actorData[d + 4] < 0.5) {
            continue;
          }
          final reach = _actorData[d + 3] + range;
          if ((_actorData[d] - x).abs() <= reach &&
              (_actorData[d + 2] - z).abs() <= reach) {
            _actorIds[actorCount++] = slot;
          }
        }
      }
    }
    return actorCount;
  }
}
