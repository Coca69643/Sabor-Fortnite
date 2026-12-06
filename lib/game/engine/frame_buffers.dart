import 'dart:typed_data';
import 'dart:ui' as ui;
import 'culling.dart';
import 'mesh_buffer.dart';
import 'render_resources.dart';

/// Fixed-capacity clipping, projection and visible triangle arena. Reset means
/// changing counters, never allocating a triangle/list/Offset/Vec3.
class FrameBuffers {
  FrameBuffers({this.capacity = 16384})
      : xy = Float32List(capacity * 6),
        uv = Float32List(capacity * 6),
        colors = Uint32List(capacity * 3),
        depth = Float32List(capacity),
        order = Uint16List(capacity),
        material = Uint8List(capacity);
  final int capacity;
  final Float32List xy, uv, depth;
  final Uint32List colors;
  final Uint16List order;
  final Uint8List material;
  final Float64List _input = Float64List(18), _clip = Float64List(24);
  int count = 0, overflow = 0;
  void reset() {
    count = 0;
    overflow = 0;
  }

  void project(MeshBuffer mesh, CullPipeline c, double width, double height,
      double focal,
      {double dx = 0, double dy = 0, double dz = 0, double scale = 1}) {
    for (var t = 0; t < mesh.count; t++) {
      final a = t * 9, n = t * 3;
      if (mesh.twoSided[t] == 0 &&
          !c.facing(
              mesh.xyz[a] * scale + dx,
              mesh.xyz[a + 1] + dy,
              mesh.xyz[a + 2] * scale + dz,
              mesh.normals[n],
              mesh.normals[n + 1],
              mesh.normals[n + 2])) {
        continue;
      }
      for (var k = 0; k < 3; k++) {
        final s = a + k * 3, p = k * 6, tex = t * 6 + k * 2;
        final x = mesh.xyz[s] * scale + dx - c.x,
            y = mesh.xyz[s + 1] + dy - c.y,
            z = mesh.xyz[s + 2] * scale + dz - c.z;
        final vz = x * c.sy + z * c.cy;
        _input[p] = x * c.cy - z * c.sy;
        _input[p + 1] = y * c.cp - vz * c.sp;
        _input[p + 2] = y * c.sp + vz * c.cp;
        _input[p + 3] = mesh.uv[tex];
        _input[p + 4] = mesh.uv[tex + 1];
        _input[p + 5] = mesh.colors[t * 3 + k].toDouble();
      }
      var length = 0;
      for (var k = 0; k < 3; k++) {
        final p = k * 6, q = ((k + 1) % 3) * 6;
        final za = _input[p + 2], zb = _input[q + 2];
        if (za >= CullPipeline.near) {
          for (var j = 0; j < 6; j++) {
            _clip[length * 6 + j] = _input[p + j];
          }
          length++;
        }
        if ((za >= CullPipeline.near) != (zb >= CullPipeline.near)) {
          final f = (CullPipeline.near - za) / (zb - za);
          for (var j = 0; j < 5; j++) {
            _clip[length * 6 + j] =
                _input[p + j] + (_input[q + j] - _input[p + j]) * f;
          }
          // Lighting colors use nearest endpoint at the clip, avoiding color bit interpolation.
          _clip[length * 6 + 5] = _input[p + 5];
          length++;
        }
      }
      for (var k = 1; k < length - 1; k++) {
        if (count >= capacity) {
          overflow++;
          break;
        }
        var average = 0.0;
        for (var j = 0; j < 3; j++) {
          final p = (j == 0
                  ? 0
                  : j == 1
                      ? k
                      : k + 1) *
              6;
          final z = _clip[p + 2], index = count * 6 + j * 2;
          xy[index] = width * .5 + _clip[p] * focal / z;
          xy[index + 1] = height * .5 - _clip[p + 1] * focal / z;
          uv[index] = _clip[p + 3];
          uv[index + 1] = _clip[p + 4];
          colors[count * 3 + j] = _clip[p + 5].toInt();
          average += z;
        }
        material[count] = mesh.materials[t];
        depth[count] = average / 3;
        order[count] = count;
        count++;
        c.projected++;
      }
    }
  }

  void sort() {
    if (count > 1) _sort(0, count - 1);
  }

  void _sort(int left, int right) {
    var i = left, j = right;
    final pivot = depth[order[(left + right) >> 1]];
    while (i <= j) {
      while (depth[order[i]] > pivot) {
        i++;
      }
      while (depth[order[j]] < pivot) {
        j--;
      }
      if (i <= j) {
        final v = order[i];
        order[i] = order[j];
        order[j] = v;
        i++;
        j--;
      }
    }
    if (left < j) _sort(left, j);
    if (i < right) _sort(i, right);
  }
}

/// Reusable upload page. Flutter owns an immutable native Vertices object for
/// each submission: this API allocation cannot be eliminated by TypedData.
/// The padded unused triangles are degenerate; no per-frame sublist views.
class UploadPage {
  UploadPage() {
    _smallXY = Float32List.view(xy.buffer, 0, 32 * 6);
    _smallUV = Float32List.view(uv.buffer, 0, 32 * 6);
    _smallColors = Int32List.view(rgba.buffer, 0, 32 * 3);
    _smallIndices = Uint16List.view(indices.buffer, 0, 32 * 3);
    colors = rgba.buffer.asUint32List();
  }
  late final Float32List _smallXY, _smallUV;
  late final Int32List _smallColors;
  late final Uint16List _smallIndices;
  static const triangles = 256;
  final Float32List xy = Float32List(triangles * 6),
      uv = Float32List(triangles * 6);
  final Int32List rgba = Int32List(triangles * 3);
  final Uint16List indices = Uint16List.fromList(
      List<int>.generate(triangles * 3, (i) => i, growable: false));
  late final Uint32List colors;
  final ui.Paint paint = ui.Paint()
    ..filterQuality = ui.FilterQuality.low
    ..isAntiAlias = false;
  int used = 0, active = -1, drawCalls = 0;
  void add(FrameBuffers source, int t, ui.Canvas canvas,
      RenderResources? resources) {
    final mat = source.material[t];
    if (active != mat || used == triangles) {
      flush(canvas, resources);
      active = mat;
    }
    final a = t * 6, b = used * 6;
    for (var i = 0; i < 6; i++) {
      xy[b + i] = source.xy[a + i];
      uv[b + i] = source.uv[a + i];
    }
    for (var i = 0; i < 3; i++) {
      colors[used * 3 + i] = source.colors[t * 3 + i];
    }
    used++;
  }

  void flush(ui.Canvas canvas, RenderResources? resources) {
    if (used == 0) return;
    final short = used <= 32;
    final limit = short ? 32 : triangles;
    xy.fillRange(used * 6, limit * 6, 0);
    colors.fillRange(used * 3, limit * 3, 0);
    paint.shader = resources?.shader(SurfaceMaterial.values[active]);
    final vertices = ui.Vertices.raw(
        ui.VertexMode.triangles, short ? _smallXY : xy,
        textureCoordinates: short ? _smallUV : uv,
        colors: short ? _smallColors : rgba,
        indices: short ? _smallIndices : indices);
    canvas.drawVertices(vertices, ui.BlendMode.modulate, paint);
    vertices.dispose();
    drawCalls++;
    used = 0;
  }

  void draw(FrameBuffers source, ui.Canvas canvas, RenderResources? resources) {
    source.sort();
    for (var i = 0; i < source.count; i++) {
      add(source, source.order[i], canvas, resources);
    }
    flush(canvas, resources);
  }
}
