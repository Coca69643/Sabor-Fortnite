import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../controllers/game_controller.dart';
import '../entities/entities.dart';
import '../engine/mesh.dart';
import 'radar.dart';
import 'combat_feedback.dart';
import 'touch_controls.dart';

class GameHud extends StatelessWidget {
  const GameHud({super.key, required this.game, required this.onPause});
  final GameController game;
  final VoidCallback onPause;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: game.hud,
      builder: (context, _) => LayoutBuilder(builder: (context, c) {
            final scale = math
                .min(c.maxHeight / 420, c.maxWidth / 780)
                .clamp(.5, 1.6)
                .toDouble();
            final w = c.maxWidth / scale, h = c.maxHeight / scale;
            final p = game.world.player;
            final seconds = game.world.stormCountdown.ceil();
            return FittedBox(
                child: SizedBox(
                    width: w,
                    height: h,
                    child: Stack(children: [
                      Positioned(
                          left: 18,
                          top: 12,
                          width: 205,
                          child: IgnorePointer(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                const Text('ZERIVOLT / SENTINELA',
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 2,
                                        shadows: [Shadow(blurRadius: 4)])),
                                const SizedBox(height: 7),
                                _StatBar(
                                    icon: Icons.shield_rounded,
                                    value: p.shield,
                                    color: GameColors.blue),
                                const SizedBox(height: 5),
                                _StatBar(
                                    icon: Icons.favorite,
                                    value: p.health,
                                    color: GameColors.mint),
                              ]))),
                      Positioned(
                          top: 10,
                          left: w / 2 - 140,
                          width: 280,
                          height: 28,
                          child: IgnorePointer(
                              child: CustomPaint(painter: Compass(game)))),
                      Positioned(
                        top: 43,
                        left: w / 2 - 140,
                        width: 280,
                        child: IgnorePointer(
                            child: BevelPanel(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 6),
                                child: FittedBox(
                                    child: Text(
                                        '${game.world.aliveBots + 1} VIVOS    /    ${game.eliminations} ELIMS    /    ◈ ${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, "0")}',
                                        style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 1))))),
                      ),
                      Positioned(
                          right: 18,
                          top: 12,
                          width: 88,
                          height: 88,
                          child: IgnorePointer(
                              child: CustomPaint(painter: Radar(game)))),
                      Positioned(
                          right: 120,
                          top: 12,
                          child: TouchAction(
                              icon: Icons.pause,
                              label: 'PAUSAR',
                              size: 36,
                              onDown: onPause)),
                      Positioned(
                          left: 18,
                          bottom: 28,
                          child: VirtualJoystick(
                              onChanged: (v) => game.movement = v)),
                      const Positioned(
                          left: 50,
                          bottom: 13,
                          child: IgnorePointer(
                              child: Text('MOVER', style: _tiny))),
                      Positioned(
                          left: 158,
                          bottom: 35,
                          child: TouchAction(
                              icon: Icons.fast_forward,
                              label: 'CORRER',
                              size: 44,
                              active: game.sprint,
                              onDown: () {
                                game.sprint = !game.sprint;
                                game.hud.value++;
                              })),
                      Positioned(
                          right: 22,
                          bottom: 52,
                          child: TouchAction(
                              icon: game.building
                                  ? Icons.add_box_outlined
                                  : Icons.my_location,
                              label: game.building
                                  ? 'CONSTRUIR'
                                  : game.slot == WeaponSlot.pickaxe
                                      ? 'EXTRAIR'
                                      : 'ATIRAR',
                              size: 78,
                              primary: true,
                              onDown: () => game.firing = true,
                              onUp: () => game.firing = false)),
                      Positioned(
                          right: 120,
                          bottom: 20,
                          child: TouchAction(
                              icon: Icons.keyboard_double_arrow_up,
                              label: 'PULAR',
                              size: 50,
                              onDown: game.jump)),
                      Positioned(
                          right: 122,
                          bottom: 100,
                          child: TouchAction(
                              icon: Icons.sync,
                              label: 'RECARREGAR',
                              size: 48,
                              onDown: game.reload)),
                      Positioned(
                          right: 26,
                          bottom: 176,
                          child: TouchAction(
                              icon: game.building
                                  ? Icons.sports_esports_outlined
                                  : Icons.construction,
                              label: game.building ? 'COMBATE' : 'CONSTRUIR',
                              size: 50,
                              active: game.building,
                              onDown: game.toggleMode)),
                      Positioned(
                          right: 122,
                          bottom: 178,
                          child: TouchAction(
                              icon: Icons.center_focus_strong,
                              label: 'MIRAR',
                              size: 44,
                              active: game.aiming,
                              onDown: game.toggleAim)),
                      Positioned(
                          left: w / 2 - 110,
                          bottom: 16,
                          width: 220,
                          child: Row(children: [
                            for (final slot in WeaponSlot.values)
                              Expanded(
                                  child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 2),
                                      child: _InventorySlot(
                                          game: game, slot: slot)))
                          ])),
                      Positioned(
                          left: w / 2 - 98,
                          bottom: 112,
                          width: 196,
                          child: IgnorePointer(
                              child: BevelPanel(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 5),
                                  child: FittedBox(
                                      child: Text(
                                          game.building
                                              ? '${game.materials} ${game.materialLabel} / 20 PEÇA'
                                              : game.slot == WeaponSlot.pickaxe
                                                  ? 'EXTRATOR • ALCANCE 3m'
                                                  : game.slot == WeaponSlot.heal
                                                      ? '${game.medkits} NÚCLEOS DE CURA'
                                                      : game.reloadRemaining > 0
                                                          ? 'RECARGA ${game.reloadRemaining.toStringAsFixed(1)}s'
                                                          : '${game.magazine} / ${game.reserve}  ${game.rarity.name.toUpperCase()}',
                                          style: TextStyle(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w700,
                                              color: Meshes.rarityColor(
                                                  game.rarity))))))),
                      Positioned(
                          left: w / 2 - 120,
                          bottom: 80,
                          width: 240,
                          child: IgnorePointer(
                              child: BevelPanel(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 4),
                                  child: Text(
                                      'MAD ${game.wood}   PED ${game.stone}   VOLT ${game.metal}',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.bold))))),
                      Positioned(
                          left: 18,
                          top: 105,
                          width: 210,
                          child: IgnorePointer(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                for (final e in game.killFeed)
                                  Text('${e.killer}  ›  ${e.victim}',
                                      style: const TextStyle(
                                          fontSize: 10,
                                          color: Colors.white70,
                                          shadows: [Shadow(blurRadius: 3)]))
                              ]))),
                      Positioned(
                          left: w / 2 - 140,
                          top: 104,
                          width: 280,
                          child: IgnorePointer(
                              child: Text(
                                  game.world.poiAt(game.world.player.position),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                      color: Colors.white60,
                                      fontSize: 10,
                                      letterSpacing: 2)))),
                      if (game.building)
                        Positioned(
                            left: w / 2 - 160,
                            bottom: 158,
                            width: 320,
                            child: Row(children: [
                              Expanded(
                                  child: GameButton(
                                      label: 'PAREDE',
                                      compact: true,
                                      selected:
                                          game.buildKind == BuildKind.wall,
                                      onTap: () =>
                                          game.selectBuild(BuildKind.wall))),
                              const SizedBox(width: 4),
                              Expanded(
                                  child: GameButton(
                                      label: 'RAMPA',
                                      compact: true,
                                      selected:
                                          game.buildKind == BuildKind.ramp,
                                      onTap: () =>
                                          game.selectBuild(BuildKind.ramp))),
                              const SizedBox(width: 4),
                              Expanded(
                                  child: GameButton(
                                      label: 'PISO',
                                      compact: true,
                                      selected:
                                          game.buildKind == BuildKind.floor,
                                      onTap: () =>
                                          game.selectBuild(BuildKind.floor))),
                              const SizedBox(width: 4),
                              Expanded(
                                  child: GameButton(
                                      label: 'MAT.',
                                      compact: true,
                                      onTap: game.toggleMaterial)),
                            ])),
                      Positioned(
                          left: w / 2 - 165,
                          top: 83,
                          width: 330,
                          child: IgnorePointer(
                              child: Text(
                                  game.outsideStorm
                                      ? 'TEMPESTADE! BUSQUE A ZONA SEGURA'
                                      : game.message,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: game.outsideStorm
                                          ? const Color(0xFFFFA9B2)
                                          : Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      shadows: const [
                                        Shadow(
                                            blurRadius: 6,
                                            color: Colors.black87)
                                      ])))),
                    ])));
          }));
}

const _tiny = TextStyle(
    fontSize: 9,
    fontWeight: FontWeight.w700,
    letterSpacing: 1,
    color: Colors.white70,
    shadows: [Shadow(blurRadius: 3)]);

class _InventorySlot extends StatelessWidget {
  const _InventorySlot({required this.game, required this.slot});
  final GameController game;
  final WeaponSlot slot;
  @override
  Widget build(BuildContext context) => Semantics(
      button: true,
      label: const ['Picareta', 'Rifle', 'Escopeta', 'Cura'][slot.index],
      child: GestureDetector(
          onTap: () => game.selectSlot(slot),
          child: BevelPanel(
              padding: const EdgeInsets.symmetric(vertical: 5),
              color: game.slot == slot
                  ? const Color(0xDD367995)
                  : GameColors.panel,
              child: Column(children: [
                Icon(
                    const [
                      Icons.hardware,
                      Icons.bolt,
                      Icons.flash_on,
                      Icons.health_and_safety
                    ][slot.index],
                    size: 21,
                    color: slot == WeaponSlot.heal
                        ? GameColors.mint
                        : slot == WeaponSlot.pickaxe
                            ? Colors.white70
                            : Meshes.rarityColor(game.rarity)),
                Text(const ['EXTR', 'RIFLE', 'ESCOP', 'CURA'][slot.index],
                    style: const TextStyle(
                        fontSize: 8,
                        fontWeight: FontWeight.w700,
                        letterSpacing: .5))
              ]))));
}

class _StatBar extends StatelessWidget {
  const _StatBar(
      {required this.icon, required this.value, required this.color});
  final IconData icon;
  final double value;
  final Color color;
  @override
  Widget build(BuildContext context) => Row(children: [
        Icon(icon, color: color, size: 14),
        const SizedBox(width: 6),
        Expanded(
            child: ClipPath(
                clipper: const BevelClip(cut: 3),
                child: SizedBox(
                    height: 10,
                    child: Stack(children: [
                      Container(color: const Color(0xC0223554)),
                      FractionallySizedBox(
                          widthFactor: (value / 100).clamp(0.0, 1.0).toDouble(),
                          child: Container(color: color)),
                    ])))),
        const SizedBox(width: 5),
        SizedBox(
            width: 28,
            child: FittedBox(
                child: Text('${value.ceil()}',
                    style: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.w700))))
      ]);
}
