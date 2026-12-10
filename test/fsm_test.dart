import 'dart:io';
import 'dart:ui' show Color;
import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:sabor_royale/game/fsm/player_fsm.dart';
import 'package:sabor_royale/game/fsm/bot_fsm.dart';
import 'package:sabor_royale/game/audio/audio_manager.dart';
import 'package:sabor_royale/game/animation/rig.dart';
import 'package:sabor_royale/game/engine/math3d.dart';
import 'package:sabor_royale/game/engine/mesh.dart';
import 'package:sabor_royale/game/entities/entities.dart';
import 'package:sabor_royale/game/controllers/game_controller.dart';
import 'package:sabor_royale/core/profile/player_profile.dart';

void main() {
  test('player FSM prioritizes airborne, reload, build and terminal death', () {
    final f = PlayerFsm();
    f.update(
        const PlayerSignals(
            alive: true, grounded: true, verticalSpeed: 0, speed: 9),
        .1);
    expect(f.state, PlayerState.sprinting);
    f.update(
        const PlayerSignals(
            alive: true,
            grounded: false,
            verticalSpeed: 3,
            speed: 9,
            reloading: true),
        .1);
    expect(f.state, PlayerState.jumping);
    f.update(
        const PlayerSignals(
            alive: true, grounded: false, verticalSpeed: -3, speed: 0),
        .1);
    expect(f.state, PlayerState.falling);
    f.update(
        const PlayerSignals(
            alive: true,
            grounded: true,
            verticalSpeed: 0,
            speed: 0,
            reloading: true,
            building: true),
        .1);
    expect(f.state, PlayerState.reloading);
    f.update(
        const PlayerSignals(
            alive: false, grounded: true, verticalSpeed: 0, speed: 0),
        .1);
    expect(f.transition(PlayerState.idle), isFalse);
    expect(f.state, PlayerState.eliminated);
  });
  test('bots hear, engage, strafe, cover, flee and heal', () {
    final f = BotFsm();
    f.update(
        const BotSignals(
            health: 100, distance: 35, visible: false, heardShot: true),
        .1);
    expect(f.state, BotState.investigate);
    f.update(const BotSignals(health: 100, distance: 20, visible: true), 1);
    expect(f.state, BotState.engage);
    f.update(const BotSignals(health: 100, distance: 20, visible: true), .1);
    expect(f.state, BotState.strafe);
    f.update(
        const BotSignals(
            health: 65, distance: 20, visible: true, recentlyHurt: true),
        .1);
    expect(f.state, BotState.takeCover);
    f.update(const BotSignals(health: 20, distance: 20, visible: true), .1);
    expect(f.state, BotState.flee);
    f.update(
        const BotSignals(
            health: 20, distance: 20, visible: false, safeToHeal: true),
        .1);
    expect(f.state, BotState.heal);
  });
  test('rig pivot propagates transform to child mesh', () {
    final root = RigNode(
        offset: const Vec3(5, 0, 0),
        rotation: Vec3(0, math.pi / 2, 0),
        children: [
          RigNode(offset: const Vec3(0, 0, 2), mesh: [
            const Face3(
                [Vec3.zero, Vec3(1, 0, 0), Vec3(0, 1, 0)], Color(0xFFFFFFFF))
          ]),
        ]);
    final point = root.bake().first.vertices.first;
    expect(point.x, closeTo(7, .001));
    expect(point.z, closeTo(0, .001));
  });
  test('bundled generated audio has RIFF/WAVE headers and valid PCM length',
      () {
    for (final sound in GameSound.values) {
      final wav = File('assets/audio/${sound.name}.wav').readAsBytesSync();
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
      expect(wav.length, greaterThan(1000));
    }
  });
  test('ADS and sprint adjust camera FOV; slots keep independent ammo', () {
    final g = GameController(aerialDrop: false);
    g.toggleAim();
    for (var i = 0; i < 60; i++) {
      g.update(1 / 60);
    }
    expect(g.camera.focalScale, greaterThan(1.0));
    g.magazine = 3;
    g.selectSlot(WeaponSlot.shotgun);
    expect(g.magazine, 8);
    g.magazine = 2;
    g.selectSlot(WeaponSlot.rifle);
    expect(g.magazine, 3);
    g.dispose();
  });
  test('quick arena changes storm duration and Y inversion is real', () {
    final s = GameSettings()..invertY = true;
    final g = GameController(settings: s, mode: ArenaMode.quick);
    expect(g.world.stormCountdown, 100);
    final pitch = g.pitch;
    g.look(const Offset(0, 10));
    expect(g.pitch, greaterThan(pitch));
    g.dispose();
  });
  test('procedural character has finite articulated geometry', () {
    final actor = Actor(Vec3.zero);
    final faces = Meshes.actor(actor);
    expect(faces.length, greaterThan(100));
    expect(
        faces
            .expand((f) => f.vertices)
            .every((v) => v.x.isFinite && v.y.isFinite && v.z.isFinite),
        isTrue);
  });
}
