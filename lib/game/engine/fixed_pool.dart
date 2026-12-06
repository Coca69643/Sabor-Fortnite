import 'dart:collection';

/// Fixed backing storage; recycling swaps references, never grows a List.
/// Saturation drops a new effect/projectile rather than allocating a fallback.
class FixedPool<T> extends ListBase<T> {
  FixedPool(int capacity, T Function(int) factory)
      : _items = List<T>.generate(capacity, factory, growable: false);
  final List<T> _items;
  int _count = 0, dropped = 0;
  int get capacity => _items.length;
  T? acquire() {
    if (_count == capacity) {
      dropped++;
      return null;
    }
    return _items[_count++];
  }

  @override
  int get length => _count;
  @override
  set length(int value) {
    if (value < 0 || value > _count) {
      throw RangeError.range(value, 0, _count);
    }
    _count = value;
  }

  @override
  T operator [](int i) {
    RangeError.checkValidIndex(i, this);
    return _items[i];
  }

  @override
  void operator []=(int i, T value) {
    RangeError.checkValidIndex(i, this);
    _items[i] = value;
  }

  @override
  T removeAt(int index) {
    RangeError.checkValidIndex(index, this);
    final old = _items[index];
    _count--;
    _items[index] = _items[_count];
    _items[_count] = old;
    return old;
  }

  @override
  void clear() {
    _count = 0;
  }
}
