import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../controllers/game_controller.dart';
import '../entities/entities.dart';
import 'radar.dart';
import 'touch_controls.dart';

class GameHud extends StatelessWidget {
  const GameHud({super.key, required this.game, required this.onPause});
  final GameController game;
  final VoidCallback onPause;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: game.hud,
        builder: (context, _) => LayoutBuilder(
          builder: (context, constraints) {
            final scale = math
                .min(constraints.maxHeight / 390, constraints.maxWidth / 740)
                .clamp(0.6, 1.5)
                .toDouble();
            final w = constraints.maxWidth / scale;
            final h = constraints.maxHeight / scale;
            final player = game.world.player;
            final seconds = game.world.stormCountdown.ceil();
            return FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                width: w,
                height: h,
                child: Stack(
                  children: [
                    Positioned(
                      left: 20,
                      top: 15,
                      child: IgnorePointer(
                        child: SizedBox(
                          width: 205,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'SABOR / ROYALE',
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                  letterSpacing: 2,
                                  shadows: [Shadow(blurRadius: 4)],
                                ),
                              ),
                              const SizedBox(height: 9),
                              _StatBar(
                                icon: Icons.shield_rounded,
                                value: player.shield,
                                color: GameColors.blue,
                              ),
                              const SizedBox(height: 5),
                              _StatBar(
                                icon: Icons.favorite_rounded,
                                value: player.health,
                                color: GameColors.mint,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 16,
                      left: w / 2 - 116,
                      child: IgnorePointer(
                        child: _Panel(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.groups_rounded,
                                size: 17,
                                color: GameColors.mint,
                              ),
                              Text(
                                '  ${game.world.aliveBots + 1} VIVOS',
                                style: _small,
                              ),
                              const SizedBox(width: 16),
                              const Icon(
                                Icons.gps_fixed,
                                size: 15,
                                color: GameColors.yellow,
                              ),
                              Text('  ${game.eliminations}', style: _small),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 54,
                      left: w / 2 - 102,
                      child: IgnorePointer(
                        child: _Panel(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.storm,
                                size: 17,
                                color: game.outsideStorm
                                    ? Colors.redAccent
                                    : const Color(0xFFCCB3FF),
                              ),
                              Text(
                                '  ${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}  TEMPESTADE',
                                style: _small,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 18,
                      top: 14,
                      child: IgnorePointer(
                        child: SizedBox(
                          width: 92,
                          height: 92,
                          child: CustomPaint(painter: Radar(game)),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 116,
                      top: 12,
                      child: IconButton(
                        onPressed: onPause,
                        tooltip: 'Pausar',
                        icon: const Icon(Icons.pause_circle_filled, size: 28),
                      ),
                    ),
                    Positioned(
                      left: 18,
                      bottom: 21,
                      child:
                          VirtualJoystick(onChanged: (v) => game.movement = v),
                    ),
                    Positioned(
                      left: 47,
                      bottom: 7,
                      child: const IgnorePointer(
                        child: Text('MOVER / CORRER', style: _tiny),
                      ),
                    ),
                    Positioned(
                      right: 22,
                      bottom: 48,
                      child: TouchAction(
                        icon: game.building
                            ? Icons.add_box_rounded
                            : Icons.my_location_rounded,
                        label: game.building ? 'CONSTRUIR' : 'ATIRAR',
                        size: 78,
                        primary: true,
                        onDown: () => game.firing = true,
                        onUp: () => game.firing = false,
                      ),
                    ),
                    Positioned(
                      right: 117,
                      bottom: 20,
                      child: TouchAction(
                        icon: Icons.keyboard_double_arrow_up,
                        label: 'PULAR',
                        onDown: game.jump,
                      ),
                    ),
                    Positioned(
                      right: 120,
                      bottom: 99,
                      child: TouchAction(
                        icon: Icons.sync_rounded,
                        label: 'RECARREGAR',
                        onDown: game.reload,
                      ),
                    ),
                    Positioned(
                      right: 24,
                      bottom: 157,
                      child: TouchAction(
                        icon: game.building
                            ? Icons.sports_esports
                            : Icons.construction,
                        label: game.building ? 'COMBATE' : 'CONSTRUIR',
                        active: game.building,
                        onDown: game.toggleMode,
                      ),
                    ),
                    Positioned(
                      left: w / 2 - 98,
                      bottom: 16,
                      child: IgnorePointer(
                        child: _Panel(
                          child: SizedBox(
                            width: 174,
                            child: game.building
                                ? Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        '${game.material == MaterialKind.wood ? 'MADEIRA' : 'PEDRA'}  ${game.materials}',
                                        style: const TextStyle(
                                          color: GameColors.blue,
                                          fontWeight: FontWeight.w900,
                                          fontSize: 18,
                                        ),
                                      ),
                                      const Text(
                                        '20 / PEÇA  •  TOQUE PARA CONSTRUIR',
                                        style: _tiny,
                                      ),
                                    ],
                                  )
                                : FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        const Icon(
                                          Icons.bolt,
                                          color: GameColors.yellow,
                                          size: 28,
                                        ),
                                        Text(
                                          game.reloadRemaining > 0
                                              ? '${game.reloadRemaining.toStringAsFixed(1)}s'
                                              : '${game.magazine}',
                                          style: const TextStyle(
                                            fontSize: 27,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                        Text(
                                          ' / ${game.reserve}',
                                          style: const TextStyle(
                                            color: Colors.white60,
                                            fontSize: 16,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Text(
                                          game.reloadRemaining > 0
                                              ? 'RECARGA'
                                              : 'RIFLE',
                                          style: _tiny,
                                        ),
                                      ],
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),
                    if (game.building)
                      Positioned(
                        bottom: 83,
                        left: w / 2 - 120,
                        child: Row(
                          children: [
                            _BuildChip(
                              icon: Icons.view_agenda,
                              label: 'Parede',
                              active: game.buildKind == BuildKind.wall,
                              onTap: () => game.selectBuild(BuildKind.wall),
                            ),
                            const SizedBox(width: 5),
                            _BuildChip(
                              icon: Icons.signal_cellular_alt,
                              label: 'Rampa',
                              active: game.buildKind == BuildKind.ramp,
                              onTap: () => game.selectBuild(BuildKind.ramp),
                            ),
                            const SizedBox(width: 5),
                            _BuildChip(
                              icon: Icons.layers,
                              label: 'Material',
                              active: false,
                              onTap: game.toggleMaterial,
                            ),
                          ],
                        ),
                      ),
                    Positioned(
                      left: w / 2 - 160,
                      top: 94,
                      child: IgnorePointer(
                        child: SizedBox(
                          width: 320,
                          child: Text(
                            game.outsideStorm
                                ? 'FORA DA ZONA SEGURA! −8 HP/s'
                                : game.message,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: game.outsideStorm
                                  ? const Color(0xFFFFA8B5)
                                  : Colors.white,
                              shadows: const [
                                Shadow(blurRadius: 6, color: Colors.black87),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Center(
                      child: IgnorePointer(
                        child: _Crosshair(
                          hit: game.hitMarker > 0,
                          building: game.building,
                        ),
                      ),
                    ),
                    if (game.damageFlash > 0)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: Colors.redAccent.withValues(alpha: 0.4),
                                width: 6,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      );
}

const _small = TextStyle(
  fontSize: 11,
  fontWeight: FontWeight.w800,
  letterSpacing: 0.6,
);
const _tiny = TextStyle(
  fontSize: 8,
  fontWeight: FontWeight.w800,
  letterSpacing: 0.6,
  color: Colors.white70,
  shadows: [Shadow(blurRadius: 3)],
);

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: GameColors.panel,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: Colors.white12),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: child,
        ),
      );
}

class _StatBar extends StatelessWidget {
  const _StatBar({
    required this.icon,
    required this.value,
    required this.color,
  });
  final IconData icon;
  final double value;
  final Color color;
  @override
  Widget build(BuildContext context) => Row(
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                height: 12,
                child: Stack(
                  children: [
                    Container(color: const Color(0xB3223545)),
                    FractionallySizedBox(
                      widthFactor: (value / 100).clamp(0.0, 1.0).toDouble(),
                      child: Container(color: color),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(width: 27, child: Text('${value.ceil()}', style: _small)),
        ],
      );
}

class _BuildChip extends StatelessWidget {
  const _BuildChip({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: active ? const Color(0xFF287D9D) : GameColors.panel,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.all(9),
            child: Column(
              children: [
                Icon(icon, size: 19),
                Text(label, style: const TextStyle(fontSize: 9)),
              ],
            ),
          ),
        ),
      );
}

class _Crosshair extends StatelessWidget {
  const _Crosshair({required this.hit, required this.building});
  final bool hit;
  final bool building;
  @override
  Widget build(BuildContext context) => Icon(
        hit
            ? Icons.close
            : building
                ? Icons.crop_free
                : Icons.add,
        color: hit ? GameColors.yellow : Colors.white,
        size: hit ? 32 : 23,
        shadows: const [Shadow(color: Colors.black54, blurRadius: 3)],
      );
}
