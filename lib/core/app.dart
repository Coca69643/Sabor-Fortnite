import 'package:flutter/material.dart';

import '../game/controllers/game_controller.dart';
import '../game/engine/renderer.dart';
import '../game/ui/game_screen.dart';
import 'theme.dart';

class SaborRoyaleApp extends StatelessWidget {
  const SaborRoyaleApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Sabor Royale',
        debugShowCheckedModeBanner: false,
        theme: gameTheme(),
        home: const MainMenu(),
      );
}

class MainMenu extends StatefulWidget {
  const MainMenu({super.key});
  @override
  State<MainMenu> createState() => _MainMenuState();
}

class _MainMenuState extends State<MainMenu> {
  late final GameController _preview;
  late final WorldRenderer _renderer;
  double _sensitivity = 1;
  bool _playing = false;

  @override
  void initState() {
    super.initState();
    _preview = GameController();
    _preview.world.player.yaw = -0.35;
    _preview.pitch = -0.03;
    _renderer = WorldRenderer(_preview);
  }

  @override
  Widget build(BuildContext context) {
    if (_playing) {
      return GameScreen(
        sensitivity: _sensitivity,
        onExit: () => setState(() => _playing = false),
      );
    }
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: CustomPaint(painter: _renderer)),
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color(0xF0112D43),
                    Color(0xC0112D43),
                    Color(0x00112D43),
                  ],
                  stops: [0, 0.42, 1],
                ),
              ),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  padding: EdgeInsets.symmetric(
                    horizontal: constraints.maxWidth * 0.065,
                    vertical: 20,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight - 40,
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: GameColors.mint,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              'MOBILE  /  PROTÓTIPO 3D',
                              style: TextStyle(
                                color: GameColors.ink,
                                fontSize: 10,
                                letterSpacing: 2,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'SABOR\nROYALE',
                            style: TextStyle(
                              fontSize: constraints.maxHeight < 360 ? 48 : 64,
                              fontWeight: FontWeight.w900,
                              fontStyle: FontStyle.italic,
                              height: 0.91,
                              letterSpacing: -2,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            'CONSTRUA. LUTE. SOBREVIVA.',
                            style: TextStyle(
                              color: GameColors.mint,
                              letterSpacing: 2,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 7),
                          const Text(
                            'Uma ilha. Sete rivais. Só uma vitória.',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 20),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FilledButton.icon(
                                onPressed: () =>
                                    setState(() => _playing = true),
                                icon: const Icon(Icons.play_arrow_rounded),
                                label: const Text('JOGAR'),
                              ),
                              const SizedBox(width: 12),
                              IconButton.filledTonal(
                                onPressed: _settings,
                                tooltip: 'Configurações de sensibilidade',
                                icon: const Icon(Icons.tune_rounded),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            'SOLO + BOTS   •   OFFLINE   •   SEM ASSETS EXTERNOS',
                            style: TextStyle(
                              fontSize: 8,
                              letterSpacing: 1,
                              color: Colors.white54,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const Positioned(
            right: 20,
            bottom: 16,
            child: Text(
              '01 / ILHA VERDE',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: Colors.white70,
                letterSpacing: 2,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _settings() async {
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, updateDialog) => AlertDialog(
          title: const Text('Sensibilidade da mira'),
          content: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${_sensitivity.toStringAsFixed(1)}×'),
                Slider(
                  value: _sensitivity,
                  min: 0.3,
                  max: 2.5,
                  divisions: 22,
                  label: _sensitivity.toStringAsFixed(1),
                  onChanged: (value) {
                    setState(() => _sensitivity = value);
                    updateDialog(() {});
                  },
                ),
                const Text(
                  'Arraste a área livre da tela para mirar.\nA preferência vale durante esta sessão.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('PRONTO'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _preview.dispose();
    super.dispose();
  }
}
