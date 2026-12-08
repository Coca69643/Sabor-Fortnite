import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../controllers/game_controller.dart';
import '../entities/entities.dart';
import 'radar.dart';
import 'combat_feedback.dart';
import 'touch_controls.dart';

/// Touch controls stay in thumb zones; the shoulder/reticle corridor stays free.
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
            final p = game.world.player,
                seconds = game.world.stormCountdown.ceil();
            return FittedBox(
                child: SizedBox(
                    width: w,
                    height: h,
                    child: Stack(children: [
                      Positioned(
                          left: 16,
                          top: 12,
                          width: 168,
                          child: IgnorePointer(
                              child: Column(children: [
                            _StatBar(
                                icon: Icons.shield_outlined,
                                value: p.shield,
                                color: GameColors.blue),
                            const SizedBox(height: 4),
                            _StatBar(
                                icon: Icons.favorite_outline,
                                value: p.health,
                                color: GameColors.mint),
                          ]))),
                      Positioned(
                          top: 8,
                          left: w / 2 - 115,
                          width: 230,
                          height: 24,
                          child: IgnorePointer(
                              child: CustomPaint(painter: Compass(game)))),
                      Positioned(
                          top: 34,
                          left: w / 2 - 130,
                          width: 260,
                          child: IgnorePointer(
                              child: HudNotice(
                                  text:
                                      '${game.world.aliveBots + 1} vivos  •  ${game.eliminations} eliminações  •  ${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
                                  compact: true))),
                      Positioned(
                          right: 16,
                          top: 12,
                          width: 66,
                          height: 66,
                          child: IgnorePointer(
                              child: CustomPaint(painter: Radar(game)))),
                      Positioned(
                          right: 96,
                          top: 12,
                          child: TouchAction(
                              icon: Icons.pause,
                              label: 'PAUSAR',
                              size: 38,
                              onDown: onPause)),
                      Positioned(
                          left: 12,
                          bottom: 12,
                          child: VirtualJoystick(
                              onChanged: (v) => game.movement = v)),
                      Positioned(
                          left: 155,
                          bottom: 18,
                          child: TouchAction(
                              icon: Icons.directions_run,
                              label: 'CORRER',
                              size: 44,
                              active: game.sprint,
                              onDown: () {
                                game.sprint = !game.sprint;
                                game.hud.value++;
                              })),
                      Positioned(
                          right: 24,
                          bottom: 72,
                          child: TouchAction(
                              icon: game.building
                                  ? Icons.add_box_outlined
                                  : game.slot == WeaponSlot.pickaxe
                                      ? Icons.hardware
                                      : Icons.my_location,
                              label: game.building
                                  ? 'CONSTRUIR'
                                  : game.slot == WeaponSlot.pickaxe
                                      ? 'EXTRAIR'
                                      : 'ATIRAR',
                              size: 76,
                              primary: true,
                              onDown: () => game.firing = true,
                              onUp: () => game.firing = false)),
                      Positioned(
                          right: 116,
                          bottom: 20,
                          child: TouchAction(
                              icon: Icons.arrow_upward,
                              label: 'PULAR',
                              size: 48,
                              onDown: game.jump)),
                      Positioned(
                          right: 170,
                          bottom: 88,
                          child: TouchAction(
                              icon: Icons.refresh,
                              label: 'RECARREGAR',
                              size: 44,
                              onDown: game.reload)),
                      Positioned(
                          right: 108,
                          bottom: 150,
                          child: TouchAction(
                              icon: game.building
                                  ? Icons.sports_esports_outlined
                                  : Icons.construction,
                              label: game.building ? 'COMBATE' : 'CONSTRUIR',
                              size: 50,
                              active: game.building,
                              onDown: game.toggleMode)),
                      Positioned(
                          right: 24,
                          bottom: 176,
                          child: TouchAction(
                              icon: Icons.center_focus_strong,
                              label: 'MIRAR',
                              size: 52,
                              active: game.aiming,
                              onDown: game.toggleAim)),
                      Positioned(
                          left: w / 2 - 120,
                          bottom: 12,
                          width: 240,
                          child: Row(children: [
                            for (final slot in WeaponSlot.values)
                              Expanded(
                                  child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 2),
                                      child: _InventorySlot(
                                          game: game, slot: slot)))
                          ])),
                      if (game.healRemaining > 0)
                        Positioned(
                            left: w / 2 - 90,
                            bottom: 86,
                            width: 180,
                            child: IgnorePointer(
                                child: Column(children: [
                              Text('${game.healRemaining.toStringAsFixed(1)}s',
                                  style: const TextStyle(
                                      color: GameColors.ink, fontSize: 13)),
                              const SizedBox(height: 4),
                              LinearProgressIndicator(
                                  value: game.healProgress,
                                  minHeight: 5,
                                  color: GameColors.mint,
                                  backgroundColor: const Color(0x44304749)),
                            ]))),
                      if (p.gliding)
                        Positioned(
                            left: w / 2 - 90,
                            top: 112,
                            width: 180,
                            child: IgnorePointer(
                                child: HudNotice(
                                    text:
                                        '↓ ${(p.position.y - game.world.floorAt(p.position, p.position.y)).round()} m • PLANADOR',
                                    compact: true))),
                      // Small ammunition readout alongside the bar, NEVER over the character.
                      Positioned(
                          left: w / 2 - 115,
                          bottom: 60,
                          child: IgnorePointer(
                              child: Text(
                                  game.slot == WeaponSlot.pickaxe
                                      ? ''
                                      : game.slot == WeaponSlot.heal
                                          ? '${game.medkits} curas'
                                          : game.reloadRemaining > 0
                                              ? '↻ ${game.reloadRemaining.toStringAsFixed(1)}s'
                                              : '${game.magazine} / ${game.reserve}',
                                  style: const TextStyle(
                                      fontSize: 13,
                                      shadows: [
                                        Shadow(
                                            color: Colors.black, blurRadius: 3)
                                      ],
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700)))),
                      if (game.building) ...[
                        Positioned(
                            left: w / 2 - 140,
                            bottom: 68,
                            width: 280,
                            child: Row(children: [
                              for (final kind in BuildKind.values)
                                Expanded(
                                    child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 2),
                                        child: GameButton(
                                            label: const [
                                              'PAREDE',
                                              'RAMPA',
                                              'PISO'
                                            ][kind.index],
                                            compact: true,
                                            selected: game.buildKind == kind,
                                            onTap: () =>
                                                game.selectBuild(kind)))),
                              Expanded(
                                  child: GameButton(
                                      label: 'MAT.',
                                      compact: true,
                                      onTap: game.toggleMaterial)),
                            ])),
                        Positioned(
                            right: 210,
                            bottom: 47,
                            child: IgnorePointer(
                                child: Text(
                                    '${game.materialLabel.toLowerCase()} ${game.materials} / 20',
                                    style: const TextStyle(
                                        fontSize: 11, color: GameColors.ink)))),
                      ],
                      Positioned(
                          left: 16,
                          top: 65,
                          width: 180,
                          child: IgnorePointer(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                for (final e in game.killFeed)
                                  Text('${e.killer}  ›  ${e.victim}',
                                      style: const TextStyle(
                                          fontSize: 10,
                                          color: Colors.white,
                                          shadows: const [
                                            Shadow(
                                                color: Colors.black,
                                                blurRadius: 3)
                                          ]))
                              ]))),
                      Positioned(
                          left: w / 2 - 150,
                          top: 55,
                          width: 300,
                          child: IgnorePointer(
                              child: HudNotice(
                                  text: game.world.poiAt(p.position),
                                  compact: true))),
                      Positioned(
                          left: w / 2 - 170,
                          top: 78,
                          width: 340,
                          child: IgnorePointer(
                              child: HudNotice(
                                  text: game.outsideStorm
                                      ? 'FORA DA ZONA SEGURA'
                                      : game.message,
                                  warning: game.outsideStorm))),
                    ])));
          }));
}

class _InventorySlot extends StatelessWidget {
  const _InventorySlot({required this.game, required this.slot});
  final GameController game;
  final WeaponSlot slot;
  @override
  Widget build(BuildContext context) => Semantics(
      button: true,
      label: const [
        'Extrator',
        'Rifle',
        'Escopeta',
        'Sniper 3x',
        'Cura'
      ][slot.index],
      selected: game.slot == slot,
      child: GestureDetector(
          onTap: () => game.selectSlot(slot),
          child: Container(
              height: 44,
              decoration: BoxDecoration(
                  color: game.slot == slot
                      ? const Color(0xE6E9C96D)
                      : const Color(0xCCEDE8D6),
                  border: Border.all(color: const Color(0x6651654D)),
                  borderRadius: BorderRadius.circular(4)),
              child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                        const [
                          Icons.hardware,
                          Icons.bolt,
                          Icons.flash_on,
                          Icons.gps_fixed,
                          Icons.health_and_safety
                        ][slot.index],
                        size: 19,
                        color: GameColors.ink),
                    Text(
                        const [
                          'EXTR',
                          'RIFLE',
                          'ESCOP',
                          '3×',
                          'CURA'
                        ][slot.index],
                        style: const TextStyle(
                            fontSize: 8,
                            color: GameColors.ink,
                            fontWeight: FontWeight.w700))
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
        Icon(icon, size: 13, color: GameColors.ink),
        const SizedBox(width: 5),
        Expanded(
            child: LinearProgressIndicator(
                value: (value / 100).clamp(0.0, 1.0).toDouble(),
                color: color,
                backgroundColor: const Color(0x99F4EFDF),
                minHeight: 6)),
        const SizedBox(width: 4),
        SizedBox(
            width: 25,
            child: Text('${value.ceil()}',
                style: const TextStyle(
                    fontSize: 10,
                    color: GameColors.ink,
                    fontWeight: FontWeight.w700)))
      ]);
}

/// High contrast announcements stay readable over grass, sand and bright sky.
class HudNotice extends StatelessWidget {
  const HudNotice(
      {super.key,
      required this.text,
      this.compact = false,
      this.warning = false});
  final String text;
  final bool compact, warning;
  @override
  Widget build(BuildContext context) => text.isEmpty
      ? const SizedBox.shrink()
      : Container(
          padding:
              EdgeInsets.symmetric(horizontal: 10, vertical: compact ? 3 : 5),
          decoration: BoxDecoration(
              color: const Color(0xCF112E3B),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: const Color(0x3379D9E5))),
          child: Text(text,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: compact ? 11 : 12,
                  fontWeight: FontWeight.w700,
                  color: warning ? const Color(0xFFFFD294) : Colors.white,
                  shadows: const [
                    Shadow(
                        color: Colors.black87,
                        blurRadius: 2,
                        offset: Offset(0, 1))
                  ])));
}
