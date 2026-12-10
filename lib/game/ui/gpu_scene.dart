import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../controllers/game_controller.dart';
import '../../core/profile/player_profile.dart';
import '../entities/entities.dart';
import '../engine/math3d.dart';

/// Bounded scene-state transport, not a geometry/projection buffer. Meshes,
/// indices, textures, transforms, clipping and depth live in native GLES.
class GpuScenePacket {
  static const capacity = 16384, header = 24, actorStride = 16;
  final Float32List values = Float32List(capacity);
  late final Uint8List bytes = Uint8List.view(values.buffer);
  int length = header;
  final Actor _lobby = Actor(Vec3.zero);

  void write(GameController? game, double time, double lobbyYaw,
      {Appearance? appearance, int previewKind = -1}) {
    values.fillRange(0, header, 0);
    values[0] = 2107;
    values[1] = game?.world.elapsed ?? time;
    values[2] =
        game == null ? 1 : game.quality.level(game.settings.quality).toDouble();
    length = header;
    if (game == null) {
      values[3] = 0;
      values[4] = 1.5;
      values[5] = previewKind == 3 ? 3.0 : 4.4;
      values[6] = math.pi;
      values[7] = -.06;
      values[8] = .95;
      values[9] = 1;
      values[17] = 1;
      values[18] = previewKind + 1.0;
      values[19] = (appearance?.emote ?? 0) + 1.0;
      values[20] = previewKind == 4 ? 1 : 0;
      if (appearance != null) {
        _lobby.appearance = appearance;
      }
      _lobby.position = Vec3(0, previewKind >= 0 ? 0.45 : 0, 0);
      _lobby.yaw = lobbyYaw;
      _lobby.legsYaw = lobbyYaw;
      _lobby.weapon = previewKind == 2 ? WeaponSlot.pickaxe : WeaponSlot.rifle;
      _lobby.pose.breath = math.sin(time * 2.3) * .018;
      _actor(_lobby, time);
      return;
    }
    final cam = game.camera;
    values[3] = cam.position.x;
    values[4] = cam.position.y;
    values[5] = cam.position.z;
    values[6] = cam.yaw;
    values[7] = cam.pitch;
    values[8] = cam.focalScale;
    values[15] = game.paused ? 1 : 0;
    _actor(game.world.player, time);
    var actors = 1;
    for (final bot in game.world.bots) {
      if (!bot.alive || actors >= 9) {
        continue;
      }
      _actor(bot, time);
      actors++;
    }
    values[9] = actors.toDouble();
    var obstacles = 0;
    for (final o in game.world.obstacles) {
      if (obstacles >= 768) {
        break;
      }
      _obstacle(o, game.structureShake(o));
      obstacles++;
    }
    for (var i = 0; i < game.fallingStructures.length && obstacles < 767; i++) {
      final falling = game.fallingStructures[i];
      _obstacle(falling.source!, 0);
      values[length - 11] = falling.y;
      obstacles++;
    }
    if (game.building && obstacles < 768) {
      _obstacle(game.buildPreview, 0);
      values[length - 4] = 2; // Preview, never collidable on native side.
      values[16] = game.validBuild ? 1 : -1;
      obstacles++;
    }
    values[10] = obstacles.toDouble();
    var loot = 0;
    for (final item in game.world.loot) {
      if (item.collected || loot >= 96) {
        continue;
      }
      values[length++] = item.position.x;
      values[length++] = item.position.y;
      values[length++] = item.position.z;
      values[length++] = item.kind.index.toDouble();
      values[length++] = item.rarity.index.toDouble();
      values[length++] = item.openedAt;
      loot++;
    }
    values[11] = loot.toDouble();
    final particles = game.effects.particles;
    values[12] = particles.length.toDouble();
    for (var i = 0; i < particles.length; i++) {
      final p = particles[i];
      values[length++] = p.position.x;
      values[length++] = p.position.y;
      values[length++] = p.position.z;
      values[length++] = p.size;
      values[length++] = p.life;
      values[length++] = 0;
    }
    final tracers = game.world.tracers;
    values[13] = tracers.length.toDouble();
    for (var i = 0; i < tracers.length; i++) {
      final t = tracers[i];
      values[length++] = t.start.x;
      values[length++] = t.start.y;
      values[length++] = t.start.z;
      values[length++] = t.end.x;
      values[length++] = t.end.y;
      values[length++] = t.end.z;
    }
    assert(length <= capacity);
  }

  void _actor(Actor a, double time) {
    values[length++] = a.position.x;
    values[length++] = a.position.y;
    values[length++] = a.position.z;
    values[length++] = a.yaw;
    values[length++] = a.legsYaw;
    values[length++] = a.pose.stride;
    values[length++] = a.pose.gait;
    values[length++] = a.pose.crouch;
    values[length++] = a.pose.recoil;
    values[length++] = a.skydiving
        ? 2
        : a.gliding
            ? 1
            : 0;
    values[length++] = a.alive ? 1 : 0;
    values[length++] = a.weapon.index.toDouble();
    values[length++] = a.pose.breath;
    values[length++] = a.fsm.hfsm.action.state.index * 2.0 + a.pose.reload;
    values[length++] = a.grounded ? 1 : 0;
    values[length++] = (a.appearance.skin +
            a.appearance.backpack * 4 +
            a.appearance.weapon * 16 +
            (a.outfit + 1) * 64 +
            a.appearance.extractor * 1024)
        .toDouble();
  }

  void _obstacle(Obstacle o, double shake) {
    values[length++] = o.position.x;
    values[length++] = o.position.y;
    values[length++] = o.position.z;
    values[length++] = o.size.x;
    values[length++] = o.size.y;
    values[length++] = o.size.z;
    values[length++] = o.yaw;
    values[length++] = (o.kind.index + o.visual * 8).toDouble();
    values[length++] = o.built ? 1 : 0;
    values[length++] = o.stone ? 1 : 0;
    values[length++] = o.metal ? 1 : 0;
    values[length++] = shake;
  }
}

/// Android-only native EGL texture. At most one method-channel packet is in
/// flight; pause/dispose halt both tickers and native work. No CPU 3D fallback.
class GpuScene extends StatefulWidget {
  const GpuScene(
      {super.key,
      this.game,
      this.lobbyYaw = 0,
      this.onReady,
      this.appearance,
      this.previewKind = -1});
  final GameController? game;
  final double lobbyYaw;
  final VoidCallback? onReady;
  final Appearance? appearance;
  final int previewKind;
  @override
  State<GpuScene> createState() => _GpuSceneState();
}

class _GpuSceneState extends State<GpuScene>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _channel = MethodChannel('timberfall/gpu');
  final _packet = GpuScenePacket();
  late final Ticker _ticker;
  int? _texture;
  bool _creating = false, _busy = false, _suspended = false;
  double _last = -1;
  String? _error;
  Size _size = Size.zero;
  double _pixelRatio = 1;
  final _lobbyClock = Stopwatch()..start();
  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = createTicker((elapsed) {
      final t = elapsed.inMicroseconds / 1e6;
      final rate = widget.game != null &&
              widget.game!.quality.level(widget.game!.settings.quality) == 2
          ? 30
          : 60;
      if (t - _last < 1 / rate - .001 ||
          _busy ||
          _suspended ||
          _texture == null ||
          _error != null) {
        return;
      }
      _last = t;
      unawaited(_send());
    })
      ..start();
  }

  Future<void> _create(Size size) async {
    if (_creating || _texture != null || !_android || _error != null) {
      return;
    }
    _creating = true;
    try {
      final id = await _channel.invokeMethod<int>('create', {
        'width': (size.width * _pixelRatio).round(),
        'height': (size.height * _pixelRatio).round(),
        'lobby': widget.game == null,
        'benchmark': const bool.fromEnvironment('GPU_BENCHMARK'),
      });
      if (id == null) {
        throw StateError('Native texture unavailable');
      }
      if (!mounted) {
        await _channel.invokeMethod<void>('dispose', id);
        return;
      }
      setState(() => _texture = id);
      widget.onReady?.call();
      if (_suspended) {
        await _channel.invokeMethod<void>('pause', {'id': id, 'paused': true});
      }
    } on PlatformException catch (e) {
      if (mounted) {
        setState(() => _error = e.message ?? e.code);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
      }
    } finally {
      _creating = false;
    }
  }

  Future<void> _send() async {
    _busy = true;
    try {
      _packet.write(
          widget.game, _lobbyClock.elapsedMicroseconds / 1e6, widget.lobbyYaw,
          appearance: widget.appearance, previewKind: widget.previewKind);
      // Codec copies are bounded (64 KiB), explicitly not an allocation-free FFI.
      await _channel.invokeMethod<void>('frame', {
        'id': _texture,
        'data': _packet.bytes,
        'width': (_size.width * _pixelRatio).round(),
        'height': (_size.height * _pixelRatio).round(),
      });
    } on PlatformException catch (e) {
      widget.game?.setPaused(true);
      if (mounted) {
        setState(() => _error = e.message ?? e.code);
      }
    } catch (e) {
      widget.game?.setPaused(true);
      if (mounted) {
        setState(() => _error = e.toString());
      }
    } finally {
      _busy = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Inactive can still be visible (focus/IME/system overlays). Stop input in
    // GameScreen, but keep producing the visible texture until actually hidden.
    _suspended = state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached;
    if (_texture != null) {
      unawaited(_channel
          .invokeMethod<void>('pause', {'id': _texture, 'paused': _suspended}));
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        _pixelRatio = MediaQuery.devicePixelRatioOf(context);
        _size = Size(c.maxWidth, c.maxHeight);
        if (_size.width > 0 && _size.height > 0) {
          unawaited(_create(_size));
        }
        if (!_android) {
          return const ColoredBox(
              color: Color(0xff94b3b0),
              child: Center(child: Text('Cena 3D disponível no Android')));
        }
        if (_error != null) {
          return ColoredBox(
              color: const Color(0xff293f39),
              child: Center(
                  child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                    'Não foi possível iniciar a GPU.\n$_error\nSaia da partida e tente novamente.',
                    textAlign: TextAlign.center),
              )));
        }
        return _texture == null
            ? const ColoredBox(
                color: Color(0xff94b3b0),
                child: Center(child: CircularProgressIndicator()))
            : Texture(textureId: _texture!, filterQuality: FilterQuality.low);
      });

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _lobbyClock.stop();
    if (_texture != null) {
      unawaited(_channel.invokeMethod<void>('dispose', _texture));
    }
    super.dispose();
  }
}
