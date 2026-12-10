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
  static const capacity = 1024, side = 32, links = 16384;
  final Int32List _heads = Int32List(side * side),
      _next = Int32List(links),
      _owners = Int32List(links),
      _ids = Int32List(capacity),
      _seen = Int32List(capacity);
  final Float64List _bounds = Float64List(capacity * 4);
  final vm.Aabb3 _box = vm.Aabb3.minMax(vm.Vector3.zero(), vm.Vector3.zero()),
      _query = vm.Aabb3.minMax(vm.Vector3.zero(), vm.Vector3.zero());
  int _revision = -1, _stamp = 0;
  bool _overflow = false;
  late ObstacleList _source;
  int rebuilds = 0, count = 0;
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
}
