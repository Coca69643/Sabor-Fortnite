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
            final userScale = game.settings.hudScale.clamp(0.85, 1.15);
            final w = c.maxWidth / scale, h = c.maxHeight / scale;
            final thumb = math.max(52.0 * userScale, 44 / scale);
            final fire = math.max(76.0 * userScale, 44 / scale);
            final aux = math.max(44.0 * userScale, 44 / scale);
            final fireBottom = thumb + 24;
            final innerRight = 36 + fire / 2 + thumb / 2;
            final inventoryWidth = math.max(240.0, 240 / scale);
            final inventoryHeight = math.max(44.0, 48 / scale);
            final leftHand = game.settings.leftHanded;
            final p = game.world.player,
                seconds = game.world.stormCountdown.ceil();
            final interactLoot =
                !game.settings.autoPickup ? game.nearbyInteractableLoot : null;

            Positioned sideAction({
              required double offset,
              required double bottom,
              required Widget child,
            }) =>
                leftHand
                    ? Positioned(left: offset, bottom: bottom, child: child)
                    : Positioned(right: offset, bottom: bottom, child: child);

            return Opacity(
                opacity: game.settings.hudOpacity.clamp(0.45, 1.0),
                child: FittedBox(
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
                          // Always-visible wood / stone / metal icon counters.
                          Positioned(
                              right: 16,
                              top: 82,
                              child: IgnorePointer(
                                  child: _MaterialCounters(game: game))),
                          Positioned(
                              right: 96,
                              top: 12,
                              child: TouchAction(
                                  icon: Icons.pause,
                                  label: 'PAUSAR',
                                  size: 38,
                                  onDown: onPause)),
                          Positioned(
                              left: leftHand ? null : 12,
                              right: leftHand ? 12 : null,
                              bottom: 12,
                              child: VirtualJoystick(
                                  autoRun: game.autoRun,
                                  onDoubleTap: game.toggleAutoRun,
                                  onChanged: (v) => game.movement = v)),
                          Positioned(
                              left: leftHand ? null : 155,
                              right: leftHand ? 155 : null,
                              bottom: 18,
                              child: TouchAction(
                                  icon: Icons.directions_run,
                                  label: 'CORRER',
                                  size: 44,
                                  active: game.sprint || game.autoRun,
                                  onDown: () {
                                    game.sprint = !game.sprint;
                                    if (!game.sprint) game.autoRun = false;
                                    game.hud.value++;
                                  })),
                          sideAction(
                              offset: 24,
                              bottom: fireBottom,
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
                                  size: fire,
                                  primary: true,
                                  onDown: () => game.firing = true,
                                  onUp: () => game.firing = false)),
                          sideAction(
                              offset: innerRight,
                              bottom: 16,
                              child: TouchAction(
                                  icon: Icons.arrow_upward,
                                  label: 'PULAR',
                                  size: thumb,
                                  onDown: game.jump)),
                          sideAction(
                              offset: 24 + (fire - aux) / 2,
                              bottom: 16,
                              child: TouchAction(
                                  icon: Icons.airline_seat_legroom_reduced,
                                  label: 'AGACHAR',
                                  size: aux,
                                  active: game.crouching,
                                  onDown: game.toggleCrouch)),
                          sideAction(
                              offset: 24 + fire / 2 + 2 * (thumb + 12) - aux / 2,
                              bottom: fireBottom + fire / 2 - aux / 2,
                              child: TouchAction(
                                  icon: Icons.refresh,
                                  label: 'RECARREGAR',
                                  size: aux,
                                  onDown: game.reload)),
                          sideAction(
                              offset: innerRight,
                              bottom: fireBottom + fire + 8,
                              child: TouchAction(
                                  icon: game.building
                                      ? Icons.sports_esports_outlined
                                      : Icons.construction,
                                  label:
                                      game.building ? 'COMBATE' : 'CONSTRUIR',
                                  size: thumb,
                                  active: game.building,
                                  onDown: game.toggleMode)),
                          sideAction(
                              offset: 24 + (fire - thumb) / 2,
                              bottom: fireBottom + fire + 8,
                              child: TouchAction(
                                  icon: Icons.center_focus_strong,
                                  label: 'MIRAR',
                                  size: thumb,
                                  active: game.aiming,
                                  onDown: game.toggleAim)),
                          Positioned(
                              left: w / 2 - inventoryWidth / 2,
                              bottom: 12,
                              width: inventoryWidth,
                              child: Row(children: [
                                for (final slot in WeaponSlot.values)
                                  Expanded(
                                      child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 2),
                                          child: _InventorySlot(
                                              game: game,
                                              slot: slot,
                                              scale: scale)))
                              ])),
                          if (interactLoot != null)
                            Positioned(
                                left: w / 2 + 22,
                                bottom: inventoryHeight + 16,
                                width: 108,
                                child: GameButton(
                                    label: 'COLETAR',
                                    compact: true,
                                    primary: true,
                                    onTap: game.interact)),
                          if (game.healRemaining > 0)
                            Positioned(
                                left: w / 2 - 90,
                                bottom: inventoryHeight + 44,
                                width: 180,
                                child: IgnorePointer(
                                    child: Column(children: [
                                  Text(
                                      '${game.healRemaining.toStringAsFixed(1)}s',
                                      style: const TextStyle(
                                          color: GameColors.ink, fontSize: 13)),
                                  const SizedBox(height: 4),
                                  LinearProgressIndicator(
                                      value: game.healProgress,
                                      minHeight: 5,
                                      color: GameColors.mint,
                                      backgroundColor:
                                          const Color(0x44304749)),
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
                          if (!game.building)
                            Positioned(
                                left: w / 2 - 115,
                                bottom: inventoryHeight + 20,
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
                                                  color: Colors.black,
                                                  blurRadius: 3)
                                            ],
                                            color: Colors.white,
                                            fontWeight: FontWeight.w700)))),
                          if (game.building) ...[
                            Positioned(
                                left: w / 2 - 190,
                                bottom: inventoryHeight + 46,
                                width: 380,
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
                                                selected:
                                                    game.buildKind == kind,
                                                onTap: () =>
                                                    game.selectBuild(kind)))),
                                  Expanded(
                                      child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 2),
                                          child: GameButton(
                                              label: 'MAT.',
                                              compact: true,
                                              onTap: game.toggleMaterial))),
                                  Expanded(
                                      child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 2),
                                          child: GameButton(
                                              label: 'GIRAR',
                                              compact: true,
                                              onTap: game.rotateBuild))),
                                  Expanded(
                                      child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 2),
                                          child: GameButton(
                                              label: 'PORTA',
                                              compact: true,
                                              selected: game.buildDoorway,
                                              onTap: game.editFacingWall))),
                                ])),
                            Positioned(
                                left: w / 2 - 130,
                                bottom: inventoryHeight + 22,
                                child: IgnorePointer(
                                    child: Text(
                                        '${game.materialLabel.toLowerCase()} ${game.materials} / 20',
                                        style: const TextStyle(
                                            fontSize: 11,
                                            color: Colors.white,
                                            shadows: [
                                              Shadow(
                                                  color: Colors.black87,
                                                  blurRadius: 2)
                                            ])))),
                          ],
                          Positioned(
                              left: 16,
                              top: 65,
                              width: 180,
                              child: IgnorePointer(
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                    for (final e in game.killFeed)
                                      Text('${e.killer}  ›  ${e.victim}',
                                          style: const TextStyle(
                                              fontSize: 10,
                                              color: Colors.white,
                                              shadows: [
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
                        ]))));
          }));
}

class _MaterialCounters extends StatelessWidget {
  const _MaterialCounters({required this.game});
  final GameController game;

  @override
  Widget build(BuildContext context) {
    Widget pill(IconData icon, int count, Color color, bool selected) =>
        Container(
          margin: const EdgeInsets.only(left: 4),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
          decoration: BoxDecoration(
            color: selected ? const Color(0xDF1B3442) : const Color(0xBF0E1C26),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
                color: selected ? GameColors.yellow : const Color(0x4479D9E5)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 11, color: color),
            const SizedBox(width: 3),
            Text(
              '$count',
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ]),
        );

    return Row(mainAxisSize: MainAxisSize.min, children: [
      pill(Icons.park_outlined, game.wood, const Color(0xFFE0A96D),
          game.material == MaterialKind.wood),
      pill(Icons.landscape_outlined, game.stone, const Color(0xFFB7C4CA),
          game.material == MaterialKind.stone),
      pill(Icons.hexagon_outlined, game.metal, const Color(0xFF7EC8E3),
          game.material == MaterialKind.metal),
    ]);
  }
}

class _InventorySlot extends StatelessWidget {
  const _InventorySlot(
      {required this.game, required this.slot, required this.scale});
  final GameController game;
  final WeaponSlot slot;
  final double scale;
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
              height: math.max(44, 48 / scale),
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
                        size: math.max(19, 20 / scale),
                        color: GameColors.ink),
                    Text(
                        const [
                          'EXTR',
                          'RIFLE',
                          'ESCOP',
                          '3×',
                          'CURA'
                        ][slot.index],
                        style: TextStyle(
                            fontSize: math.max(8, 9 / scale),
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
